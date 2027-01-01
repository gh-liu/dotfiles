---
name: gemini-decisions-api
description: Build and debug integrations with Google's Gemini Decisions API (gemini-decision-2) for typed probabilistic judgments over text, images, audio, video, and PDFs. Use when calling client.decisions.create via google-genai or @google/genai or designing noul/choice/score questions. Skip TypeSafe Jev integrations and Pi codemode models.classify calls.
metadata:
  kind: tactic
---

# Gemini Decisions API

Google's Gemini Decisions API returns typed, calibrated probabilistic answers with zero output tokens (`total_output_tokens: 0`) over shared multimodal input. Use it directly via the Gemini Developer API `v1beta` SDKs (`google-genai` or `@google/genai` >= 3.2), not through general-purpose text generation models or Pi's `codemode` `models.classify`.

For live syntax, REST endpoint details, pricing, and rate limits, consult https://aistudio.google.com/docs/decisions-api before finalizing version-sensitive code. Do not invent REST paths, pricing numbers, or SDK signatures not verified in the live docs or installed package.

## Use the right model and SDK

- Target `gemini-decision-2` on API version `v1beta`; general-purpose Gemini generation models are not supported on this endpoint.
- Use Python `google-genai` >= 3.2 (`pip install -U google-genai`) or JS/TS `@google/genai` >= 3.2 (`npm install @google/genai@latest`) with `GEMINI_API_KEY`.
- Share one `input` payload across related questions so input tokens are counted once per request.

```python
from google import genai

client = genai.Client(http_options={"api_version": "v1beta"})

result = client.decisions.create(
    model="gemini-decision-2",
    input="The blue mug I ordered on Monday arrived cracked on Wednesday.",
    questions={
        "is_damaged": {
            "type": "noul",
            "instructions": "Did the item arrive damaged?",
        },
    },
)

answer = result.answers["is_damaged"]
print(f"P(yes)={answer.noul:.2f} confidence={answer.confidence:.2f}")
```

## Design input blocks

- Pass `input` as a non-empty `string`, a single content block, or a list of content blocks (`text`, `image`, `audio`, `video`, `document`); `tool-call`, `tool-result`, and `thought` blocks are not supported.
- Insert explicit spaces or `\n` between adjacent `text` blocks because they are concatenated with no separator.
- Serialize structured JSON objects or arrays with `json.dumps(...)` into a `text` block and reference fields by key path in `instructions`.
- Keep media out of `instructions`; `instructions` is text-only (`string`, `TextContent`, or `TextContent[]`).
- Supply media inline (base64 up to 100 MB per request, 50 MB for PDFs) or via Files API URIs, public YouTube URLs (video), or public/signed HTTPS URLs (up to 15 MB per external URL); `gs://` URIs are not supported.
- Set `resolution` to `low`, `medium`, `high`, or `ultra_high` on images, and `low`, `medium`, or `high` on video and PDFs; passing `ultra_high` on video or PDF returns HTTP `400`.
- Leave `audio` without a `resolution` field.
- Use `processing.page_options` on PDFs to choose `content_layers` (`["page_image"]` or `["page_text"]`) and page ranges when you do not need both default rendered images and extracted text.

## Write questions and read outputs

- Remember that question keys and variable names are never shown to the model; put every cue the model needs in `instructions` and `criteria`.
- Use `noul` for yes/no probability (`criteria` optional: `{ true_description, false_description }`); read `answer.noul` for `P(yes)` (`[0, 1]`), `1 - answer.noul` for `P(no)`, and `answer.confidence` as `max(noul, 1 - noul)`.
- Use `choice` for mutually exclusive options (`criteria` required map `{ option_id: description }`, `""` allowed for self-explanatory keys); expect option keys to be sorted alphabetically in UTF-8 byte order with ties breaking to the first key.
- Avoid positional option keys (for example `option_1`) and prefer a companion `noul` over a `none_of_the_above` bucket when nothing may match.
- Use `score` for ordered levels (`criteria` required list of non-empty descriptions ordered lowest to highest from index `0`, 2–10 levels recommended); read `answer.score` (probability-weighted expected index), `answer.legend`, `answer.probabilities`, and normalize with `score / (len(criteria) - 1)`.
- Read `answer.probabilities` before acting on `answer.score` alone because an expected index can hide a bimodal distribution.

## Respect limits and unsupported features

- Keep requests within 1 to 1,000 questions and a 262,144-token combined context window (shared `input` plus all questions).
- Keep `choice` options and `score` levels within 2 to 255 entries, question keys within 1 to 64 chars matching `[A-Za-z0-9_-]+`, option keys within 1 to 128 chars (up to 512 UTF-8 bytes, no leading/trailing/non-ASCII spaces or control chars), and JSON nesting within 100 levels.
- Handle HTTP `400` safety blocks (`error.code` in `safety`, `prohibited_content`, `blocklist`, `image_safety`, `content_blocked`) explicitly instead of treating failures as negative answers.
- Do not rely on context caching, Batch API, Flex/Priority inference, conversation history blocks, or `gs://` URIs, which are unsupported on this API.

## Test safely

- Evaluate calibration with the same production question batch shape, since unaligned batch packing can cause small numeric shifts across sibling questions.
- Obtain user authorization before calling the live API with `GEMINI_API_KEY`, stating what data will be sent (highlighting any sensitive or private content).
- Log the exact request payload and inspect `usage.total_input_tokens` and `usage.input_tokens_by_modality` (video frames and PDF page images count as `image` tokens; extracted PDF text counts as `text` tokens).

References: Google AI Studio, *Gemini Decisions API* (`https://aistudio.google.com/docs/decisions-api`).
