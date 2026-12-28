# extract

Call `tools.extract(...)` from `codemode` to extract validated JSON (with `schema`) or plain text (without `schema`) from text you already have.

## Usage

```js
const results = await Promise.allSettled(
  chunks.map((chunk) =>
    tools.extract({
      prompt: "Extract explicit constraints with source line references.",
      input: chunk,
      schema: {
        type: "object",
        properties: { items: { type: "array", items: { type: "string" } } },
        required: ["items"],
        additionalProperties: false,
      },
    }),
  ),
);
```

- **Return value**: resolves directly to the parsed JSON value when `schema` is set, or a string when omitted.
- **Batch errors**: failures (timeout, truncation, invalid JSON, schema mismatch) reject the call; use `Promise.allSettled` for batches and never treat a rejection as an empty result.

## Runtime limits

- **Concurrency & timeout**: max 4 concurrent calls per Pi process (FIFO queue). `timeoutMs` includes queue wait, so keep batches sized to the cap or raise `timeoutMs`.
- **Size limits**: `prompt` <= 256 KiB, `input` <= 4 MiB, `schema` <= 256 KiB.
- **Validation & truncation**: `schema` is enforced post-hoc via `JSON.parse` + TypeBox (no grammar constraint or retry). Reasoning models may share `maxOutputTokens` with thinking tokens; raise `maxOutputTokens` if truncated.
- **Untrusted input**: `<INPUT>` delimiters isolate tool execution, not output poisoning—verify critical extracted claims against source text.
