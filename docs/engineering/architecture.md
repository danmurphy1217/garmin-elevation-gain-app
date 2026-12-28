# Architecture Guide

Rules for component ownership, dependency direction, and state integrity across the watch app and cloud sync bridge.

## System Boundaries

The repo has two independent runtime surfaces that communicate only through versioned contracts:

1. **Watch App (`watch/`, Connect IQ / Monkey C):**
   - Owns workout recording, the post-workout Floors Climbed input UX, `FitContributor` session writes, and Glance / Full View rendering.
   - Communicates with the backend strictly through `GET /v1/weekly-vert` (plus cached local `Application.Storage`).
   - Never embeds Garmin Connect credentials or provider-specific scraping/parsing logic.
2. **Sync Bridge (`worker/`, Cloudflare Worker + KV / TypeScript):**
   - Owns Garmin Connect ingestion, indoor-ascent resolution, optional Phase 1 activity patching, Mon–Sun weekly aggregation, and serving `GET /v1/weekly-vert`.
   - Keeps Garmin provider auth/HTTP logic isolated inside a dedicated provider module so Phase 1 (self-hosted session auth) can be swapped for Phase 2 (official Garmin OAuth webhooks) without touching aggregation logic or the HTTP response contract.

## Internal Layering (Sync Bridge)

Keep handlers thin and domain logic pure:

- **HTTP routes & Cron entrypoints (`api/`):** Authenticate caller, parse/validate input or trigger context, call `services/`, and map errors to HTTP status codes. No business math or aggregation logic inside route handlers.
- **Services (`services/`):** Own orchestration and business workflows. Coordinate `core/`, `providers/`, and `storage/`.
- **Domain / Aggregation (`core/`):** Pure functions for indoor-ascent resolution (`FitContributor` → existing positive `elevationGain` → `floors × 10 ft` → `steps × 0.1016 m`), Mon–Sun week bucketing, timezone handling, and building the `v1/weekly-vert` payload. Zero network or KV side effects.
- **Provider client (`providers/`):** Isolates Garmin HTTP requests, token exchange, response parsing, and activity patching. Provider quirks never leak into domain types.
- **Storage (`storage/`):** Reads and writes cached weekly summaries and sync metadata with explicit schema version and `generated_at` timestamps.
- **Contracts (`contracts/`):** Shared DTOs, schemas, and enums owned across boundaries.

### Enforced Import Boundaries

Dependencies flow one way and are enforced mechanically via AST / linter boundary rules (see [code-style.md](code-style.md)):

| Layer | May import | Must NOT import |
| --- | --- | --- |
| `api/` (HTTP routes, Cron) | `services/`, `contracts/` | `core/`, `providers/`, `storage/` |
| `services/` | `core/`, `providers/`, `storage/`, `contracts/` | `api/` |
| `core/` | `contracts/` | `api/`, `services/`, `providers/`, `storage/`, runtime I/O |
| `providers/` | `contracts/` | `api/`, `services/`, `core/`, `storage/` |
| `storage/` | `contracts/` | `api/`, `services/`, `core/`, `providers/` |
| `contracts/` | Standard types only | Any other internal layer |

## Canonical vs. Derived State

- **Garmin activities (including FIT `FitContributor` fields)** are the canonical record of each workout.
- **KV weekly summary (`GET /v1/weekly-vert`)** is derived state rebuilt from canonical activities. Never maintain two independent writable sources for weekly totals.
- **Watch `Application.Storage` cache** is a read-through display cache of the last fetched `GET /v1/weekly-vert` payload so the Glance renders immediately without blocking on Bluetooth/network I/O.
- Every derived cache carries `schema_version` and `generated_at` so staleness is visible and full rebuilds are safe and idempotent.

## Units & Timezones

- **Elevation:** Always store and compute in **meters** (`*_m`, using `1 floor = 10 ft = 3.048 m`). Convert to feet only at presentation time.
- **Weeks:** Bucket activities by the user's configured IANA timezone into **Mon–Sun** weeks (`week_starts_on: "monday"`). Never rely on UTC midnight for local workout day boundaries.

## Design Judgment

- Keep abstractions minimal — do not add wrapper layers or frameworks for hypothetical future features.
- Before introducing a new persistence store, external dependency, or breaking change to `GET /v1/weekly-vert` or FIT field IDs, record the choice and reasoning in [docs/decisions.md](../decisions.md).
- Flag material uncertainty about Garmin API behavior, WAF restrictions, auth security, or data integrity rather than guessing.
