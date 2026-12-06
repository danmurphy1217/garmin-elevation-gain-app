# Testing Guide

Tests exist to give confidence in behavior contracts. Add a test when a plausible, consequential failure is not already protected — treat coverage as a risk signal, not a quota.

## Layer-by-Layer Mocking Matrix

Keep each layer's tests aligned with the boundaries defined in [architecture.md](architecture.md). Put each business case at the layer that owns it rather than repeating every variant at every layer.

| Layer under test | Keep real | Mock / Stub |
| --- | --- | --- |
| `api/` (HTTP routes & Cron entrypoints) | Auth checks, input validation, response serialization, status/error mapping | `services/` (always mock — keep `api/` and its tests thin) |
| `services/` (orchestration & workflows) | Owned business logic, `core/`, same-domain helpers, and owned `storage/` (seeded via factories) | External `providers/` (Garmin client) and any cross-domain service calls (at their public typed contract) |
| `core/` (pure domain & aggregation math) | All week bucketing, timezone edges, unit conversion, and indoor-ascent fallback logic | Nothing (pure functions) |
| `storage/` (KV / DB persistence) | Real store/test-runtime semantics seeded via factories | Nothing |
| `providers/` (Garmin HTTP client) | Request construction, auth signing, response parsing, error classification | Nothing while recording a cassette; replay recorded & scrubbed cassettes in normal runs and CI |
| `watch/` (Connect IQ app) | Simulator builds across target devices + Monkey C unit tests for formatting/math helpers | Backend JSON responses via local fixtures |

### Mocking Rules

- **API → Service: always mock.** API tests verify wiring, auth, validation, and response shape — not service internals.
- **Service → External provider / other domain: mock at the public typed contract.** On the happy path, assert consequential arguments passed to the mock so boundary mismatches are caught.
- **Service → Same-domain helpers & owned storage: keep real.** Do not mock methods on the service under test or replace owned storage with mocks just to avoid setting up state.
- **Keep each test focused on one behavior.** Prefer readable shared setup and factories over giant parameter matrices or overly deep end-to-end unit tests.

## Factories & Shared Test Data

- Maintain typed factories under `tests/factories/` (one factory module per domain/contract entity) for both **DTO/contract objects** (e.g., `buildWeeklyVertSummary`, `buildActivity`) and any **persisted storage/DB models** (`build` / `insert`).
- Factories provide realistic defaults and accept focused overrides so tests only spell out the fields relevant to the behavior under test.
- Avoid copy-pasting raw object literals or large JSON fixtures across tests.
- Never build cross-domain test state by reaching into another layer's internal models — build it through the owning contract or factory.

## Core Rules

- **Test behavior, not implementation:** Assert returned contracts, persisted state, and consequential side effects — not private helper calls or internal call order.
- **Avoid low-value tests:** Do not test third-party libraries themselves or assert that constants equal their literal definitions (unless explicitly documenting a wire/FIT contract).
- **Do not assert on source text** to check implementation details — AST architecture guard tests (see [code-style.md](code-style.md)) are the one exception.
- **Every assertion must execute:** Never hide assertions inside branches or loops that might run zero times.
- **Keep suites clean:** Never skip, weaken, or mark a test expected-fail just to make CI green. Fix or delete obsolete tests and explain what protects the behavior instead.

## Deterministic Clocks & Dates

Weekly aggregation is date- and timezone-sensitive — tests must never depend on the live system clock or break as calendar time advances:

- Pass an explicit `now` timestamp (and IANA timezone) into aggregation functions rather than reading `Date.now()` inside core logic.
- Cover real boundary cases explicitly: **Sunday 23:55 vs. Monday 00:05 local time**, **UTC vs. local date rollover**, **DST spring-forward/fall-back**, and **year boundaries (Dec 31 / Jan 1)**.
- Never use literal future dates as stand-ins for "upcoming" dates in tests.

## Provider Cassettes & Privacy Hygiene

Use **recorded HTTP cassettes** (e.g., VCR / Polly-style record-and-replay) for meaningful provider operations — distinct request construction, authentication, pagination, response parsing, or activity patching. Do not record redundant cassettes just because a service branch is new.

- **Record from the real provider:** A cassette must be recorded from an actual request against Garmin's API. Never handwrite, fabricate, or alter provider behavior in a cassette.
- **Keep cassette tests simple:** Avoid heavy external state setup so cassettes are easy to re-record (delete the old cassette and re-run the focused test in record mode).
- **Strict replay in CI:** Normal test runs replay cassettes, and CI must run in strict replay-only mode (`record=none`) so any missing interaction fails instead of making a live network request.
- **Assert the contract:** Assert consequential request paths, headers, parameters, and parsed outputs. Remember that cassette replay proves compatibility with the recorded exchange, not live-provider compatibility.
- **Scrub before committing:** Remove all credentials, OAuth tokens, cookies, emails, names, user IDs, GPS coordinates, and personal health data before committing. Manual edits may only redact sensitive values, never alter the provider contract shape.
- **Synthetic faults stay separate:** Error/fault tests (`401`, `403` WAF block, `429`, malformed JSON) must be clearly labeled as synthetic and use mocked responses rather than fabricated cassettes.
