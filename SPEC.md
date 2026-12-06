# Garmin Elevation App — v1 Spec & Execution Plan

Started Dec 5, 2026. A multi-device Garmin Connect IQ app + Cloudflare Worker sync bridge to capture indoor climbing elevation (starting with Stair Stepper) and provide a holistic Mon–Sun weekly vertical view on the watch and in Garmin Connect.

## Goal

A clear, holistic view of total elevation gain per week (outdoor + indoor) with week-over-week trends and per-sport breakdowns, visible directly on the watch (Glance + Full View) and matching Garmin Connect — built for mountain training where indoor vertical counts toward weekly load.

## Platform Constraints (Verified Dec 6, 2026)

1. **Connect IQ cannot write native `total_ascent`:** Neither a Connect IQ Device App nor a Data Field can overwrite native FIT session `total_ascent`. `FitContributor` developer fields appear inside an activity in Garmin Connect, but Garmin Connect's weekly reports ignore developer fields.
2. **Watch history API omits `totalAscent`:** `UserProfile.getUserActivityHistory()` returns `distance`, `duration`, `startTime`, and `type`, not `totalAscent`. A watch Glance cannot compute combined weekly vert from past outdoor activities on-device alone.
3. **Official vs. unofficial Garmin Connect API:**
   - Official Garmin Health/Activity API (OAuth 2.0) is read-only for activity metrics (can feed the Watch Glance accurately via webhook push, cannot edit native `elevationGain` inside Garmin Connect).
   - Unofficial Garmin session auth can potentially patch activities in Garmin Connect for personal use, though Garmin has tightened Cloudflare WAF / TLS fingerprinting on `connectapi.garmin.com` (verified empirically in Step 0).

## Two-Phase Strategy

- **Phase 1 (Now):** Self-hostable personal tool ($0/mo on Cloudflare Workers + KV) that's easy for friends/others to fork and deploy with their own Garmin session. Runs 24/7, patches `Stair Stepper` ascent in Garmin Connect, and keeps the **Watch Glance** and **Garmin Connect** in lockstep.
- **Phase 2 (Later, optional):** Swap the Worker's ingestion layer to Garmin's official OAuth Activity API and publish publicly on the Connect IQ Store — same watch app binary, same JSON API contract, with the **Watch Glance** as source of truth.

## Architecture & Components

### 1. Multi-Device Connect IQ Watch App (Monkey C)

One Connect IQ `watch-app` (relative layout across modern Garmin devices, not tied to Enduro 3) providing both the **Stair Stepper recorder** and the **Weekly Vert Glance**:

- **Stair Stepper Activity Recorder:**
  - Saves natively as **`Stair Stepper`** (`SPORT_FITNESS_EQUIPMENT` / `SUB_SPORT_STAIR_CLIMBING`) — never forces workouts into `Floor Climb`.
  - Live workout screen: elapsed time, heart rate / zone, live step-based estimate.
  - **Stop → Save:** Pops up a fast **Floors Climbed** picker right on the watch (pre-filled with step-based estimate if non-zero, quick Up/Down adjustment to match the machine console).
  - Writes `floors_climbed` and `indoor_ascent_m` (`floors × 10 ft`, stored canonically in meters) to the FIT `session` via `FitContributor`.
  - v1 intentionally skips Bluetooth FTMS to keep scope simple and reliable.
