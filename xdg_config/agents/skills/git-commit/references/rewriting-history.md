# Rewriting unpushed local commits

Fold follow-up edits into unpushed local commits only when explicitly requested or confirmed.

## Verify rewrite safety first

- Identify the earliest commit to rewrite and inspect the affected history with `git log --oneline <range>`. Stop if `git rev-list --merges <range>` lists any merges.
  - For an earlier non-root commit, set `<base>` to its parent and use `<base>..HEAD` as the range.
  - For a root commit, use `HEAD` as the range. There is no base commit: use a targeted fixup instead of `git absorb --base`.
  - For an amend, inspect only `HEAD` with `git log -1 --oneline HEAD` and `git rev-list --no-walk --merges HEAD`.
- Stop if `<earliest-sha>` already appears in any remote branch or tag (`git branch -r --contains <earliest-sha>` or `git tag --contains <earliest-sha>`). Ask whether to rewrite the current branch (requiring a force-push later) or create a new branch instead of silently building commits on an unrequested branch; confirm before proceeding if remote tracking refs are missing or stale.
- Before staging or folding, inspect `git diff --cached`. If unrelated changes are staged, stop and ask how to handle them. Never commit or unstage them to enable a rewrite.

## Fold edits into target commits

- **Earlier non-root commits (`git-absorb` preferred):** Stage the follow-up edits first, preview with `git absorb --dry-run --base <base>`, and run `git absorb --base <base>` without blind `-w`/`--whole-file` or `-f`/`--force`. Check `git log --oneline <base>..HEAD` and `git status --short` (undo before rebasing via `git reset --soft PRE_ABSORB_HEAD`).
- **Single known target or leftover hunks:** For `HEAD` only, stage the changes and run `git commit --amend` (or `--amend --no-edit` if the message still matches). For a specific earlier commit—or staged hunks `git-absorb` skipped—run `git commit --fixup=<sha>`.
- **Autosquash:** Require a clean index. Run `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash <base>`, replacing `<base>` with `--root` for a root commit. Add `--autostash` only for unstaged tracked edits.
- **Conflicts:** Check `git status`. If the rebase is still in progress, run `git rebase --abort` and report the conflicting commit. If restoring the autostash failed after the rebase ended, inspect `git stash list`, preserve the stash and working tree, and report the conflict. Ask before resolving either case.

## Verify after rewriting

- Re-run applicable build and test checks on the rewritten commits.
- Re-check each rewritten commit's subject, `Problem:`, and `Solution:` against its final diff—reword the message if scope widened within one logical purpose, or split out edits that no longer fit—then inspect `git log --stat <range>` (or `git show --stat HEAD` for an amend) and `git status --short`.
