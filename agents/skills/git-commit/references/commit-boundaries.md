# Choose commit boundaries

Design the series from the reviewer's perspective: what becomes true at each commit, and how could the reviewer check it without reading later patches?

## Test the proposed split

- **State the difference.** For each candidate, name a case that fails before it and passes after it. For a refactor, state what changes internally and what observable behavior must stay the same. A new file or passing build alone is not an outcome.
- **Test the boundary in both directions.** If one part can ship or be reverted while the other remains useful and correct, consider separate commits. If removing either part leaves a broken contract, misleading docs, or a missing safeguard, keep them together.
- **Check prerequisites.** A reusable contract, migration, or refactor can stand alone if it has its own check and leaves existing callers working. A consumer may depend on it; record that dependency and revert consumers first. Do not invent a temporary interface just to split a diff.
- **Assign the hunks.** Trace the changed entry points through shared code. Check unaffected callers for regressions. Allocate each hunk to the earliest commit that needs it, including test fixtures, formatting, and generated output. Leave unrelated work outside the series.

For a non-obvious split, use a short outline: `subject → problem → result → requires → check`. Map mixed files by hunk, not by directory. If two candidates have the same result and neither can be checked alone, combine them.

## Examples

**A prerequisite with its own contract.** An importer must identify accounts that lack a contact address. One commit can define how to generate a reserved placeholder and prove that login and delivery reject it. A dependent commit can register imported accounts using that placeholder. The first subject should not claim that import now works.

**A valid smaller boundary.** If a blocklist policy already needs to reject traffic for a reserved email domain, enforcing that rejection has value before any placeholder-address generator exists. Describe and test that policy instead of pulling generation into the commit just to make it look complete.

**Separate lifecycle changes.** Registering an account with an external ID and adding a verified phone number later have different acceptance cases. Split them if registration works without enrichment and enrichment preserves the original account. Keep conflict protection with the first write that could associate the wrong account.

**An accidental dependency.** Changing a shared resolver for group imports also changes direct imports. Check both callers before claiming the change is group-only. If the other behavior conflicts with the agreed scope, resolve that conflict before staging; a narrower subject cannot fix it.
