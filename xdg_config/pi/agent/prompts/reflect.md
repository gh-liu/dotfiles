---
description: Audit recent commits, failures, and session corrections to record recurring lessons and promote 3-day patterns into guard tests or rules
argument-hint: "[commit range, session log, or repository path]"
---

Reflect on: ${@:-recent git history, test failures, and session corrections in the current repository}

Strategy:
- Inspect recent git commits (especially reverts, fixups, and bug-fix follow-ups), failing test runs, existing `LESSONS.md`, and session logs in scope; if no concrete incidents or evidence exist, report that and stop.
- Group repeated symptoms into their underlying failure class, logging 1–2 distinct dates as `LESSONS.md` entries and proposing promotion only on a third distinct date (checking existing guards and rules first to avoid duplicates).
- For 3rd-day promotions, prefer mechanical enforcement (guard tests, lints, type checks, CI gates) over prose, proposing rule or skill edits only for irreducible judgment calls.

Output:
- Lead with `LESSONS.md` additions/updates and 3rd-day promotion proposals, separating mechanical guards from rule edits.
- For each item, cite exact dates, verified commit SHAs or logs, the underlying failure class, and the minimal proposed change.
- Note misses of already-covered rules or tests and any stale `LESSONS.md` entries ready to retire (omit if none).

Boundary: Read-only; do not edit `LESSONS.md`, rules, skills, tests, or git history without explicit confirmation.

Continuation: Stop with the reflection report and promotion proposals. Apply edits to `LESSONS.md`, guard tests, or rules only after explicit user confirmation.
