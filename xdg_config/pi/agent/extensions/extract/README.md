# extract

Call `tools.extract(...)` from `codemode` to extract validated JSON (with `schema`) or plain text (without `schema`) from text you already have.

## Usage

```js
// Process chunks in bounded batches (max 4 concurrent, max 32 queued)
const results = [];
for (let i = 0; i < chunks.length; i += 4) {
  const batch = await Promise.allSettled(
    chunks.slice(i, i + 4).map((chunk) =>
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
  results.push(...batch);
}
```

- **Return value**: resolves directly to the parsed JSON value when `schema` is set, or a string when omitted.
- **Batch errors**: failures (timeout, cancellation, queue capacity, invalid schema, truncation, invalid JSON, schema mismatch) reject the call; use `Promise.allSettled` for batches and never treat a rejection as an empty result.

The source `input` is sent to the selected provider. Send only data authorized for that provider, which may differ from the current session provider. The prompt and input remain in the parent session's tool-call logs, so avoid sensitive data unless both provider and local logging are authorized.

## Runtime limits
- **Concurrency & queue**: max 4 concurrent calls per loaded extension instance (FIFO queue, max 32 queued calls / 16 MiB cumulative queued payload). `timeoutMs` enforces an end-to-end caller deadline (including queue wait) and releases the extension slot on expiry; aborting the underlying provider HTTP request still depends on provider `AbortSignal` support.
- **Size limits**: `prompt` <= 256 KiB, `input` <= 4 MiB, `schema` <= 256 KiB. These are extension intake limits—actual usable input size is bounded by the target model's context window, so chunk large inputs accordingly.
- **Schema subset & validation**: `schema` is pre-validated before calling the model (max depth 16, max 256 nodes; supports `type`, `enum`, `const`, `properties`, `required`, `additionalProperties`, `minProperties`/`maxProperties`, `items`, `minItems`/`maxItems`, `uniqueItems`, `minLength`/`maxLength`, `minimum`/`maximum`, `exclusiveMinimum`/`exclusiveMaximum`, `multipleOf`, `anyOf`/`oneOf`/`allOf`, and metadata `title`/`description`/`default`/`examples`). Regex keywords (`pattern`/`patternProperties`), `$ref`/`$defs`, and unknown keywords are rejected to prevent silent ignores and main-thread ReDoS. Output is parsed via `JSON.parse` (stripping a single paired markdown code fence if present, rejecting non-finite numbers) and checked post-hoc with TypeBox + own-property `required` checks (no grammar constraint or retry). Use `type: "string"` for large integers that require exact precision beyond `Number.MAX_SAFE_INTEGER`.
- **Truncation & reasoning**: reasoning models may share `maxOutputTokens` (or total model token budget) with thinking tokens; raise `maxOutputTokens` or lower `extract.thinkingLevel` if truncated.
- **Untrusted input & session logging**: tool execution isolation comes from the stateless no-tools request context (not from prompt delimiters); per-call randomized `<INPUT_*>` delimiters only help separate instructions from data and cannot prevent output poisoning—verify critical extracted claims against source text. While `extract` creates no separate session, Pi's nested tool call logging may still persist short call arguments and previews/error summaries in the parent session.
