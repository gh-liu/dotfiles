# Delegation

## When to delegate

Delegate only if the child can complete the task from a self-contained brief and return one result the parent can verify.

### Delegate when

- **A single investigation would generate a lot of intermediate output.** For example, trace a data flow across dozens of files and return only the relevant paths, findings, and evidence. Use `scout` for factual exploration (files, read-only shell/git, or MCP) and `subagent` with `readOnly: true` for deeper analysis that needs hard tool-level no-shell guarantees. No parallel task is needed.
- **Tasks can proceed independently.** Plan changes to independent components, investigate separate failure hypotheses in parallel, or split an authorized implementation across separate worktrees.
- **Isolation is part of the check.** Have a fresh agent implement an approved plan without relying on prior discussion, or run verification or an ablation in a separate worktree.

### Keep in the parent when

- The task is a quick lookup, a tiny edit, or needs frequent back-and-forth.
- The child would need conversation history that the brief cannot capture, parent extensions, or dynamic providers (use `scout` or `oracle` when only read-only MCP tools are needed).

## Choosing between tools

- **`codemode`**: Batch known operations, such as reading several files or running independent checks.
- **`scout`**: Collect facts across local files, read-only shell/git, or configured MCP servers (e.g., web search); multiple `scout` calls can run in parallel. Give a self-contained `task` and short `description`. Expect concise citations, not a diagnosis.
- **`worker`**: Delegate approved implementation and verification. Worker verifies the outcome and reports changes, checks, and remaining gaps. It stops for unresolved design decisions, approvals, or changes in scope.
- **`oracle`**: Seek an expert judgment or independent review, such as whether a proposed fix preserves an invariant.

- **`subagent`**: Use only if no specialist fits, for example for isolated diagnosis or experiments.

## Writing the `task` brief

Each child runs once. Provide a self-contained brief. Oracle can consult the parent transcript when `includeParentSession` is enabled.

- Reference exact paths, line ranges, and symbols instead of pasting large blocks.
- State scope, non-goals, allowed write paths (or set `readOnly: true` for inspection/planning), and user approvals/constraints.
- Isolate parallel writable children in separate `cwd` worktrees. Writable children are not OS-sandboxed; edits persist after cancellation and must never bypass required approvals.
- Specify required verification evidence and output format (validate structured output before consuming; no hidden post-processing runs on handoffs).
- Verify handoff claims and diffs before relying on them.

# Worker

Use the shared runtime and safety rules under **Subagent**. Include acceptance checks and allowed write paths in the brief.

## Settings

Optionally set `"worker": { "model": "provider/model-id", "thinkingLevel": "high" }` in settings.json. Each field resolves independently: call arguments (`model`, `thinking`) → trusted parent project → global → parent session. A worktree `cwd` changes the execution environment, not the delegating project's role settings. Invalid settings fail before launch.

# Subagent

`subagent` inherits the parent model and thinking level unless overridden by the call. It ignores `worker` settings and implementation instructions.

## Shared runtime for Subagent and Worker

- **Execution**: Synchronous and one-shot; multiple `subagent` or `worker` calls in the same assistant turn run in parallel. No follow-up/resume API, cross-turn background work, nested delegation, or runtime/cost cap.
- **Tools**: Default writable children (`readOnly: false`) have `read`, `write`, `edit`, `bash`, and `codemode` (no separate `grep`/`find`/`ls`). Parent extensions, MCP tools, permission hooks, runtime-only credentials, and dynamic providers (such as extension-registered classifier/image models) are not inherited.
- **Model & thinking**: `model` resolves only against static provider/auth config (IDs may contain slashes). Missing both parent and requested `thinking` fails explicitly.
- **`cwd` & trust**: Child loads project guidance, `SYSTEM`/`APPEND_SYSTEM.md`, and skills from its effective `cwd`. Same `cwd` inherits parent trust; different `cwd` resolves trust from `<agentDir>/trust.json` (matching ancestor entries), falling back to parent trust only for subdirectories of the parent `cwd` and otherwise defaulting to untrusted.
- **Handoff limits**: Handoffs over `24,000` UTF-8 bytes or incomplete model responses fail with a child-session reference (`<agentDir>/sessions/subagents/`) rather than silently truncating; error diagnostics do not necessarily match requested output formats.

# Scout

## Tools & boundaries

Scout runs in the parent working directory with `read`, `grep`, `find`, `ls`, `bash`, and `codemode` (with configured MCP servers) under a prompt-enforced read-only contract (no OS sandbox, nested delegation, or parent history). Multiple `scout` calls in one turn run in parallel. Use `subagent` with `readOnly: true` when you need hard tool-level read-only guarantees without shell or MCP. Sessions persist under `<agentDir>/sessions/scout/`.

