# pi-timing

Expose each tool call's recorded `durationMs` (and nested call breakdowns for tools like `codemode`) to the model in LLM context.

## How it works

Pi already measures tool execution with a monotonic clock, stores `durationMs` on every `ToolResultMessage` (and on `details.calls` / `nestedCalls`), and renders it in the TUI—but provider adapters only serialize `message.content`, leaving the model blind to tool latency.

This extension hooks the `context` event (which runs on a cloned transcript right before provider serialization) and appends a compact text block to every `toolResult` message that carries a valid `durationMs`:

- Simple tool call: `[tool duration: 12.3s]`
- Tool with nested calls (such as `codemode`): `[tool duration: 45.2s; calls: bash x2 42.3s (max 42.1s), models.classify 2.8s, read x12 35ms]`

Properties:

- **No UI or session noise**: TUI rendering and persisted JSONL entries stay unchanged.
- **Prompt-cache safe**: Annotation is a pure function of each message's own immutable fields, so historical message prefixes remain identical across turns.
- **Zero timer state**: Works across parallel tool calls, resumed sessions, `/fork`, `/clone`, and `/tree`.
- **Child sessions**: Explicitly wired into `subagent` / `worker` / `scout` / `oracle` child sessions without lifting their `noExtensions: true` isolation boundary.
