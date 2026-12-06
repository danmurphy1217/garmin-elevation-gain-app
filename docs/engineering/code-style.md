# Code Style, Types & Automated Guardrails

Architecture and type rules should be enforced mechanically by linters, type checkers, and AST guard checks — not left to memory or manual review.

## Automated Guardrails

When runtime code is added, enforce these checks locally and in CI:

1. **Layer import boundaries (AST / lint guard):**
   - Mechanically verify the allowed import graph defined in [architecture.md](architecture.md) (for example: `api`/`routes` only imports `services` and `contracts`, never `storage` or `providers` directly; `core` stays pure with zero I/O or outer-layer imports).
   - **TypeScript (`worker/`):** Enforce with ESLint/Biome import-boundary rules (`no-restricted-imports` / `boundaries`) or a small TypeScript AST guard test in the test suite.
   - **Python (any local tooling/scripts):** Enforce with `ruff` (`TID251` banned imports/APIs) and lightweight Python `ast` guard tests.
2. **Strict static typing (no `any` / `Any`):**
   - **TypeScript:** `strict: true` (`tsc --noEmit`), forbid explicit `any`; use precise types, generics, or `unknown` with validation/narrowing at external boundaries.
   - **Python:** `ruff` for formatting/linting/imports (with `TID251` banning `typing.Any`) and `ty` for static type checking (pin zero-hit rules to `"error"` so regressions fail CI).
3. **Unused code & date hygiene:**
   - Flag dead functions, types, and module-level exports rather than letting unused code accumulate.
   - Use timezone-aware UTC timestamps (`Date` / `datetime.now(timezone.utc)`), never naive local/UTC datetimes.
4. **No silent bypasses:**
   - Never add `@ts-ignore`, `@ts-expect-error`, `eslint-disable`, `# noqa`, or `# type: ignore` — or weaken/remove a rule — just to make a check pass. Fix the ownership boundary or type instead.

## Naming, Structure & Comments

- Use named enums / string unions for fixed wire values and reuse one shared definition across schemas, services, and tests.
- Keep functions focused; refactor functions with deeply nested control flow or mixed responsibilities.
- Prefer explicit names, types, and ownership over clever abstractions.
- **Comments:** Default to no code comments. Add a comment only when essential context cannot be read from the code itself (e.g., why a Garmin platform quirk or business constraint exists). Never restate what the code does.