## Settings

Configure `"scout": { "model": "provider/model-id", "thinkingLevel": "low" }` in global or trusted project settings, merged field-by-field like Oracle. Thinking defaults to `low`. Missing or unresolvable models fail without falling back to the parent. Callers cannot override the model, thinking level, or tools.

# Oracle

Read-only expert advisor: `write`, `edit`, `subagent`, `worker`, `scout`, and `oracle` are removed; `read`, `grep`, `find`, `ls`, `bash`, and `codemode` (with configured MCP servers) remain under a prompt-enforced read-only contract (no OS sandbox).

## When to consult Oracle

The parent agent decides whether to call Oracle. `/review` alone does not trigger a call.

- **Explicit request**: The user specifically asks for Oracle, even on a routine task.
- **Independent review**: Seek a second opinion on a high-impact design, implementation plan, or major change. You do not need an unresolved question first, especially when reviewing your own work.
- **Unresolved issue**: After investigating, consult Oracle if a key trade-off, risk to an invariant, or cross-file failure remains unresolved.

Otherwise, handle routine reviews, searches, and edits in the parent session.

## How to consult Oracle

- **Two perspectives (`includeParentSession`)**:
  - **Blind reviewer (`includeParentSession: false`, default)**: withholds the parent session path and instructs oracle not to inspect parent transcripts (renders a `Blind` badge and includes `blind` in the progress widget's metadata). Best for independent review of design docs, implementation plans, or substantial diffs without parent confirmation bias—omit authorial justifications from `task` and ask oracle to paraphrase what the artifact claims before listing gaps. Note the actual isolation boundary: parent conversation turns are withheld, but project guidance (`AGENTS.md`), skills, and workspace files from `cwd` still load.
  - **Context-aware deep advisor (`includeParentSession: true`)**: appends the parent session JSONL path when available so oracle can `read` prior conversation context on demand. Best for follow-up reviews, deep invariant tracing, complex debugging, or narrowing settled trade-offs where earlier reasoning matters.
- **Writing `task`**: state the diff/scope or unresolved question, settled constraints/non-goals, and workspace-relative paths (mention uncommitted changes and untracked files explicitly so oracle inspects both `git diff` and `git ls-files --others --exclude-standard`). In blind mode, supply only the artifact/paths and evaluation criteria; in context-aware mode, summarize what you already checked.
- **Examples**:
  - *Blind review (default)*: `{"task":"Review docs/design-webhooks.md against src/webhooks/ as a fresh reader. First paraphrase in 3-5 sentences what the doc proposes and how the current system works, then list blocking gaps, unexamined false compromises, and decisions left unmade for implementers."}`
  - *Invariant (context-aware)*: `{"task":"Reviewed diff and restart tests; one ambiguity remains: can a drain between persisting pendingLaunch and receiving provider ID create two sandboxes after recovery? Files: src/sandbox/manager.ts, src/db/sandboxes.ts. Trace that interleaving and output the invariant, failing sequence if any, and smallest fix. Ignore unrelated findings.","includeParentSession":true}`
  - *Tradeoff (context-aware)*: `{"task":"Narrowed executor-state API to two designs: public discriminated union changing wire schema vs compatible wire type parsed into strict internal union at ingress. Files: src/sandbox/manager.ts, src/protocol.ts. Compare only these on illegal-state prevention, compatibility, and migration risk; recommend one and state what evidence would flip it.","includeParentSession":true}`
## Configuration

Optionally set `"oracle": { "model": "provider/model-id", "thinkingLevel": "xhigh" }` in global `<agentDir>/settings.json` or a trusted project's `.pi/settings.json` (merges field-by-field; unset fields inherit from parent). Unknown keys, invalid values, unresolvable models, or broken config files fail explicitly without fallback. Full sessions persist under `<agentDir>/sessions/oracle/`.

# Progress widget

- **Display**: In fullscreen TUI mode, top-level `subagent`, `worker`, `scout`, and `oracle` runs from the current turn appear above the editor: status, tool name with metadata (`RO`, `blind`, non-default model, and effective thinking level when applicable), title, latest child activity, and elapsed time. `RO` indicates Scout/Oracle's advisory read-only mode or strict read-only mode for Subagent and Worker. Finished and failed rows stay until the turn ends. The widget gets at most 5 rows plus an overflow summary, and never takes rows from the existing dock. It is hidden in regular (non-fullscreen) mode. If Pi's fullscreen layout is unrecognized, it stays hidden and warns once.
- **Configuration (`settings.json`)**: `"subagent": { "widget": false }` disables it (default `true`). Read from the effective (global + project) settings at session start. Unlike role settings, an invalid value warns and keeps the widget on, because it only affects display.
