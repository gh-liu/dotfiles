# Status footer

The footer shows the current activity, model, session usage, and context usage.

The session name follows the Git branch, or the directory when there is no
branch, and refreshes on rename. The footer omits unnamed sessions, truncates
long names to 32 columns, and hides the session name before the branch on narrow
terminals.

## Usage totals

Token and cost totals include assistant messages, tool results, compactions,
branch summaries, and standalone `usage` entries such as background cache
warming. The footer sums reported input and output tokens and total costs
across providers. Output already includes reasoning tokens. The cache hit ratio
comes from the latest assistant request. Background costs appear on the next
normal snapshot refresh.

The `(auto)` compaction indicator reads Pi's live runtime settings
(`pi.getSettings()`). Changes made via `/settings` appear on the next render;
external edits to `settings.json` require `/reload`.

## Architecture

- `format.ts` — Nord palette, `NO_COLOR` fallback, token formatting, and directory abbreviation.
- `activity.ts` — Pure activity state machine and spinner display metadata.
- `snapshot.ts` — Session usage aggregation, subscription detection, and live `autoCompact` reading.
- `editor-border.ts` — Thinking-colored editor borders with model/provider metadata and scroll overflow indicators.
- `footer.ts` — Status item assembly and priority-based responsive layout.
- `index.ts` — Pi extension entrypoint, spinner clock, and TUI lifecycle wiring.
