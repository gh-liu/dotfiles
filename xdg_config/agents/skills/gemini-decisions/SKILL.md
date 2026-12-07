---
name: gemini-decisions
description: Design questions for Gemini Decision 1, Google's multimodal decision model, and interpret its probabilities. Use when testing the model or building, reviewing, or debugging a Decisions API integration, rather than for classification tasks that leave the provider open.
compatibility: Network access to the Google Gemini Decisions API and a GEMINI_API_KEY.
metadata:
  kind: tactic
---

# Gemini Decisions

[Gemini Decision 1](https://aistudio.google.com/docs/models/gemini-decision-1) is a multimodal decision model returning calibrated probabilities for predefined outcomes without generating text. Ask only for judgments the input supports (e.g., whether a customer requested a replacement); keep approval policy in application code.

## Build the request

| Type | Criteria shape | Returned value & pitfall |
| --- | --- | --- |
| `noul` | Optional `criteria.true_description` / `false_description` | Returns `P(yes)` in `0.01–0.99`, not a boolean; confidence can be high when `P(yes)` is low because it measures the more likely outcome. |
| `choice` | Object mapping 2–255 option IDs to descriptions | Returns top `choice` plus `probabilities`; add an explicit fallback option when none may fit. |
| `score` | Array of 2–255 ordered descriptions, lowest first | Returns probability-weighted mean of zero-based levels; for a discrete level, pick the highest-probability index in `legend` rather than rounding the mean. |

- Call model `gemini-decision-1` with a non-empty shared `input` and 1–1,000 `questions` (shared 262,144-token limit). Batch independent questions about the same input in one request.
- Give each question a stable ID matching `[A-Za-z0-9_-]{1,64}`, a `type`, and self-contained `instructions`—questions cannot see each other or their IDs.
- Pass plain text as a string, or combine `{"type":"text","text":"…"}` with `image`, `audio`, `video`, or `document` (PDF) blocks using `mime_type` and base64 `data` or a supported `uri` (check official docs for per-format size limits).

## Call and verify the endpoint

- Use the Python/JS SDK ([Decisions API guide](https://aistudio.google.com/docs/decisions-api)) or POST JSON to `https://generativelanguage.googleapis.com/v1beta/decisions` with `x-goog-api-key` from `GEMINI_API_KEY`.
- Use `GEMINI_API_HTTP_PROXY` when set; otherwise keep the client's normal proxy settings.
- Verify the endpoint and key with a synthetic input with a known answer (e.g., whether "The mug arrived cracked" reports damage) and read the typed answer from Google's response—a gateway response does not verify the endpoint or key.
- Keep credentials out of command arguments, URLs, and logs, and send real input only when the user has authorized Google to process it.

## Interpret the result

- Check HTTP status before reading the body; on HTTP or transport failure, report it without exposing credentials or payloads. If Google returns `User location is not supported for the API use`, check [available regions](https://ai.google.dev/gemini-api/docs/available-regions) instead of rewriting the question.
- Treat `prompt_feedback.block_reason` and missing or mismatched answers as no decision, not a negative answer.
- Read `answers[question_id]`, verify its returned type, and report value and confidence separately.
- Calibrate automation thresholds on representative labeled inputs using error costs; escalate ambiguous or high-stakes outcomes instead of inventing a default threshold or acting solely on the top answer.
