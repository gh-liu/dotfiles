# subagent design

This document records implementation and UI details for maintainers. The model-facing runtime contract remains in `README.md`; tool metadata and input/output schemas remain the source of truth for the tool API.

## Architecture (DDD layers)

The extension is organized into four layers:

- `domain/`: Core types (`ExecutionBoundary`, `Details`, `Result`), role tool/prompt policy (`role-policy.ts`), UTF-8 output bounds (`bounds.ts`), per-turn handoff validation and session-ID metadata formatting (`handoff.ts`), and the `ChildSession` aggregate root (`child-session.ts`) which owns the session lock lease, runs one bounded turn with incremental usage/handoff boundaries, and guarantees idempotent teardown via `close()`.
- `application/`: Thin use-case orchestration (`delegation-service.ts`) routing new vs resumed `subagent` calls and `scout`/`oracle` runs, ensuring `try/finally` resource cleanup.
- `infrastructure/`: Pi SDK and persistence adapters — `session-repository.ts` (read-only JSONL probe, `subagent_meta` customEntry validation, locked checkout for create/resume), `lock-registry.ts` (in-process per-session mutex), `pi-runtime.ts` (model parsing, trust resolution, in-memory child settings), `role-settings.ts`, `path-utils.ts`, and `telemetry.ts` (per-turn incremental live & final usage tracking).
- `interfaces/`: External adapters — `tools/` (`subagent.ts`, `scout.ts`, `oracle.ts`, `oracle-prompts.ts`) and `ui/` (`renderer.ts`, `widget.ts`, `widget-state.ts`, `format.ts`, `role-icons.ts`, `shimmer.ts`).

## Session resume invariants

- Only `subagent` is resumable (`scout` and `oracle` remain one-shot).
- Creating a `subagent` appends a versioned `subagent_meta` custom entry (`role`, `writeBoundary`, `originalCwd`, `initialModel`, `initialThinking`) that flushes alongside the first persisted message.
- Resuming probes `<agentDir>/sessions/subagents/` read-only before calling `SessionManager.open()`, rejects missing/corrupted/cross-role/empty sessions without creating files, enforces immutable `writeBoundary` and `cwd`, defaults to the session's previous model and thinking (failing explicitly if unavailable), and acquires an in-process per-session mutex.
- Each turn records prior entry IDs and entry count before `prompt()`, validates only new assistant replies, and aggregates only incremental turn usage.

## Progress widget

In fullscreen TUI mode, top-level child runs are displayed above the editor. Each run occupies one row with status, tool metadata (including `Resumed` when continuing an existing subagent), title, latest activity, and elapsed time. The widget is hidden in regular mode, keeps a bounded number of rows, and reports overflow without changing the child session result. A disabled or unrecognized fullscreen layout leaves the widget hidden and emits at most one warning.

The widget is display-only. It does not alter child permissions, cancellation, handoff contents, or persisted session records. Its settings are read from the effective settings at session start.
