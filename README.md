# Garmin Elevation Gain App

Capture indoor stair-climbing vertical that Garmin misses and roll it into a single Mon–Sun weekly elevation view — visible on your Garmin watch (Glance, Watch Face, and Complication) and synced in-place inside Garmin Connect.

Built for mountain training, where indoor Stair Stepper vertical counts toward weekly load.

## Why This Exists

Garmin calculates activity elevation from the watch's barometric altimeter. On a stationary stair stepper, altitude never changes, so Garmin logs **0 ascent** and leaves indoor climbing out of weekly elevation totals.

**Why self-host a `$0/mo` Worker?** Garmin's watch SDK (`UserProfile.getUserActivityHistory()`) does not expose past `totalAscent` on-device, and Connect IQ apps cannot edit Garmin Connect activities directly. Running your own free Cloudflare Worker keeps your Garmin credentials 100% private to your own account while automatically patching `Stair Stepper` ascent in Garmin Connect and feeding your watch Glance + Watch Face.

## Components

Three clean, decoupled components — `$0/mo` to self-host and multi-device across modern Garmin watches (`minApiLevel="4.2.0"`):

1. **Cloud Sync Bridge ([`worker/`](worker/)) — Cloudflare Worker + KV (`$0/mo`):**
   - Runs automatically every 5 minutes on a Cloudflare Cron Trigger.
   - Pulls recent Garmin Connect activities via Garmin DI OAuth2 (storing rotating refresh tokens encrypted with AES-256-GCM in Cloudflare KV).
   - Resolves indoor `Stair Stepper` (`stair_climbing`) elevation gain (`FitContributor` → existing positive `elevationGain` → `floors × 10 ft` → `steps × 0.1016 m`) and patches `elevationGain` in-place on Garmin Connect so **Reports → Progress Summary → Total Ascent** includes indoor climbing while always honoring manual Total Ascent edits.
   - Serves `GET /v1/weekly-vert` (Bearer-authenticated Mon–Sun + rolling 7-day JSON, canonical meters).
2. **Weekly Elevation Watch App ([`watch/`](watch/)) — Connect IQ `watch-app`:**
   - **Weekly Elevation Glance:** Mon–Sun Total, **Outdoor** (green), and **Indoor** (orange) elevation gain, dynamically sized across watch resolutions (`ft` or `m` per watch settings).
   - **Page 1 (Weekly History):** Tappable 6-week stacked bar chart (tap any bar to inspect that week's exact total, Outdoor, and Indoor breakdown) with peak scale label.
   - **Page 2 (By Sport):** Current week's per-sport elevation breakdown + last sync date.
   - **Watch Face Complication + 30-Min Background Sync:** Publishes current weekly total (`Weekly Elevation` / `ELEV`) as a public Connect IQ Complication and refreshes automatically every 30 minutes in the background.
   - Record Stair Stepper workouts normally through Garmin's native **Activities → Stair Stepper** flow.
3. **Alpine Elevation Watch Face ([`watchface/`](watchface/)) — Connect IQ `watchface` (Optional):**
   - Editorial monochrome field-ledger watch face with custom Swiss Grotesk (`AvenirNext-Heavy`) + technical geometric (`DINAlternate-Bold`) bitmap fonts (zero Garmin stock fonts) across `260×260` MIP through `454×454` AMOLED.
   - Displays a smooth continuous battery arc, date, chunky hero time, 3 tabular rows (**`ELEV. GAIN`** subscribed live to our Weekly Elevation complication, **`WEEKLY DIST`** summed Mon–Sun across all on-watch activities, and **`HEART RATE`**), and a 1-bit halftone Sunrise/Sunset horizon (touch-and-hold flips Sunrise `↑` ↔ Sunset `↓`; touch-and-hold `ELEV. GAIN` launches the Weekly Elevation app).
   - Includes **Stealth Dark**, **E-Ink Paper**, and **Alpine White** themes via Connect IQ settings.

## Fork & Self-Host Quickstart (~3 Minutes)

1. **Deploy your `$0/mo` Cloudflare Worker in one command** (idempotent — safe to re-run anytime; requires Node.js 20+ and [`uv`](https://docs.astral.sh/uv/)):
   ```bash
   git clone https://github.com/danmurphy1217/garmin-elevation-gain-app.git
   cd garmin-elevation-gain-app
   uv run scripts/setup_worker.py
   ```
   This automatically opens Cloudflare login (no existing account required — click **Sign up** for a free `$0/mo` account with no credit card), creates/reuses your `VERT_KV` namespace in gitignored `worker/wrangler.local.jsonc`, deploys the Worker (prompting first-time accounts to pick a free `*.workers.dev` subdomain), generates & uploads `API_TOKEN` + `TOKEN_ENCRYPTION_KEY`, seeds encrypted Garmin tokens, verifies live sync, and prints your Worker URL. (Manual steps are also documented in [`worker/README.md`](worker/README.md).)
2. **Install the Weekly Elevation Watch App:** Install directly from the [**Garmin Connect IQ Store**](https://apps.garmin.com/en-US/apps/c23c846d-7448-458b-a5bb-6aadc444af61) (no SDK required), then paste your Worker API URL and `API_TOKEN` into **Connect IQ Mobile → My Device → My Device Apps → Weekly Elevation → Settings**. *(Building from source or USB sideloading is also documented in [`watch/README.md`](watch/README.md); pass `--write-watch-local-props` to `setup_worker.py` for USB sideloading.)*
3. **(Optional) Install the Alpine Elevation Watch Face:** Follow [`watchface/README.md`](watchface/README.md) to build `watchface/bin/AlpineElevation.iq` (for live theme switching) or sideload `watchface/bin/AlpineElevation-<device>.prg`.

## Repository Layout

```text
worker/      Cloudflare Worker + KV sync bridge (strict TypeScript, Zod, Vitest, AST guards)
watch/       Weekly Elevation Connect IQ watch app + Glance + Complication (Monkey C -l 3)
watchface/   Alpine Elevation editorial monochrome Connect IQ watch face (Monkey C -l 3)
scripts/     Local CLI helpers (encrypted KV token bootstrap, real API cassette recorder)
docs/        Decision log and engineering guides (architecture, code style, testing, delivery)
```

## Verification

- **Worker:** `npm --prefix worker run check` (`tsc` app + tests, `eslint`, Vitest suite + AST import-boundary & raw-string rules).
- **Watch App:** `monkeyc -l 3 -w` + `monkeydo -t` unit tests + multi-device `.iq` export (`19` device variants).
- **Watch Face:** `monkeyc -l 3 -w` + `monkeydo -t` unit tests + multi-device `.iq` export (`19` device variants).

## Docs

- [SPEC.md](SPEC.md) — Product specification, JSON API contract, and verified platform constraints.
- [docs/decisions.md](docs/decisions.md) — Numbered product and architecture decisions (D1–D10).
- [AGENTS.md](AGENTS.md) — Contributor & AI agent guidelines.
- [docs/engineering/architecture.md](docs/engineering/architecture.md) — Component ownership, boundaries, and canonical vs. derived state.
- [docs/engineering/code-style.md](docs/engineering/code-style.md) — Strict typing, AST/lint guardrails, and code style.
- [docs/engineering/testing.md](docs/engineering/testing.md) — Behavior-contract testing, deterministic clocks, and scrubbed real cassettes.
- [docs/engineering/delivery.md](docs/engineering/delivery.md) — Branch/PR workflow, verification bar, and writing standards.

## License

[MIT](LICENSE)
