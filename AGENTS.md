# Agent & Contributor Guidelines

Keep changes small, direct, and grounded in verified facts. Read [SPEC.md](SPEC.md) and [docs/decisions.md](docs/decisions.md) before changing product behavior or public contracts.

## Engineering Guides

Follow the focused guides under `docs/engineering/`:

- [docs/engineering/architecture.md](docs/engineering/architecture.md) — Component boundaries, canonical vs. derived state, and API contract stability.
- [docs/engineering/code-style.md](docs/engineering/code-style.md) — Strict typing, AST/lint import-boundary guardrails (`ruff`/`ty`, `tsc`/ESLint), and code style.
- [docs/engineering/testing.md](docs/engineering/testing.md) — Behavior-contract tests, layer mocking rules, provider cassettes, deterministic clocks, and fixture scrubbing.
- [docs/engineering/delivery.md](docs/engineering/delivery.md) — PR workflow, verification standards, CI ownership, and writing style.

## Pre-Merge PR Reviews

Before marking a code PR ready for merge, run four focused review passes (see [docs/engineering/delivery.md](docs/engineering/delivery.md)):

1. **Correctness** — logic bugs, edge cases, contract adherence, and layer boundaries.
2. **Security** — auth/token handling, input validation, secret/PII hygiene, and safe defaults.
3. **Scalability & Reliability** — resource limits (Connect IQ memory/CPU, Worker limits), retries, idempotency, and failure modes.
4. **Test Gaps** — missing behavior-contract coverage, boundary cases, mocking rules, and cassette/factory quality.

## Core Guardrails

- **Protect user data and secrets:** Never commit credentials, OAuth tokens, `.env` files, Connect IQ signing keys (`*.der`), real `.fit` activity files, or personal account data. Scrub all recorded provider cassettes before committing.
- **Verify platform behavior empirically:** Do not guess Garmin Connect IQ or Garmin Connect API behavior — test it and record settled choices in [docs/decisions.md](docs/decisions.md).
- **Honest verification:** Never claim a test, build, or check passed unless you ran it and observed it pass. Separate verified facts from assumptions and flag material uncertainty early.
