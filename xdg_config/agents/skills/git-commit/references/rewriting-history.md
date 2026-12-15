# Rewriting unpushed local commits

Rewrite or fold follow-up edits into unpushed local commits only when explicitly requested or confirmed.

## Verify rewrite safety first

- Record the original tip SHA and distinguish a history-only reorganization from a rewrite that also includes approved edits. For the latter, capture the intended changes before rewriting (for example, as a patch in a temporary file outside the repository, deleted after verification) so the final comparison can detect lost or unrelated work.
- Identify the earliest commit to rewrite and inspect the affected history with `git log --oneline <range>`. Stop if `git rev-list --merges <range>` lists any merges.
  - For an earlier non-root commit, set `<base>` to its parent and use `<base>..HEAD` as the range.
  - For a root commit, use `HEAD` as the range. There is no base commit: use a targeted fixup instead of `git absorb --base`.
  - For an amend, inspect only `HEAD` with `git log -1 --oneline HEAD` and `git rev-list --no-walk --merges HEAD`.
- Stop if `<earliest-sha>` already appears in any remote branch or tag (`git branch -r --contains <earliest-sha>` or `git tag --contains <earliest-sha>`). Ask whether to rewrite the current branch (requiring a force-push later) or create a new branch instead of silently building commits on an unrequested branch; confirm before proceeding if remote tracking refs are missing or stale.
- Before staging or folding, inspect `git diff --cached`. If unrelated changes are staged, stop and ask how to handle them. Never commit or unstage them to enable a rewrite.

## Fold edits into target commits

- **Earlier non-root commits:** Record `HEAD` and preview staged edits with `git absorb --dry-run --base <base>`. If targets are unambiguous, run `git absorb --base <base>` without `--whole-file` or `--force`. Inspect the resulting commits and remaining changes.
- To undo only this absorption before rebasing, verify `PRE_ABSORB_HEAD` matches the recorded tip before using `git reset --soft PRE_ABSORB_HEAD`.
- **Single target or leftover hunks:** For `HEAD`, use `git commit --amend` (add `--no-edit` only if the message still fits). For an earlier commit with a unique subject, use `git commit --fixup=<sha>`.
- **Duplicate subjects:** `git commit --fixup=<sha>` records the subject, not the SHA. Verify that generated fixups identify the intended commit by hash. For manual fixups, use `git commit -m "fixup! <full-sha>"` with its verified full hash.
- **Autosquash:** Require a clean index. Run `git rebase -i --autosquash --no-update-refs <base>` with a sequence editor that lets you check the todo list. Replace `<base>` with `--root` for a root commit. Add `--autostash` only for unstaged tracked edits.
- Verify fixup targets and reject unrelated squash actions. In a non-interactive shell, use `GIT_SEQUENCE_EDITOR=:` only after checking every squash or fixup in the range has a unique, intended target. `--no-update-refs` prevents moving other branches when `rebase.updateRefs` is enabled.
- **Conflicts:** Check `git status`. If the rebase is still in progress, run `git rebase --abort` and report the conflicting commit. If restoring the autostash failed after the rebase ended, inspect `git stash list`, preserve the stash and working tree, and report the conflict. Ask before resolving either case.

## Verify after rewriting

- Re-run applicable build and test checks on the rewritten commits.
- For a history-only rewrite, run `git diff --exit-code <original-tip> HEAD`. For a rewrite with approved edits, compare `git diff <original-tip> HEAD` with the captured expected changes (and remove any temporary patch file afterward). Investigate every unexpected difference, including generated files, before reporting equivalence.
- Check `git status --short` (and `git stash list` if `--autostash` was used) to confirm no leftover hunks, temporary files, or unapplied stashes remain unexpectedly.
- Review the [completed series](../SKILL.md#review-the-completed-series) against the original scope. If correcting it would expand the approved rewrite, stop and ask.
