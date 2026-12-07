# Subagent, Oracle & Explorer

## When to delegate (`subagent`)

- **Delegate** bounded investigation, planning, diagnosis, scoped implementation, parallel worktree edits, or verification that would generate large intermediate context and can return one reviewable handoff.
- **Keep in parent** for simple lookups, tiny edits, tight back-and-forth, or tasks needing parent conversation context, MCP tools, parent extensions, or dynamic providers (not inherited by children).
- **Do not duplicate** a delegated investigation in the parent.

## Writing the `task` brief

The child is one-shot and cannot see the parent conversation:
- Reference exact paths, line ranges, and symbols instead of pasting large blocks.
- State scope, non-goals, allowed write paths (or set `readOnly: true` for inspection/planning), and user approvals/constraints.
- Isolate parallel writable children in separate `cwd` worktrees. Writable children are not OS-sandboxed; edits persist after cancellation and must never bypass required approvals.
- Specify required verification evidence and output format (validate structured output before consuming; no hidden post-processing runs on handoffs).
- Verify handoff claims and diffs before relying on them.

## Runtime environment, trust & handoff limits

- **Execution**: Synchronous and one-shot; multiple `subagent` calls in the same assistant turn run in parallel. No follow-up/resume API, cross-turn background work, nested delegation, or runtime/cost cap.
- **Tools**: Default writable children (`readOnly: false`) have `read`, `write`, `edit`, `bash`, and `codemode` (no separate `grep`/`find`/`ls`). Parent extensions, MCP tools, permission hooks, runtime-only credentials, and dynamic providers (such as extension-registered classifier/image models) are not inherited.
- **Model & thinking**: `model` resolves only against static provider/auth config (IDs may contain slashes). Missing both parent and requested `thinking` fails explicitly.
- **`cwd` & trust**: Child loads project guidance, `SYSTEM`/`APPEND_SYSTEM.md`, and skills from its effective `cwd`. Same `cwd` inherits parent trust; different `cwd` resolves trust from `<agentDir>/trust.json` (matching ancestor entries), falling back to parent trust only for subdirectories of the parent `cwd` and otherwise defaulting to untrusted.
- **Handoff limits**: Handoffs over `24,000` UTF-8 bytes or incomplete model responses fail with a child-session reference (`<agentDir>/sessions/subagents/`) rather than silently truncating; error diagnostics do not necessarily match requested output formats.

## Progress widget

- **Display**: In fullscreen TUI mode, top-level `subagent`, `oracle`, and `explorer` runs from the current turn appear above the editor: status, title, non-default model, latest child activity, and elapsed time. Finished and failed rows stay until the turn ends. The widget gets at most 5 rows plus an overflow summary, and never takes rows from the existing dock. It is hidden in regular (non-fullscreen) mode. If Pi's fullscreen layout is unrecognized, it stays hidden and warns once.
- **Configuration (`settings.json`)**: `"subagent": { "widget": false }` disables it (default `true`). Read from the effective (global + project) settings at session start. Unlike `oracle` and `explorer` settings, an invalid value warns and keeps the widget on, because it only affects display.

## Oracle (`oracle({ task, includeParentSession? })`)

Read-only expert advisor: `write`, `edit`, `subagent`, `oracle`, and `explorer` are removed; `read`, `grep`, `find`, `ls`, `bash`, and `codemode` (with configured MCP servers) remain under a prompt-enforced read-only contract (no OS sandbox).

- **Two perspectives (`includeParentSession`)**:
  - **Context-aware deep advisor (`includeParentSession: true`, default)**: appends the parent session JSONL path when available so oracle can `read` prior conversation context on demand. Best for deep invariant tracing, complex debugging, or narrowing settled trade-offs where earlier reasoning matters.
  - **Blind reviewer (`includeParentSession: false`)**: withholds the parent session path and instructs oracle not to inspect parent transcripts (renders a `Blind` badge). Best for independent review of design docs, implementation plans, or substantial diffs without parent confirmation bias—omit authorial justifications from `task` and ask oracle to paraphrase what the artifact claims before listing gaps. Note the actual isolation boundary: parent conversation turns are withheld, but project guidance (`AGENTS.md`), skills, and workspace files from `cwd` still load.
- **Writing `task`**: state the diff/scope or unresolved question, settled constraints/non-goals, and workspace-relative paths (mention uncommitted changes and untracked files explicitly so oracle inspects both `git diff` and `git ls-files --others --exclude-standard`). In context-aware mode, summarize what you already checked; in blind mode, supply only the artifact/paths and evaluation criteria.
- **Examples**:
  - *Invariant (context-aware)*: `{"task":"Reviewed diff and restart tests; one ambiguity remains: can a drain between persisting pendingLaunch and receiving provider ID create two sandboxes after recovery? Files: src/sandbox/manager.ts, src/db/sandboxes.ts. Trace that interleaving and output the invariant, failing sequence if any, and smallest fix. Ignore unrelated findings."}`
  - *Tradeoff (context-aware)*: `{"task":"Narrowed executor-state API to two designs: public discriminated union changing wire schema vs compatible wire type parsed into strict internal union at ingress. Files: src/sandbox/manager.ts, src/protocol.ts. Compare only these on illegal-state prevention, compatibility, and migration risk; recommend one and state what evidence would flip it."}`
  - *Blind review*: `{"task":"Review docs/design-webhooks.md against src/webhooks/ as a fresh reader. First paraphrase in 3-5 sentences what the doc proposes and how the current system works, then list blocking gaps, unexamined false compromises, and decisions left unmade for implementers.","includeParentSession":false}`
- **Configuration (`settings.json`)**: Optional `"oracle": { "model": "provider/model-id", "thinkingLevel": "xhigh" }` in global `<agentDir>/settings.json` or a trusted project's `.pi/settings.json` (merges field-by-field; unset fields inherit from parent). Unknown keys, invalid values, unresolvable models, or broken config files fail explicitly without fallback. Full sessions persist under `<agentDir>/sessions/oracle/`.

## Explorer (`explorer({ task })`)

Fast read-only reconnaissance subagent: `write`, `edit`, `subagent`, `oracle`, and `explorer` are removed; `read`, `grep`, `find`, `ls`, `bash`, and `codemode` (with configured MCP servers) remain under a prompt-enforced read-only contract (no OS sandbox).

- **Writing `task`**: keep each call focused on one concrete question; split independent lookups into parallel `explorer` calls in the same turn, and name uncommitted changes or specific git refs explicitly when relevant. When available, the parent session JSONL path is appended automatically so explorer can inspect prior context with `read`.
- **Configuration (`settings.json`)**: Optional `"explorer": { "model": "provider/model-id", "thinkingLevel": "low" }` in global `<agentDir>/settings.json` or a trusted project's `.pi/settings.json` (merges field-by-field; unset fields inherit from parent). Unknown keys, invalid values, unresolvable models, or broken config files fail explicitly without fallback. Full sessions persist under `<agentDir>/sessions/explorer/`.
