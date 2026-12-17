# pi-timing

Show the model how long each tool ran, how long the user has been waiting, and when the assistant last gave an update.

```text
[tool duration: 12.3s]
[turn elapsed: 3m 42s; since last update: 1m 15s]
```

The `context` hook appends these lines to a copy of each tool result with a recorded duration. The TUI and saved session entries stay unchanged. Subagent, Scout and Oracle sessions use the same annotation function on their own transcripts.

## Reading the clocks

- **Tool duration** uses Pi's recorded `durationMs`. Nested calls are grouped by name. Parallel calls can overlap, so their total can exceed the outer duration.
- **Turn elapsed** runs from the latest user message to the creation of this tool result. It spans model requests, tool execution and waits. A new user message resets both elapsed clocks, including steering input. Without a usable user timestamp, the tool duration stands alone.
- **Since last update** runs from the end of the latest assistant response with nonblank text. Pi records the request start and response duration, so the end is an approximation of when the user saw streamed text. Thinking and tool calls alone do not count. `none` means no visible reply since that input. `unknown` means the reply lacks usable timing data.

Each result is a snapshot based on the preceding messages in the available context. Appending messages preserves earlier annotations. Compaction can remove the timing anchors. No timer runs during generation or a blocked tool call, and the extension does not schedule progress messages.
