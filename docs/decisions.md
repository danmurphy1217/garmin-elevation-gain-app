# Decision Log

Numbered product and architecture decisions, with dates and reasoning so future work doesn't re-litigate settled choices.

## D1 — Primary UX is Watch + Garmin Connect (2026-12-06)
- **Decision:** Weekly vertical must be visible directly on the watch (Glance + Full View) and match Garmin Connect. A standalone web dashboard is backup-only, not the primary product.
- **Reasoning:** Checking training load should fit inside the existing watch/Garmin Connect workflow rather than adding another app to open.

## D2 — Two-Phase Distribution Strategy (2026-12-06)
- **Decision:**
  - **Phase 1:** Self-hostable personal tool on Cloudflare Workers + KV (`$0/mo`), structured so friends/others can easily fork and deploy with their own Garmin session. Patches Garmin Connect so Garmin Connect and the Watch Glance match.
  - **Phase 2 (optional):** Move ingestion to Garmin's official OAuth Activity API for public Connect IQ Store distribution, accepting that Garmin's official API is read-only (Watch Glance becomes the source of truth; Garmin Connect's native weekly chart stays outdoor-only).
- **Reasoning:** Unofficial Garmin session auth cannot safely be run as a multi-user hosted service, while official Garmin OAuth cannot patch existing Garmin Connect activities. Decoupling the watch app behind `GET /v1/weekly-vert` lets the exact same watch binary serve both phases.

## D3 — Cloudflare Workers Over GitHub Actions for Sync Bridge (2026-12-06)
- **Decision:** Target Cloudflare Workers + KV (`$0/mo`, Cron Triggers + HTTPS endpoint) rather than GitHub Actions crons for the Phase 1 Sync Bridge, contingent on Step 0 confirming Garmin Connect API calls are not blocked by Garmin's Cloudflare WAF.
- **Reasoning:** Better uptime and scheduling reliability than GitHub Actions, with one deployment serving both scheduled sync and the watch JSON endpoint.

## D4 — Single Multi-Device Connect IQ Watch App with Post-Workout Floors Picker (2026-12-06)
- **Decision:** Build one multi-device Connect IQ `watch-app` (relative screen layout, not Enduro 3-only) that provides both the **Weekly Vert Glance + Full View** and the **Stair Stepper activity recorder** with a fast post-workout **Floors Climbed** picker (`floors × 10 ft`, stored in meters via `FitContributor`).
- **Reasoning:** Connect IQ `watch-app` bundles both Glance and activity recording into a single install, and a Device App owns the Stop → Save screen so users can enter console floors in ~3 seconds even when holding handrails (where wrist accelerometers undercount).

## D5 — v1 Scope: Stair Stepper Only, No Bluetooth FTMS (2026-12-06)
- **Decision:** Scope v1 strictly to **Stair Stepper** (`floors × 10 ft`, with step-count fallback if floors are absent). Defer Bluetooth FTMS, treadmill incline, and VersaClimber to post-v1.
- **Reasoning:** Avoids BLE machine-compatibility complexity and gets a reliable end-to-end loop working first.

## D6 — Preserve `Stair Stepper` Activity Type (2026-12-06)
- **Decision:** Save gym stair workouts natively as **`Stair Stepper`** (`SPORT_FITNESS_EQUIPMENT` / `SUB_SPORT_STAIR_CLIMBING`) rather than `Floor Climb`.
- **Reasoning:** Users should not have their stair stepper workouts misclassified as `Floor Climb`. Exact Garmin Connect patching mechanics for `Stair Stepper` will be verified empirically in Step 0.

## D7 — Mon–Sun Training Week & Canonical Meter Units (2026-12-06)
- **Decision:** Weekly totals use a **Mon–Sun** calendar week (with rolling 7-day also available in JSON). All elevation values in FIT developer fields, KV, and JSON APIs are stored in **meters** (`*_m`) and converted to `ft` or `m` on the watch from device settings.
- **Reasoning:** Mon–Sun matches standard training blocks; canonical meters prevent unit-mismatch bugs across devices and regions.

## D8 — Step 0 Empirical Findings: Native `Stair Stepper` Patching & Encrypted Rotating KV Tokens (2026-12-07)
- **Verified facts:**
  1. `PUT /activity-service/activity/{id}` updates `summaryDTO.floorsClimbed` and `summaryDTO.elevationGain` **in-place** on native `stair_climbing` (`Stair Stepper`, `typeId=31`) activities without changing the activity type, and Garmin Connect rolls the patched ascent directly into native **Reports → Progress Summary → Total Ascent**.
  2. Cloudflare Workers reach both `connectapi.garmin.com` (`200 OK`) and `diauth.garmin.com/di-oauth2-service/oauth/token` (`200 OK`, ~27h access token TTL) using Garmin's DI OAuth2 flow without Cloudflare WAF blocks.
  3. Garmin **rotates `refresh_token`** on every DI token refresh (`refresh_token_rotated: true`).
  4. Native `stair_climbing` activities can carry recorded `steps` (and historical edited activities can have `elevationGain > 0` with `floorsClimbed = null`).
- **Architectural consequences:**
  - Keep Stair Stepper sessions saved as native `stair_climbing` and patch in place.
  - Persist active Garmin DI tokens **encrypted in Cloudflare KV** (using a Worker encryption secret) rather than a static read-only secret so rotated refresh tokens survive across cron invocations.
  - Resolve indoor climbing ascent in priority order: `FitContributor` → `floors × 10 ft` → existing positive native `elevationGain` → `steps × step_height`.

## D9 — Pure Weekly Vert Watch Viewer in v1; Use Native Garmin Stair Stepper (2026-12-07)
- **Decision:** Keep the Connect IQ `watch-app` focused strictly on viewing holistic weekly elevation gain (Glance + tappable 6-week stacked bar chart + By Sport breakdown, requiring only `Communications` permission) and remove the custom in-app Stair Stepper activity recorder (superseding the recorder portion of D4).
- **Reasoning:** Users already record Stair Stepper workouts through Garmin's native built-in Activities flow, and the Cloudflare Worker patches indoor elevation gain automatically via `floors × 10 ft` / `steps × step_height`. Removing activity recording from the Glance app prevents accidental activity starts while browsing weekly vert, keeps permissions minimal, and lets tapping bars directly inspect historical weeks.

## D10 — Watch Face Complication, 30-Min Background Sync, and Custom Editorial Watch Face (2026-12-07)
- **Verified platform constraint:** Garmin's built-in stock watch faces (e.g., Enduro 3 native faces) cannot subscribe to third-party Connect IQ `ComplicationPublisher` data fields — only Connect IQ watch faces can query and display custom complications.
- **Decision:**
  1. Add `ComplicationPublisher` (`id="0"`, `Weekly Elevation` / `ELEV`, SVG icon) and a 30-minute `VertSyncServiceDelegate` background refresh to `watch/` so both the Glance and Watch Face Complication stay fresh automatically.
  2. Ship an optional companion `watchface/` (**Alpine Elevation**, editorial monochrome field-ledger layout with custom `AvenirNext-Heavy` + `DINAlternate-Bold` BMFonts across 260–454px screens, smooth continuous battery arc, `ELEV. GAIN` complication subscriber, Mon–Sun `WEEKLY DIST`, live `HEART RATE`, and 1-bit halftone Sunrise/Sunset horizon with touch-and-hold flip).
- **Reasoning:** Gives athletes live holistic weekly elevation directly on their watch face without waiting on Garmin firmware changes, while keeping the watch app and watch face cleanly decoupled via the public Connect IQ Complication contract.

## D11 — Calibrate Stair Stepper Step Fallback and Prioritize Native `elevationGain` Over `floorsClimbed` (2026-12-11)
- **Empirical findings on Enduro 3 native Stair Stepper:**
  1. Garmin's `steps` counter on native `stair_climbing` records ~30–33 double-cadence steps per 10-ft floor (`1,318 steps / 40 floors = 32.95` and `~1,622 steps / 53 floors = 30.60`), roughly 2× the ~15–16 physical steps/floor on a commercial StairMaster. Using `0.2032 m/step` (8 inches) therefore overestimated indoor ascent by ~2× (`1,081 ft` for a `53-floor / 530 ft` workout).
  2. When the Worker patches both `elevationGain` and `floorsClimbed` on Garmin Connect, manually editing **Total Ascent** (`elevationGain`) in Garmin Connect leaves the previously patched `floorsClimbed` untouched. Checking `floorsClimbed` before `nativeElevationGainM` caused the Worker to ignore manual Total Ascent corrections.
- **Decision:**
  1. Set `DEFAULT_METERS_PER_STEP = 0.1016` (`3.048 m / 30` Garmin steps per 10-ft floor).
  2. Resolve indoor climbing ascent in priority order: `FitContributor` → existing positive native `elevationGain` → `floors × 10 ft` → `steps × 0.1016 m` (superseding the precedence order in D8).
- **Reasoning:** Brings automatic Stair Stepper estimates within ~2–9% of real console floors and guarantees manual Total Ascent edits in Garmin Connect immediately propagate to `/v1/weekly-vert` and the watch Glance without ever being overwritten.

## D12 — Exclude Lift-Assisted Downhill Sports From Weekly Elevation Totals (2026-12-17)
- **Empirical finding:** Garmin logs chairlift ascent as `elevationGain` on `resort_skiing` (e.g., `3,048 m` / `10,000 ft` for a single resort ski day), inflating weekly climbed vertical with non-human-powered elevation.
- **Decision:** Exclude lift-assisted / gravity-only sports (`resort_skiing`, `resort_snowboarding`, `resort_skiing_snowboarding_ws`, `resort_skiing_v2`, `resort_snowboarding_v2`, `downhill_biking`) in `resolveActivityAscent()` so they contribute `0 m` to weekly totals, rolling 7-day totals, and `by_sport`, while keeping human-powered uphill snow sports (`backcountry_skiing`, `backcountry_snowboarding`, `backcountry_skiing_snowboarding_ws`, `cross_country_skiing_ws`) fully included.
- **Reasoning:** Weekly Elevation measures earned human-powered vertical load for mountain training—chairlift rides and shuttles should never count toward weekly vert.
