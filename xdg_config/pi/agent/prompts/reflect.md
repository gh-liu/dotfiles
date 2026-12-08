---
description: Audit recent commits, failures, and session corrections to record recurring lessons and promote 3-day patterns into guard tests or rules
argument-hint: "[commit range, session log, or repository path]"
---

Reflect on: ${@:-recent git history, test failures, and session corrections in the current repository}

Strategy:
- Inspect recent git commits (especially reverts, fixups, and bug-fix follow-ups), failing test runs, existing `LESSONS.md`, and session logs in scope; if no concrete incidents or evidence exist, report that and stop.
- Verify every cited commit SHA, file path, and failure against actual git history or logs, and group repeated symptoms into their underlying failure class rather than listing isolated instances.
- Apply a 3-day promotion gate: log failure classes seen on 1–2 distinct dates as dated `LESSONS.md` entries with evidence pointers, and propose promotion only when the same class recurs on a third distinct date (checking existing tests, lints, and rules first to avoid duplicates).
- Prefer mechanical enforcement over prose: for any 3rd-day failure class, propose a guard test, lint, type check, or CI gate first, and recommend updating instructions or skills only for irreducible judgment calls.

Output:
- Lead with new or updated 1–2 day `LESSONS.md` candidates and 3rd-day promotion candidates, separating mechanical guard proposals (tests, lints, CI checks) from irreducible rule edits.
- For each entry, cite exact dates, commit SHAs or logs, the underlying failure class, and the minimal guard or doc change proposed.
- List misses of already-covered rules or tests and any stale `LESSONS.md` entries ready to retire (omit if none).

Boundary: Read-only; do not edit `LESSONS.md`, rules, skills, tests, or git history without explicit confirmation.

Continuation: Stop with the reflection report and promotion proposals. Apply edits to `LESSONS.md`, guard tests, or rules only after explicit user confirmation.
