# Delegation

## When to delegate

Delegate only if the child can complete the task from a self-contained brief and return one result the parent can verify.

### Delegate when

- **Only the outcome matters, and the intermediate work would consume substantial parent context.** Delegate a long or noisy build/test/debug loop, an approved implementation with iterative verification, or a large investigation. Use `scout` for factual exploration and `subagent` for execution or diagnosis. No parallel task is needed.
- **Tasks can proceed independently.** Plan changes to independent components, investigate separate failure hypotheses in parallel, or split an authorized implementation across separate worktrees.
- **Isolation is part of the check.** Have a fresh agent implement an approved plan without relying on prior discussion, or run verification or an ablation in a separate worktree.

### Keep in the parent when

- The task is a quick lookup, a simple/interactive edit that benefits from shared context, or needs frequent back-and-forth.
- The child would need conversation history that the brief cannot capture, parent extensions, or dynamic providers (use `scout` or `oracle` when only read-only MCP tools are needed).

## Choosing between tools

- **`codemode`**: Batch known operations and filter their outputs when you can script the steps and result selection upfront.
- **`scout`**: Collect facts across local files, read-only shell/git, or configured MCP servers (e.g., web search); multiple `scout` calls can run in parallel. Give a self-contained `task` and short `description`. Expect concise citations, not a diagnosis. Keep routine review in the parent; use `oracle` for high-impact or unresolved review.
- **`oracle`**: Seek an expert judgment or independent review, such as whether a proposed fix preserves an invariant.
- **`subagent`**: Delegate self-contained implementation, verification, runtime diagnosis loops, or experiments that benefit from parallelism, reduced parent context, or fresh-context execution. This is context isolation, not an OS sandbox. Use `readOnly: true` when tool-level restrictions must exclude shell, writes, and MCP.

## Writing the `task` brief

Each child runs once. Provide a self-contained brief. Oracle can consult the parent transcript when `includeParentSession` is enabled.

- Reference exact paths, line ranges, and symbols instead of pasting large blocks.
- State scope, non-goals, allowed write paths (or set `readOnly: true` for inspection/planning), and user approvals/constraints.
- Isolate parallel writable children in separate `cwd` worktrees when edits may overlap. Writable children are not OS-sandboxed; edits persist after cancellation and must never bypass required approvals.
- Specify required verification evidence and output format (validate structured output before consuming; no hidden post-processing runs on handoffs).
- Verify handoff claims and diffs before relying on them.

# Subagent

`subagent` inherits the parent model and thinking level unless overridden by the call.

## Runtime

- **Execution**: Synchronous per turn; multiple `subagent` calls in the same assistant turn run in parallel. Resuming an existing `subagent` session is supported via `resume: "<sessionId>"` (returned in `content[1]` as `[subagent_session: <id>]` and in `details.sessionId` once at least one message has been persisted). Concurrent calls targeting the same `sessionId` fail immediately via an in-process session mutex (even for `readOnly: true`). Resuming preserves the original `readOnly` (`writeBoundary`) and `cwd` (conflicting caller arguments fail explicitly), defaults to the child session's previous `model` and `thinking` (explicit overrides are allowed and persisted), re-evaluates current project trust, and is permitted after `ok`, `error` (including >24KB handoffs), or `cancelled`. No cross-turn background work, nested delegation, or runtime/cost cap.
- **Tools**: Default writable children (`readOnly: false`) have `read`, `write`, `edit`, `bash`, and `codemode` (no separate `grep`/`find`/`ls`). Parent extensions, MCP tools, permission hooks, runtime-only credentials, and dynamic providers (such as extension-registered classifier/image models) are not inherited. Parent permission hooks are not inherited, so delegate only work already authorized by the parent; `cwd` is not an OS sandbox or filesystem access boundary.
- **Configuration**: Subagent settings are resolved under the shared `subagent` section. For writable Subagent use `subagent.model` / `subagent.thinkingLevel`; Scout uses `subagent.scout.model` / `subagent.scout.thinkingLevel`; Oracle uses `subagent.oracle.model` / `subagent.oracle.thinkingLevel`. Trusted project settings override global settings field by field. Call parameters override role settings, and missing Subagent/Oracle fields fall back to the parent session; Scout requires a configured model and defaults thinking to `low`. Role configuration is resolved from the parent `cwd`; a custom child `cwd` controls child project guidance, skills, settings, and trust.
- **Task text**: Delegated tasks are passed as literal text; extension commands, skill commands, and prompt templates are not expanded. If a task needs a skill or command's content, name the relevant file or instructions explicitly in the brief.
- **Model & thinking**: `model` resolves only against static provider/auth config (IDs may contain slashes). Missing both parent and requested `thinking` fails explicitly.
- **`cwd` & trust**: Child loads project guidance, `SYSTEM`/`APPEND_SYSTEM.md`, and skills from its effective `cwd`. Same `cwd` inherits parent trust; different `cwd` resolves trust from `<agentDir>/trust.json` (matching ancestor entries), falling back to parent trust only for subdirectories of the parent `cwd` and otherwise defaulting to untrusted.
- **Handoff limits**: Handoffs over `24,000` UTF-8 bytes or incomplete model responses fail with a child-session reference (under `<agentDir>/sessions/{subagents,scout,oracle}/`) rather than silently truncating; error diagnostics do not necessarily match requested output formats.

