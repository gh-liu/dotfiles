---
name: git-commit
description: Plan, stage, and verify atomic Git commits. Use when deciding commit boundaries, checking a series for atomicity, drafting commit messages, or folding follow-up edits into unpushed commits.
metadata:
  kind: tactic
  uses: problem-definition, behavior-testing, code-reading
---

# Git commit

A commit is the smallest coherent change that solves one stated problem and can be verified on its prerequisites; compiling alone does not prove the intended behavior. If asked only to draft or review a message, propose a split, or audit a commit series's boundaries, inspect without mutating Git. For a straightforward change, check the boundary directly and skip the series plan.

## Design the series before staging

- Inspect full `git status` (to catch in-progress merges, rebases, cherry-picks, or reverts that `git status --short` hides, such as `git merge --no-commit`), `git status --short` (use `-uall` only on targeted untracked directories), both `git diff --cached` and `git diff`, relevant untracked files, and recent commits. Stop if an existing Git operation is in progress unless the task explicitly asks to continue it. Record `<base>` and `<tip>`: use the requested range for an existing read-only series audit, or the post-action `HEAD` for new or rewritten commits.
- Derive the intended outcomes from the request, contracts, and tests before assigning files. Trace shared code to other callers, including those whose files did not change.
- For a mixed change, follow [commit boundaries](references/commit-boundaries.md). Map each proposed subject to one problem, the observable result, prerequisites, a decisive check (able to distinguish before/after behavior or protect refactoring invariants), and the hunks that belong with it. Order by dependency, not implementation chronology.
- Split independently useful outcomes. Keep necessary callers, tests, docs, and generated artifacts with the change they validate. Combine steps that need a later commit to fulfill their own claim. There is no target commit count.
- If pending edits complete or correct an unpushed commit, identify the target commit before folding them in (see rewriting rules below).

## Stage and commit atomically

- Commit on the current checked-out branch by default; do not create a new branch (including temporary rewrite or backup branches) unless explicitly requested.
- Stage explicit paths or hunks, not the entire working tree. If the index contains unrelated changes, stop and clarify before staging or committing; a plain `git commit` would include them.
- Check repository generation rules and verify that project-required hooks are active and runnable before committing; stop and report any mismatch if a required hook is absent or cannot run safely. When staging partial or mixed hunks, or when a pre-commit hook fails or may modify the index, follow [splitting hunks](references/splitting-hunks.md) for hook checks and isolated snapshot verification.
- Review `git diff --cached` against its intended outcome. Regenerate required outputs and run checks before committing when unstaged edits cannot affect them; otherwise guard whole-tree hooks or generators and verify the committed snapshot cleanly via [splitting hunks](references/splitting-hunks.md).
- Never pass `--no-verify` unless explicitly requested. If a hook fails, fix and re-stage in-scope causes or report the blocker. If a hook may modify the index, follow [splitting hunks](references/splitting-hunks.md) to snapshot and verify hook-introduced changes on both success and failure.
- Confirm each commit with `git show --stat -1` and `git status --short`, verifying that remaining work is intact. Report any failed, skipped, or blocked check with its reason.

## Review the completed series

- Read `git log --reverse --stat <base>..<tip>` and `git diff <base> <tip>`. For new commits, set `<base>` to the starting tip and `<tip>` to `HEAD`; for a rewrite, set `<base>` to the parent of the earliest rewritten commit and `<tip>` to `HEAD`; for an existing read-only series audit, keep the requested `<base>` and `<tip>`. For a root series, inspect `git log --reverse --stat <tip>` for the sequence and `git diff "$(git hash-object -t tree /dev/null)" <tip>` for the net diff.
- Compare each subject and body with its own patch (`git show <sha>`). Flag any later commit that supplies a missing caller, test, generated file, or lint fix for an earlier commit.
- Compare the net change with the intended scope and verify the integrated result. If a check ran only on the final tree, identify which intermediate commits remain unverified. Report skipped checks or misplaced changes.

## Fold follow-up edits into local commits

Require explicit request or confirmation for every history rewrite except a direct `git commit --amend` of the current task's just-created, verified-unpublished, non-merge `HEAD` to fold in a related follow-up edit. Stop on merges, and verify `HEAD` still equals the target SHA created in this task before amending. Before running `git-absorb`, `--fixup`, `--amend`, or `rebase --autosquash`, read [references/rewriting-history.md](references/rewriting-history.md) for the required safety checks, folding commands, conflict recovery, and post-rewrite verification.

## Write clear commit messages

- Match recent subject formats (`scope: subject` or `type(scope): subject`). For Conventional Commits, pick a type (`fix`, `feat`, etc.) and a scope for the affected component. Write imperative subjects (*"If applied, this commit will `<subject>`"*), around 50 characters, no trailing period, with a blank line before the body.
- Default to a body using `Problem:` (the observable need or prior behavior) and `Solution:` (how the change addresses it), written fresh (never reuse a stale message file) unless the repository defines its own body convention or template. Skip the body only for purely mechanical, self-evident edits (e.g. a typo or simple reorder).
- Use the project's terms. Describe the prior behavior or unmet requirement in `Problem:`, not a failure of a mechanism introduced by this commit. Tie each `Solution:` point to that need and claim only what this diff delivers.
- Apply message requirements to each final commit's complete patch against its parent; temporary fixup commits are exempt. When folding edits into an existing commit, refresh the target subject, body, and verification claims if the combined patch requires it.
- Re-check the subject after drafting the body so it covers the entire patch rather than only the initial task or part of `Solution:`. If one concise subject cannot cover every `Solution:` point without joining unrelated actions, split the commit.
- For higher-risk or behavior-changing commits, add compact `Verified:` (exact checks run, baseline or mutation check, and counts) and `Not verified:` (untested environments, live accounts, or skipped suites) sections. Support scope and performance claims with the diff or measurements; use prose for a single point and bullets for distinct points:

```text
fix(export): preserve leading zeros in account IDs

Problem:
Exporting account ID 00123 produces 123 in the CSV. On import, that row
no longer matches the original account.

Solution:
Write the account ID to the CSV using its original string value instead of
coercing it to a number.

Verified:
- pytest tests/test_export.py: 14 pass (new round-trip test for 00123 red on HEAD before fix).

Not verified:
- Excel locale auto-formatting on Windows.
```

References: Chris Beams, *How to Write a Git Commit Message*; Kim Herzig and Andreas Zeller, *The Impact of Tangled Code Changes*; Leslie Lamport, *State the Problem Before Describing the Solution*; Scott Chacon and Ben Straub, *Pro Git*.
