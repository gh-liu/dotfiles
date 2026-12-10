# Splitting mixed edits and verifying intermediate commits

## Stage selected hunks non-interactively

- Export the file diff with `git diff -- <path>` into a temporary patch file and keep only the intended hunks.
- To split within a single hunk, keep skipped original lines as context (` `) and arrange the remaining additions so the patched text reads in the intended order.
- Validate the edited patch with `git apply --cached --recount --check <patch>` before applying it with `git apply --cached --recount <patch>`.
- Remove the temporary patch file afterward and verify staged content with `git diff --cached -- <path>`.

## Verify an intermediate commit cleanly

- When splitting commits leaves unstaged edits in the working tree that could mask a broken intermediate commit, verify that commit in a clean detached worktree:
  `git worktree add --detach /tmp/<name> <sha>`
- Use the detached worktree only for read-only build, typecheck, or test verification—never create branches or land commits inside it.
- Always remove `/tmp/<name>` afterward—even on failure—with `git worktree remove /tmp/<name>` (and confirm with `git worktree list` if removal fails).