# Scout

## Tools & boundaries

Scout runs in the parent working directory with `read`, `grep`, `find`, `ls`, `bash`, and `codemode` (with configured MCP servers) under a prompt-enforced read-only contract (no OS sandbox, nested delegation, or parent history). Multiple `scout` calls in one turn run in parallel. Use `subagent` with `readOnly: true` when you need hard tool-level read-only guarantees without shell or MCP. Sessions persist under `<agentDir>/sessions/scout/`.

## Settings

Configure `"scout": { "model": "provider/model-id", "thinkingLevel": "low" }` under the shared `subagent` section in global or trusted project settings (for example, `"subagent": { "scout": { ... } }`), merged field-by-field like Oracle. Thinking defaults to `low`. Missing or unresolvable models fail without falling back to the parent. Callers cannot override the model, thinking level, or tools.

# Oracle

Read-only expert advisor: `write`, `edit`, `subagent`, `scout`, and `oracle` are removed; `read`, `grep`, `find`, `ls`, `bash`, and `codemode` (with configured MCP servers) remain under a prompt-enforced read-only contract (no OS sandbox). Oracle evaluates proposals neutrally: it should neither defend the current approach nor invent objections, and should distinguish evidence from inference.

## When to consult Oracle

The parent agent decides whether to call Oracle. `/review` alone does not trigger a call.

- **Explicit request**: The user specifically asks for Oracle, even on a routine task.
- **Independent review**: Seek a neutral, evidence-based second opinion on a high-impact design, implementation plan, or major change. You do not need an unresolved question first, especially when reviewing your own work.
- **Unresolved issue**: After investigating, consult Oracle if a key trade-off, risk to an invariant, or cross-file failure remains unresolved.

Otherwise, handle routine reviews, searches, and edits in the parent session.

## How to consult Oracle

- **Two perspectives (`includeParentSession`)**:
  - **Blind reviewer (`includeParentSession: false`, default)**: withholds the parent session path and instructs oracle not to inspect parent transcripts (renders 🙈 in both the transcript and the progress widget). Best for independent review of design docs, implementation plans, or substantial diffs without parent confirmation bias—omit authorial justifications from `task` and ask oracle to paraphrase the artifact's claims, then assess supporting evidence, counterevidence, risks, and unresolved assumptions symmetrically. Note the actual isolation boundary: parent conversation turns are withheld, but project guidance (`AGENTS.md`), skills, and workspace files from `cwd` still load.
  - **Context-aware deep advisor (`includeParentSession: true`)**: appends the parent session JSONL path when available so oracle can `read` prior conversation context on demand. Best for follow-up reviews, deep invariant tracing, complex debugging, or narrowing settled trade-offs where earlier reasoning matters.
- **Writing `task`**: state the diff/scope or unresolved question, settled constraints/non-goals, and workspace-relative paths (mention uncommitted changes and untracked files explicitly so oracle inspects both `git diff` and `git ls-files --others --exclude-standard`). In blind mode, supply only the artifact/paths and evaluation criteria; in context-aware mode, summarize what you already checked.
- **Examples**:
  - *Blind review (default)*: `{"task":"Review docs/design-webhooks.md against src/webhooks/ as a fresh reader. First paraphrase in 3-5 sentences what the doc proposes and how the current system works, then assess supporting evidence, counterevidence, risks, and unresolved assumptions. Recommend a path only if the evidence supports one; otherwise state what remains undecidable and what evidence would resolve it."}`
  - *Invariant (context-aware)*: `{"task":"Reviewed diff and restart tests; one ambiguity remains: can a drain between persisting pendingLaunch and receiving provider ID create two sandboxes after recovery? Files: src/sandbox/manager.ts, src/db/sandboxes.ts. Trace that interleaving and output the invariant, failing sequence if any, and smallest fix. Ignore unrelated findings.","includeParentSession":true}`
  - *Tradeoff (context-aware)*: `{"task":"Narrowed executor-state API to two designs: public discriminated union changing wire schema vs compatible wire type parsed into strict internal union at ingress. Files: src/sandbox/manager.ts, src/protocol.ts. Compare only these on illegal-state prevention, compatibility, and migration risk. Recommend one only if the evidence supports it; otherwise state what remains undecidable and what evidence would flip the conclusion.","includeParentSession":true}`
## Configuration

Optionally set `"oracle": { "model": "provider/model-id", "thinkingLevel": "xhigh" }` in global `<agentDir>/settings.json` or a trusted project's `.pi/settings.json` (merges field-by-field; unset fields inherit from parent). Unknown keys, invalid values, unresolvable models, or broken config files fail explicitly without fallback. Full sessions persist under `<agentDir>/sessions/oracle/`.
