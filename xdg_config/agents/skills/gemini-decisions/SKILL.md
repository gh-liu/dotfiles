---
name: gemini-decisions
description: Design questions for Gemini Decision 1, Google's multimodal decision model, and interpret its probabilities. Use when testing the model or building, reviewing, or debugging a Decisions API integration, rather than for classification tasks that leave the provider open.
compatibility: Network access to the Google Gemini Decisions API and a GEMINI_API_KEY.
metadata:
  kind: tactic
---

# Gemini Decisions

[Gemini Decision 1](https://aistudio.google.com/docs/models/gemini-decision-1) is a multimodal decision model. It returns calibrated probabilities for predefined outcomes without generating text. Ask for a judgment the input supports, such as whether a customer requested a replacement. Keep the policy for approving that replacement in application code.

## Build the request

- Call the Gemini Developer API beta endpoint with model `gemini-decision-1`, a non-empty shared `input`, and a `questions` object. Put independent questions about the same input in one request. Questions cannot see each other or their IDs, so put all context needed for each decision in its `instructions`.
- Give each question a stable ID matching `[A-Za-z0-9_-]{1,64}`, a `type`, and explicit text `instructions`. A request accepts 1–1,000 questions, subject to the shared 262,144-token context limit.
- Use `noul` for a yes/no check. Optionally specify `criteria.true_description` and `criteria.false_description` to clarify the boundary. The returned `noul` is P(yes), from 0.01 to 0.99, not a boolean.
- Use `choice` for one of 2–255 options. Set `criteria` to an object mapping option IDs to descriptions. Read `choice` for the top option and `probabilities` for the distribution. Include an explicit fallback option if none of the categories may fit.
- Use `score` for 2–255 ordered rubric levels. Set `criteria` to an array of non-empty descriptions, lowest first. Read `score` as the probability-weighted mean of zero-based levels, not a discrete label. If code needs a discrete level, select the most probable index and look it up in `legend`; rounding the mean can select an unlikely level.
- For plain text, pass a string. Serialize structured data as text or combine `{"type":"text","text":"…"}` blocks with media blocks. Use `image`, `audio`, `video`, or `document` (PDF), with `mime_type` and either base64 `data` or a supported `uri`. Check the official documentation for per-format and size limits before sending media.

## Call the API

Use the Python or JavaScript SDK (see the [Decisions API guide](https://aistudio.google.com/docs/decisions-api)), or any HTTP client. For REST, POST JSON to `https://generativelanguage.googleapis.com/v1beta/decisions` with `Content-Type: application/json` and the `x-goog-api-key` header set from `GEMINI_API_KEY`. If `GEMINI_API_HTTP_PROXY` is set, use it for this request; otherwise keep the client's normal proxy settings.

To verify Google's endpoint and API key, send a synthetic input with a known answer (for example, ask whether “The mug arrived cracked” reports damage). Read the typed answer from Google's response; a gateway response does not verify this endpoint or key. Keep credentials out of command arguments, URLs, and logs. Send real input only if the user has authorized Google to process it.

## Interpret the result

- Check the HTTP status before consuming the response. On HTTP or transport failure, report the failure without exposing credentials or payloads. If Google says `User location is not supported for the API use`, check [Gemini API available regions](https://ai.google.dev/gemini-api/docs/available-regions); changing the question will not fix it.
- Treat `prompt_feedback.block_reason` and missing or mismatched answers as no decision, not a negative answer.
- Read `answers[question_id]` and check the returned type. Report the value and confidence separately. For `noul`, confidence can be high when P(yes) is low because confidence refers to the more likely outcome.
- Choose automation thresholds using representative labeled inputs and the cost of errors. Escalate ambiguous or high-stakes outcomes instead of inventing a default threshold or acting solely on the top answer.
