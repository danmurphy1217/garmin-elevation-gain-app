# Agent & Contributor Guidelines

Keep changes small, direct, and grounded in verified facts. Read [SPEC.md](SPEC.md) and [docs/decisions.md](docs/decisions.md) before changing product behavior or public contracts.

## Engineering Guides

Follow the focused guides under `docs/engineering/`:

- [docs/engineering/architecture.md](docs/engineering/architecture.md) — Component boundaries, canonical vs. derived state, and API contract stability.
- [docs/engineering/code-style.md](docs/engineering/code-style.md) — Strict typing, AST/lint import-boundary guardrails (`ruff`/`ty`, `tsc`/ESLint), and code style.
- [docs/engineering/testing.md](docs/engineering/testing.md) — Behavior-contract tests, deterministic time handling, and scrubbing private data.
- [docs/engineering/delivery.md](docs/engineering/delivery.md) — PR workflow, verification standards, CI ownership, and writing style.

## Core Rules

1. **Protect user data and secrets:** Never commit Garmin credentials, OAuth tokens, `.env` files, Connect IQ signing keys (`*.der`), real `.fit` activity files, or personal account IDs/paths. Any recorded API fixture must be scrubbed.
2. **Respect platform boundaries:** Do not guess Garmin Connect IQ or Garmin Connect API behavior — verify empirically (Step 0 spike, simulator, or recorded exchange) and record the outcome in [docs/decisions.md](docs/decisions.md).
3. **Preserve activity types:** Never silently convert a user's `Stair Stepper` workout into another sport type (such as `Floor Climb`).
4. **Canonical units:** Store elevation in **meters** (`*_m`) in FIT developer fields, KV state, and JSON APIs. Convert to `ft` or `m` only at display time based on watch/user settings.
5. **Multi-device watch UI:** Never hardcode Enduro 3 pixel dimensions. Size and position Connect IQ layouts relative to `dc.getWidth()`, `dc.getHeight()`, and font metrics.
6. **Honest verification:** Never claim a test, build, or check passed unless you ran it and observed it pass. Separate verified facts from assumptions and flag material uncertainty early.
