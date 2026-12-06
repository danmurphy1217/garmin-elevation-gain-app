# Garmin Elevation Gain App

Capture indoor stair-climbing vertical that Garmin misses and roll it into a single Mon–Sun weekly elevation view — visible on your Garmin watch and in sync with Garmin Connect.

Built for mountain training, where indoor stair-stepper vertical counts toward weekly load.

## Why This Exists

Garmin calculates activity elevation from the watch's barometric altimeter. On a stationary stair stepper, altitude never changes, so Garmin logs **0 ascent** and leaves indoor climbing out of weekly elevation totals.

## Architecture (v1)

Two decoupled components — one multi-device watch app and one `$0/mo` Cloudflare Worker:

1. **Connect IQ Watch App (Monkey C, multi-device):**
   - **Stair Stepper Recorder:** Saves natively as `Stair Stepper` (`SPORT_FITNESS_EQUIPMENT` / `SUB_SPORT_STAIR_CLIMBING`). On **Stop → Save**, pops up a fast **Floors Climbed** picker on the watch and writes `floors_climbed` + `indoor_ascent_m` (`floors × 10 ft`, stored in meters) to the FIT session via `FitContributor`.
   - **Weekly Vert Glance:** Shows Mon–Sun **Total**, **Indoor**, and **Outdoor** elevation gain (formatted automatically in `ft` or `m` from device settings).
   - **Full View:** Page 1 = week-over-week comparison (last 6–8 weeks, stacked outdoor + indoor); Page 2 = current-week breakdown by sport + last-synced timestamp.
2. **Cloud Sync Bridge (Cloudflare Worker + KV, `$0/mo`):**
   - Scheduled cron pulls recent Garmin Connect activities, resolves indoor ascent (`FitContributor` → `floors × 10 ft` → `steps × step_height`), patches `Stair Stepper` ascent in Garmin Connect (Phase 1), and caches the Mon–Sun weekly summary in KV.
   - `GET /v1/weekly-vert` serves the summary to the Watch Glance over Bluetooth via the Garmin Connect phone app (`Communications.makeWebRequest`).

### Two-Phase Path

- **Phase 1 (Current):** Self-hostable personal tool (`$0/mo` on Cloudflare Workers + KV) designed so friends and other athletes can fork and deploy their own instance with their own Garmin session.
- **Phase 2 (Optional):** Swap the Worker's ingestion layer to Garmin's official OAuth Activity API and publish on the Connect IQ Store — same watch app binary and JSON contract, with the Watch Glance as source of truth.

## Status

- **Current stage:** Repo initialized; v1 spec locked ([SPEC.md](SPEC.md)).
- **Next milestone:** **Step 0 — Feasibility Spike** (verify `Stair Stepper` patching on Garmin Connect and Garmin Connect API access from a Cloudflare Worker).

## Docs

- [SPEC.md](SPEC.md) — Locked v1 specification, JSON API contract, and execution plan.
- [docs/decisions.md](docs/decisions.md) — Numbered product and architecture decisions.
- [AGENTS.md](AGENTS.md) — Repo conventions and pointers to engineering guides.
- [docs/engineering/architecture.md](docs/engineering/architecture.md) — Ownership, boundaries, and canonical vs. derived state.
- [docs/engineering/code-style.md](docs/engineering/code-style.md) — Strict typing, automated AST/lint layer guardrails, and code style.
- [docs/engineering/testing.md](docs/engineering/testing.md) — Behavior-contract testing, deterministic clocks, and fixture hygiene.
- [docs/engineering/delivery.md](docs/engineering/delivery.md) — Branch/PR workflow, verification bar, and writing standards.
