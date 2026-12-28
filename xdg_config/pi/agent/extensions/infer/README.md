# infer

`infer` is a `codemode`-only tool for bounded, stateless chat-model inference. It is intended for map-reduce extraction and off-context distillation, not for launching an agent or performing tool calls.

## Contract

- `prompt`: the extraction instruction.
- `input`: untrusted data, wrapped in `<INPUT>` delimiters.
- `schema`: optional JSON Schema. When present, the result is parsed as JSON and checked with TypeBox `Value.Check` before it is returned.
- `model`: optional `provider/model`; defaults to `infer.model` in `settings.json`, or the current session model when unset.
- `thinkingLevel` (via `infer.thinkingLevel` in `settings.json`): optional thinking level; defaults to the current session's thinking level when unset.
- `maxOutputTokens`: 1–32768, default 2048.
- `timeoutMs`: 100–300000, default 60000.

The tool does not create a Pi session, persist transcript state, invoke tools, or write files. Calls are limited to four concurrent inferences per Pi process. The per-call input, prompt, and schema byte limits are enforced before the model request. Cancellation and timeout are propagated to the model request.

`infer` returns an error result for model failures, invalid JSON, or schema mismatch. Callers must not treat an error as an answer.

## Example

```js
const result = await tools.infer({
  prompt: "Extract standing rules as JSON.",
  input: JSON.stringify(rows),
  schema: {
    type: "object",
    properties: { rules: { type: "array", items: { type: "string" } } },
    required: ["rules"],
    additionalProperties: false,
  },
});
return result;
```

Use `Promise.all` for independent batches; the extension applies a process-wide concurrency cap. Do not send private data to a model/provider unless that provider is authorized for it.
