# Delivery Guide

Practical workflow for keeping changes small, reviewable, and reliably verified.

## Branch & PR Workflow

- Work on focused feature branches off `main` (one logical slice per PR, e.g., Step 0 spike, aggregation core, Worker endpoints, Watch Glance, Stair Stepper recorder).
- Open pull requests as drafts (`gh pr create --draft`) while iterating; mark ready (`gh pr ready`) once local verification passes.
- Do not push or open a PR for analysis-only or planning-only tasks, or when asked to keep work local.

## Pre-Merge PR Review Passes

Before marking a code PR ready for review/merge, run four explicit review passes (ideally with fresh context against the full diff):

1. **Correctness:** Logic bugs, timezone/unit edge cases, spec & contract compliance, and architectural layer boundaries.
2. **Security:** Authentication/token handling, input validation, secret/PII leakage (including scrubbed cassettes and logs), and unsafe defaults.
3. **Scalability & Reliability:** Connect IQ watch memory/CPU budgets, Cloudflare Worker execution/KV limits, idempotency, rate limits, retries, and partial-failure behavior.
4. **Test Gaps:** Missing behavior-contract tests, boundary cases, layer mocking-matrix compliance, and cassette/factory discipline.

## Pre-Handoff Verification Checklist

Before committing, opening a PR, or handing off work:

- Review the complete `git diff` — keep unrelated cleanup out of a focused change.
- Compare behavior against [SPEC.md](../../SPEC.md), [docs/decisions.md](../decisions.md), and the request.
- Run checks proportionate to the change (TypeScript typecheck + unit tests for `worker/`; Connect IQ build + simulator check for `watch/`).
- **Never claim a check passed unless you ran it and observed it succeed.**
- Verify no secrets, tokens, `.der` keys, `.fit` files, or personal account data are staged or untracked in the commit.
- Clearly separate verified facts from assumptions, and report any remaining uncertainty or untested hardware paths (e.g., tested in Simulator vs. verified on physical Enduro 3).

## CI Ownership

- Resolve any failing CI check before merging: distinguish real regressions, branch drift, and infrastructure flakes.
- Never disable a linter rule, type check, or test merely to make CI green.

## Writing Style

- Use clear, direct, natural language in docs, commit messages, and PR descriptions.
- Lead with the outcome: what changed, why, how it was verified, and any open risks or follow-ups.
- Do not hide uncertainty behind confident phrasing.
