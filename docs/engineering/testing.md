# Testing Guide

Tests exist to give confidence in behavior contracts. Add a test when a plausible, consequential failure is not already protected — treat coverage as a risk signal, not a quota.

## Boundary Matrix

| Unit under test | Keep real | Mock / Stub |
| --- | --- | --- |
| Aggregation & indoor-vert math | Week bucketing, timezone edges, unit conversion, fallback priority (`FitContributor` → floors → steps) | Nothing (pure functions) |
| HTTP route (`GET /v1/weekly-vert`) | Auth check, status codes, JSON response shape | KV store |
| Sync orchestration (Cron) | Orchestration, idempotency, partial-failure handling | Garmin provider client, KV store |
| Garmin provider client | Request construction, response parsing, error classification | Recorded/scrubbed HTTP exchanges in CI |
| Connect IQ watch app | Simulator builds across target devices + Monkey C unit tests for pure formatting/math helpers | Network responses via local mock JSON |

## Core Rules

- **Test behavior, not implementation:** Assert returned contracts, state changes, and consequential side effects — not private helper calls or internal call order.
- **Do not mock what you own under test:** Never stub methods on the module/class being tested just to make a test pass.
- **Avoid low-value tests:** Do not test third-party libraries themselves or assert that constants equal their literal definitions (unless documenting a wire/FIT contract, in which case say so explicitly).
- **Every assertion must execute:** Never guard assertions inside branches or loops that might run zero times.
- **Keep suites clean:** Never skip, weaken, or mark a test expected-fail just to turn CI green. Fix or delete obsolete tests and explain what protects the behavior instead.

## Deterministic Clocks & Dates

Weekly aggregation is date- and timezone-sensitive — tests must never depend on the live system clock or break as calendar time advances:

- Pass an explicit `now` timestamp (and IANA timezone) into aggregation functions rather than reading `Date.now()` inside core logic.
- Cover real boundary cases explicitly: **Sunday 23:55 vs. Monday 00:05 local time**, **UTC vs. local date rollover**, **DST spring-forward/fall-back**, and **year boundaries (Dec 31 / Jan 1)**.
- Never use literal future dates as stand-ins for "upcoming" dates in tests.

## External API Fixtures & Privacy Hygiene

- When capturing real Garmin Connect responses during development (e.g., Step 0 spike or parser tests), **never hand-fabricate provider schemas** — capture real shapes first, then scrub them before committing.
- **Scrub before committing:** Remove all tokens, cookies, emails, names, user IDs, GPS coordinates, and personal health details from any saved fixture. Manual edits may only redact sensitive values, never alter the API contract shape.
- Synthetic fault/error tests (e.g., `401`, `403` WAF block, `429`, malformed JSON) should be clearly labeled as synthetic.
- CI tests must never make live network calls to Garmin Connect.
