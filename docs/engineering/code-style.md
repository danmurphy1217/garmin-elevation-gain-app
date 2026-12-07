# Code Style, Types & Automated Guardrails

Architecture and type rules should be enforced mechanically by linters, type checkers, and AST guard checks — not left to memory or manual review.

## Automated Guardrails

When runtime code is added, enforce these checks locally and in CI:

1. **Layer import boundaries & import hygiene (AST / lint guard):**
   - Mechanically verify the allowed import graph defined in [architecture.md](architecture.md) (for example: `api`/`routes` only imports `services` and `contracts`, never `storage` or `providers` directly; `core` stays pure with zero I/O or live-clock calls).
   - **TypeScript (`worker/`):** Enforced via our TypeScript Compiler API AST guard (`worker/tests/architecture/astGuard.ts`): use `@/*` (`src/*`) and `@tests/*` (`tests/*`) path aliases (ban `../` parent-relative imports), ban circular imports, ban `as unknown as ...` double-casts, ban raw string literal comparisons in `src/` (use enums or named constants), and ban `.skip` / `.only` / `.todo` in tests.
   - **Python (any local tooling/scripts):** Enforce with `ruff` (`TID251` banned imports/APIs) and lightweight Python `ast` guard tests.
2. **Strict static typing & typed models over raw JSON/dictionaries:**
   - Parse and validate raw JSON, dicts, and external payloads into **explicit typed models at the boundary** — never pass raw `dict`, `Record<string, unknown>`, or untyped JSON objects across services or core logic.
   - **TypeScript (`worker/`):** `strict: true` (`tsc --noEmit`), forbid explicit `any`. Validate untrusted external payloads (Garmin API responses, KV reads, HTTP inputs) at the boundary using **Zod** schemas inferred into typed interfaces/DTOs.
   - **Python (any local tooling/scripts):** Use **Pydantic** (`BaseModel`) for structured models and boundary parsing. Run `ruff` (with `TID251` banning `typing.Any`) and `ty` (pin zero-hit rules to `"error"`).
   - **Monkey C (`watch/`):** Enable strict compiler type-checking (`-l 3` in `monkey.jungle`) and deserialize `makeWebRequest` / `Storage` dictionaries immediately at the boundary into dedicated typed classes rather than passing string-keyed `Dictionary` objects through views.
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
