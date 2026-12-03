# Subagent

`subagent({ description, task, model?, thinking?, readOnly?, cwd? })` delegates a bounded task to a fresh Pi session and returns a single handoff. Only the parent model can call it (`exposure: "model-only"`).

## Parameters

| Parameter | Required | Rules & defaults |
| --- | :---: | --- |
| `description` | Yes | Short task title shown in the UI (1–160 chars, non-empty). |
| `task` | Yes | Self-contained brief (non-empty). The child cannot see the parent conversation or prior calls. |
| `model` | No | Defaults to the parent's model. Override with an exact `provider/model-id` from the agent directory's static provider/auth config (the model ID may contain slashes). Unknown, malformed, or unresolved models fail without fallback. |
| `thinking` | No | Defaults to the parent's level. Accepts `off`, `minimal`, `low`, `medium`, `high`, `xhigh`, or `max`. User instructions take precedence; lower levels suit bounded, low-risk, easily verified work (not exploration categorically). The SDK clamps unsupported levels; missing both parent and requested levels fails explicitly. |
| `readOnly` | No | Defaults to `false`. When `true`, restricts the child to `read`, `grep`, `find`, `ls`, and `codemode` (no `write`, `edit`, or `bash`). |
| `cwd` | No | Defaults to the parent's working directory. Accepts an absolute path or a path relative to the parent `cwd` (e.g., a git worktree). Must exist and be a directory. |

## When to delegate

- **Delegate** when investigation, planning, diagnosis, scoped implementation, multi-file mechanical edits, or verification will produce large intermediate context (or benefit from parallel worktrees / a different model) with a concise, reviewable handoff. The solution need not be known up front.
- **Keep in parent** for simple lookups, small incidental edits, frequent back-and-forth, or work requiring the parent's raw reasoning context or exclusive tools (MCP, parent extensions, dynamic providers).
- **Do not duplicate** a delegated investigation in the parent.

## Writing the `task` brief

Supply everything the child needs in one prompt, and let the child choose its method unless a specific approach is required:

- **Goal & context**: relevant facts, exact file paths, line numbers/sections, and symbols—reference paths rather than pasting large source or document blocks into `task`.
- **Scope & non-goals**: what is in bounds and what to leave untouched.
- **Write boundaries**: use `readOnly: true` for hard read-only inspection/planning; when writable, explicitly state allowed write paths, require preserving unrelated changes, and isolate parallel writers with separate `cwd` worktrees when possible.
- **User constraints & approvals**: carry required constraints and approvals into `task`.
- **Verification & deliverable**: acceptance checks, required evidence, and desired output format (direct answer, findings list, comparison table, change report, strict JSON, or Pi compact-style summary when useful).

## Child environment and limits

- **Execution model**: Synchronous and one-shot. Multiple `subagent` calls in the same assistant turn run in parallel; each gets its own tool block, activity stream, and child session file. There is no follow-up/resume API, cross-turn background work, nested delegation, or total runtime/token/cost cap.
- **Available tools**:
  - Default (`readOnly: false`): `read`, `write`, `edit`, `bash`, and `codemode` (search and directory listing use `bash` rather than separate `grep`/`find`/`ls` tools).
  - Read-only (`readOnly: true`): `read`, `grep`, `find`, `ls`, and `codemode` (`write`, `edit`, and `bash` are removed). Each child initializes its own SDK `codemode` over only its enabled tools.
- **Inherited & `cwd` trust**: Working directory (defaulting to the parent `cwd`, or overridden via `cwd`), filesystem, and shell environment (writable children can still access the network through `bash`). The child loads project guidance, `SYSTEM`/`APPEND_SYSTEM.md`, and skills independently from its effective `cwd`. When `cwd` matches the parent, project trust is inherited from the parent; when `cwd` differs, trust is resolved from `<agentDir>/trust.json` (matching ancestor entries such as a trusted workspace parent), falling back to parent trust only for subdirectories of the parent `cwd` and otherwise defaulting to untrusted. Background cache warming is disabled via scoped in-memory settings without modifying user configuration.
- **Not inherited**: Parent conversation, parent extensions, MCP tools, permission hooks, runtime-only credentials, and dynamic providers or routers (including extension-registered classifier or image models not in static config). Independently loaded guidance or skills may mention unavailable tools or hooks; the child's handoff prompt warns about this explicitly.
- **Safety**: Context isolation is not a filesystem or network sandbox for writable children—file modifications persist after cancellation, and delegation must never bypass required approvals. Use `readOnly: true` when no file writes or shell commands are needed.

