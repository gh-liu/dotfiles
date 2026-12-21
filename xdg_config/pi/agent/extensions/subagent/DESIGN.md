# subagent design

This document records implementation and UI details for maintainers. The model-facing runtime contract remains in `README.md`; tool metadata and input/output schemas remain the source of truth for the tool API.

## Session architecture

`subagent`, `scout`, and `oracle` create fresh Pi sessions with different trust and tool boundaries. `subagent` is the writable or strict-readonly execution path; `scout` is prompt-enforced read-only factual exploration; `oracle` is prompt-enforced read-only expert review. Session runner, environment preparation, telemetry, and renderer remain separate so setup failures, cancellation, and child-session records can be handled independently.

## Progress widget

In fullscreen TUI mode, top-level child runs are displayed above the editor. Each run occupies one row with status, tool metadata, title, latest activity, and elapsed time. The widget is hidden in regular mode, keeps a bounded number of rows, and reports overflow without changing the child session result. A disabled or unrecognized fullscreen layout leaves the widget hidden and emits at most one warning.

The widget is display-only. It does not alter child permissions, cancellation, handoff contents, or persisted session records. Its settings are read from the effective settings at session start.
