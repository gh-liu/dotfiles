# Splitting mixed edits and verifying intermediate commits

## Stage selected hunks non-interactively

- For an untracked new file that clearly belongs to the task, record it first with `git add -N -- <path>` so it appears in `git diff`. If staging fails or is aborted, clear only the intent-to-add entry you created (`git reset -- <path>`).
- Export the file diff with `git diff --no-ext-diff --no-textconv -- <path>` into a temporary patch file and keep only the intended hunks.
- To split within a single hunk, keep skipped original lines as context (` `) and arrange the remaining additions so the patched text reads in the intended order.
- Validate the edited patch with `git apply --cached --recount --check <patch>` before applying it with `git apply --cached --recount <patch>`.
- Remove the temporary patch file afterward and verify staged content with `git diff --cached -- <path>`.

## Check hooks and commit isolation

- On Git versions that support config-defined hooks, enumerate active hooks with `git hook list --show-scope <event>` to catch `hook.<name>.event` / `hook.<name>.command` entries. Also inspect the effective hook directory with `git rev-parse --path-format=absolute --git-path hooks` (and `git config --show-origin --get core.hooksPath` to trace overrides). Check required hook files/commands, executability, dependencies, and whether they read the whole working tree or stage files.
- When committing from a linked worktree or a separate checkout, compare its effective hooks with the primary checkout. Linked worktrees share `.git/hooks` and tracked hook paths, but can miss hooks under an untracked or ignored `core.hooksPath` (or worktree-local config); source archives omit Git metadata and ignored local tools.
- If a hook or generator reads the full working tree while later unstaged edits affect its inputs, partial staging does not isolate the commit. Stop before committing and ask how to isolate (for example, stashing later edits first); never simulate isolation by redirecting `GIT_WORK_TREE` or `GIT_INDEX_FILE` to a copied tree.
- If a required hook is absent or cannot run safely, stop before committing and report the mismatch. Do not silently disable hooks, change Git configuration, or treat a manual build as proof that the hook ran.
- When a hook may modify the index, record `git write-tree` before committing. After a successful commit, inspect `git diff <pre-tree> HEAD`. After a failed commit, inspect `git diff --cached <pre-tree>` before re-staging or exiting so hook-introduced index changes are reported while preserving user work.

## Verify a committed snapshot

- When unstaged edits could mask a broken intermediate commit, create a temporary detached worktree with `git worktree add --detach <unused-path> <sha>`. Verify the checked-out SHA and clean initial status; do not create a branch or commit there.
- Run the repository's checks for this snapshot. If generation is required, regenerate there and compare tracked differences and new files against the committed outputs, distinguishing reproducible drift from documented generator noise.
- Remove only the temporary verification worktree you created (`git worktree remove <unused-path>`), including after failed checks. If checks or regeneration dirtied that worktree, confirm it matches `<unused-path>`, has no new commits, and contains only check/generator outputs before removing with `git worktree remove --force <unused-path>`. If removal still fails or unexpected files exist, inspect `git worktree list` and report leftovers.