## Handoff and failures

- **What returns**: Only the final handoff enters the parent's context. A format requested in `task` takes precedence, with no runtime annotations appended on success. Without a format request, the child returns a concise, outcome-first handoff with evidence, validation results, uncertainties, and genuine remaining work (omitting empty sections).
- **No hidden post-processing**: The child writes the handoff directly—there is no extra summary model call or output-schema validator. Validate structured output before consuming it.
- **Size and failure semantics**: Handoffs over `24,000` UTF-8 bytes and incomplete model responses fail with a child-session reference rather than silently truncating into apparent success. Error diagnostics are bounded and return diagnostic text, not necessarily the requested output format.
- **Verification**: A successful return means a complete handoff was produced, not that its claims are verified; the parent must check evidence and changes before relying on them.

## UI, persistence, and cancellation

- **Display (`Ctrl+O`)**: Uses Pi's codemode-style tool block with request, live activity, result, and `Elapsed`/`Took` (including failures, cancellation, and restored sessions), separated by blank lines. Collapsed view shows 10 visual request lines, up to 8 calls (running first, then recent completed), and 5 visual result lines; expanded view shows full request, retained parameters, live-updating thinking text, and full handoff. `Read-only` (when `readOnly: true`), the child model (when it differs from the parent), and `Cwd:` (when `cwd` differs from the parent) stay in UI metadata and are not appended to the handoff. Child tool calls can run in parallel; activity reports total running calls, including any hidden by display/history limits.
- **Metadata retention**: UI metadata keeps up to `64` calls (`2,048` argument characters per call) and `4 KiB` of UTF-8 thinking text per segment without splitting characters (`256 KiB` ceiling across 64 activities, vs. Pi's `50 KiB` / `2,000`-line general output limit), marking eviction and truncation explicitly. Raw tool results are not copied into parent metadata; thinking is UI metadata rather than part of the handoff, and older status-only records cannot recover unretained text.
- **Session files**: Full child sessions persist under `<agentDir>/sessions/subagents/` (path shown on errors or when activities are evicted). They can contain sensitive tool data and thinking, and are not automatically deleted.
- **Cancellation & usage**: Cancellation cooperatively aborts the child, waits for shutdown, and disposes it; a tool ignoring cancellation can delay shutdown. The final tool result rolls up child usage from all persisted session entries (including failed attempts, retries, tool usage, and compaction summaries, counted once each) into parent session totals, subject to what the SDK/provider reports.

## Oracle (`oracle({ task })`)

This extension also registers `oracle` (`exposure: "model-only"`, `executionMode: "parallel"`), a read-only expert advisor modeled after Amp's `@amp/oracle` for user-requested reviews and unresolved, high-impact architectural or debugging decisions.

### When to consult & writing `task`

- **User-requested**: Use directly for the requested task (including general or final code review), preserving the requested scope without substituting another reviewer or requiring an unresolved question first.
- **Unsolicited**: Do your own review, planning, or debugging first. Consult only when a specific question remains whose answer would materially change a high-impact decision (unresolved tradeoff between plausible alternatives, concrete suspected invariant violation or failure sequence, or a stubborn cross-file failure). Do not call for routine reassurance, broad "find anything I missed" checks, routine searches (`grep`/`find`/`codemode`), or code edits.
- **Writing `task`**:
  - State the requested diff/scope and intended behavior (for reviews) or the unresolved question, what you already checked, and why the answer changes the decision (for unsolicited consultations).
  - Include settled constraints, product choices, and what to ignore; name relevant files by workspace-relative path (and state explicitly if asking about current uncommitted changes so oracle inspects `git diff`). For follow-up reviews, name the prior finding and the exact change meant to resolve it.
  - Include necessary context directly—the oracle has not seen this conversation (though it can inspect the appended parent session JSONL file with `read`).
- **Examples**:
  - *High-impact invariant*: `{"task":"I reviewed the current diff and verified normal launch and restart tests, but one high-impact ambiguity remains: can a drain between persisting pendingLaunch and receiving the provider ID cause two sandboxes after recovery? Relevant files: src/sandbox/manager.ts, src/db/sandboxes.ts, src/db/sandboxes.test.ts. Trace that exact interleaving and decide whether the durable state machine prevents duplication. Output the invariant, the failing sequence if one exists, and the smallest fix. Ignore unrelated review findings."}`
  - *Type-boundary tradeoff*: `{"task":"I narrowed the executor-state API to two viable designs: a public discriminated union that changes the wire schema, or a compatible wire type converted to a strict internal union at ingress. Relevant files: src/sandbox/manager.ts, src/db/environment.ts, src/protocol.ts. Compare only these alternatives for illegal-state prevention, protocol compatibility, and migration risk. Recommend one and name the evidence that would reverse the decision."}`

### Configuration (`settings.json`)

Configure `oracle` in global `<agentDir>/settings.json` or a trusted project's `.pi/settings.json`:

```json
{
  "oracle": {
    "model": "provider/model-id",
    "thinkingLevel": "xhigh"
  }
}
```

- **Allowed keys**:
  - `model`: Exact `provider/model-id` resolvable from the agent directory's static provider/auth config (the model ID may contain slashes, e.g., `magpie/agy-cli/gemini-4-neon`).
  - `thinkingLevel`: One of `off`, `minimal`, `low`, `medium`, `high`, `xhigh`, or `max`.
- **Inheritance & trust**: Unset fields inherit from the parent session. Project `.pi/settings.json` is loaded only when the project is trusted and merges field-by-field over global `settings.json`.
- **Strict validation**: Unknown keys, invalid formats, unresolvable models, or broken/unreadable `settings.json` files (global, or project when trusted) fail explicitly without falling back.

### Tools & read-only constraints

- **Enabled tools**: `read`, `grep`, `find`, `ls`, `bash`, and `codemode` with configured MCP servers loaded via `createMcpExtension({ startupWaitMs: 0 })` (avoids blocking startup on direct MCP servers; `codemode` connects on demand). `write`, `edit`, `subagent`, and `oracle` are excluded.
- **Read-only boundary**: `write` and `edit` are removed at the tool level. `bash` and `codemode` MCP calls remain available for inspection and are constrained by the oracle prompt contract:
  - Allowed: read-only inspection commands (`git status`, `git diff`, `git log`, `rg`, `find`, `ls`, `wc`, etc.) and read-only MCP tools (search, query, fetch).
  - Forbidden: mutating commands (`rm`, `mv`, `mkdir`, `touch`, `sed -i`, `tee`, output redirection `>`/`>>`, mutating `git` subcommands, package installs, builds, or artifact-writing tests) and any MCP tool that writes, publishes artifacts, or causes external side effects.
  - Because `bash` is not OS-sandboxed, this read-only boundary for shell/MCP is a prompt contract rather than a hard sandbox.

### Parent context, UI & persistence

- **Parent session access**: When available, the parent session JSONL file path is appended to `task` so the oracle can inspect prior context via `read` (using `offset`/`limit`).
- **UI & sessions**: Oracle does not display the `Read-only` badge: that badge identifies the ordinary subagent's restricted tool set. Full child sessions persist under `<agentDir>/sessions/oracle/`.

## Tests

Run `npm test` from this directory after `npm ci`. Tests run real SDK parent and child sessions against a local HTTP fixture provider, covering context isolation, untrusted resources, cancellation, failure, and output limits without live credentials.
