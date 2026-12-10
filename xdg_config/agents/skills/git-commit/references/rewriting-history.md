# Rewriting unpushed local commits

Fold follow-up edits into unpushed local commits only when explicitly requested or confirmed.

## Verify rewrite safety first

- Record `<base>` (the parent of `<earliest-sha>`, or use `--root` when rewriting a root commit) and inspect `git log --oneline <base>..HEAD` (or `git log --oneline -n 1 HEAD` for `--amend`).
- Stop if any commit in `<base>..HEAD` (or `HEAD` for `--amend`) is a merge commit (`git rev-list --merges <base>..HEAD` or `git rev-list --no-walk --merges HEAD`).
- Stop if `<earliest-sha>` already appears in any remote branch or tag (`git branch -r --contains <earliest-sha>` or `git tag --contains <earliest-sha>`). Ask whether to rewrite the current branch (requiring a force-push later) or create a new branch instead of silently building commits on an unrequested branch; confirm before proceeding if remote tracking refs are missing or stale.

## Fold edits into target commits

- **Earlier local commits (`git-absorb` preferred):** Stage the follow-up edits first, preview with `git absorb --dry-run --base <base>`, and run `git absorb --base <base>` without blind `-w`/`--whole-file` or `-f`/`--force`. Check `git log --oneline <base>..HEAD` and `git status --short` (undo before rebasing via `git reset --soft PRE_ABSORB_HEAD`).
- **Single known target or leftover hunks:** For `HEAD` only, stage the changes and run `git commit --amend` (or `--amend --no-edit` if the message still matches). For a specific earlier commit—or staged hunks `git-absorb` skipped—run `git commit --fixup=<sha>`.
- **Autosquash:** Ensure the index is clean—commit non-fixup staged edits first rather than unstaging when a file mixes staged and unstaged changes—then run `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --autostash <base>` (omit `--autostash` if the working tree is clean). On conflict, run `git rebase --abort`, report the conflicting commit, and ask for confirmation instead of force-resolving.

## Verify after rewriting

- Re-run applicable build and test checks on the rewritten commits.
- Re-check each rewritten commit's subject, `Problem:`, and `Solution:` against its final diff—reword the message if scope widened within one logical purpose, or split out edits that no longer fit—then inspect `git log --stat <base>..HEAD` and `git status --short`.