- **Weekly Vert Glance (Glance loop):**
  - Mon–Sun training week.
  - Displays **Total Weekly Elevation Gain**, **Indoor**, and **Outdoor** (automatically rendered in `ft` or `m` per the watch's system `elevationUnits`).
- **Full View (tap into the Glance):**
  - **Page 1:** Week-over-week comparison (last 6–8 weeks, stacked outdoor + indoor bars + totals).
  - **Page 2:** Current week's breakdown by sport (Trail Run, Ski, Stair Stepper, Hike, etc.) + last-synced timestamp.
- **App Settings:** `api_url` + `api_token` (decoupled from ingestion so Phase 1 self-hosters and Phase 2 hosted users run the exact same watch binary).

### 2. Cloud Sync Bridge (Cloudflare Worker + KV, $0/mo)

- **Scheduled Cron Trigger (every ~15–30 min):**
  - Fetches recent Garmin Connect activities.
  - Computes indoor ascent using priority order: `FitContributor` indoor ascent → `floors × 10 ft` → `steps × step_height` fallback.
  - Patches `Stair Stepper` elevation gain in Garmin Connect (Phase 1; exact mechanism confirmed in Step 0).
  - Computes Mon–Sun weekly aggregates (current week, 8-week history, rolling 7d, per-sport breakdown) and writes the JSON payload to Cloudflare KV.
- **`GET /v1/weekly-vert`:** Authenticated HTTPS endpoint polled by the Watch Glance via `Communications.makeWebRequest` (tunneled through the phone's Garmin Connect app).

## JSON API Contract (`GET /v1/weekly-vert`)

All elevation values are stored canonically in **meters**; clients render `ft` or `m` based on watch settings.

```json
{
  "schema_version": 1,
  "generated_at": "2026-12-06T21:15:00Z",
  "timezone": "America/New_York",
  "week_starts_on": "monday",
  "current_week": {
    "start_date": "2026-11-30",
    "end_date": "2026-12-06",
    "total_m": 2566.4,
    "outdoor_m": 1591.1,
    "indoor_m": 975.3,
    "activity_count": 5,
    "by_sport": [
      { "sport": "trail_running", "label": "Trail Run", "ascent_m": 1120.0, "is_indoor": false, "count": 2 },
      { "sport": "stair_stepper", "label": "Stair Stepper", "ascent_m": 975.3, "is_indoor": true, "count": 2 },
      { "sport": "hiking", "label": "Hike", "ascent_m": 471.1, "is_indoor": false, "count": 1 }
    ]
  },
  "rolling_7d": {
    "total_m": 2566.4,
    "outdoor_m": 1591.1,
    "indoor_m": 975.3
  },
  "weeks": [
    { "start_date": "2026-11-30", "total_m": 2566.4, "outdoor_m": 1591.1, "indoor_m": 975.3 },
    { "start_date": "2026-11-23", "total_m": 2270.8, "outdoor_m": 1650.0, "indoor_m": 620.8 }
  ]
}
```

## Execution Plan (De-risk First)

### Step 0 — Feasibility Spike
Run two fast empirical checks before building full components:
1. **Stair Stepper patching check:** Verify whether Garmin Connect's API accepts `elevationGain` / `floorsClimbed` updates on a `Stair Stepper` activity and rolls them into Garmin Connect's weekly total (or whether a FIT-level update / alternate mechanic is needed).
2. **Cloudflare Worker → Garmin Connect check:** Verify whether authenticated Garmin Connect API calls succeed from a Cloudflare Worker or hit Garmin's Cloudflare WAF (`403`).

### Step 1 — Cloudflare Worker + KV Sync Bridge
- Core weekly aggregation & indoor-ascent resolution logic with unit tests.
- One-time local auth setup helper + Wrangler deployment config.
- Cron Trigger sync + `GET /v1/weekly-vert` endpoint with Bearer auth.

### Step 2 — Connect IQ Watch App
- Install/configure Connect IQ SDK (`monkeyc`) locally.
- Build multi-device Glance View, Full View (Page 1: week-over-week bar chart; Page 2: per-sport breakdown), and Stair Stepper activity recorder with post-workout Floors Climbed picker + `FitContributor` session fields.
- Verify in Garmin Connect IQ Simulator across multiple screen sizes, then sideload to Enduro 3 over USB for real gym testing.

## Out of Scope for v1 (Future)

- Bluetooth FTMS machine pairing (StairMaster, Matrix ClimbMill, Technogym, Life Fitness).
- Additional indoor activities (treadmill incline, VersaClimber).
- Standalone web dashboard (backup only if watch + Garmin Connect ever fall short).
- Watch face Complication (nice follow-up once the Glance is live on CIQ 4.2+ devices).
