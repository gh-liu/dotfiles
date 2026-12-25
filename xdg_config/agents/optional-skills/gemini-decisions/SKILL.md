---
name: gemini-decisions
description: Integrate the Gemini Decisions API for closed-ended judgments. Use when building Gemini Decision 2 requests, choosing question types, interpreting probabilities, calibrating thresholds or diagnosing API errors and safety blocks. Skip engineering option selection, and skip Jev, TypeSafe, or generic harness classifier calls unless targeting the Google Gemini Decisions API.
compatibility: Live requests require network access to the Gemini Decisions API and a GEMINI_API_KEY.
metadata:
  kind: tactic
---

# Gemini Decisions

[Gemini Decision 2](https://aistudio.google.com/docs/models/gemini-decision-2) returns probabilities over predefined outcomes, not generated text. Use it for closed-ended judgments, not explanations, arbitrary field extraction, or multi-step reasoning. Ask whether a customer requested a replacement; keep eligibility checks and approval policy in code.

## Choose the question type

| Decision | Request `criteria` | [Decisions API response](https://aistudio.google.com/api-reference/decisions) |
| --- | --- | --- |
| `noul`: Does a statement hold? | Optional object with `true_description` and `false_description` | `noul` is P(true) in [0, 1], not a boolean. `confidence = max(noul, 1 - noul)`, so `0.03` means a confident **no** (`0.97`). |
| `choice`: Which one applies? | Map 2–255 mutually exclusive option IDs to descriptions | `choice` is the most probable ID; `confidence = probabilities[choice]`. Exact ties go to the first ID in UTF-8 byte order, not request order. |
| `score`: Where on a scale? | Array of 2–255 non-empty level descriptions, lowest first | `score` is the expected zero-based index, not a label. `probabilities` maps indices to probabilities; `legend` maps them to descriptions. |

- For overlapping labels, ask one positive `noul` per label. Compute P(false) in code as `1 - noul`.
- A `choice` distributes all probability among the options even when none fits. Include `other` or ask a separate scope question.
- Use evenly spaced score levels with distinct anchors. For the most likely level, find the maximum in `probabilities` and look up its key in `legend`. With probabilities `{"0":0.55,"1":0,"2":0.45}`, rounding the mean (`0.9`) selects a level with zero probability.
- For `score` answers, `confidence` measures how tightly probability clusters around the mean. For the highest level probability, use `max(probabilities.values())`.

## Build the request

- Send `model: "gemini-decision-2"`, a non-empty shared `input`, and a `questions` map with 1–1,000 entries. The 262,144-token limit covers the input and all questions. Mix independent question types in one request to count shared input once.
- Use unique question IDs matching `[A-Za-z0-9_-]{1,64}`. [Choice option IDs](https://aistudio.google.com/docs/decisions-api#limits) have different limits: 1–128 characters (up to 512 UTF-8 bytes), no control characters, and only internal ASCII spaces for whitespace.
- Give each question a `type` and self-contained, text-only `instructions`. The model sees neither the question ID nor other questions. Combine answers in code, or issue a follow-up request if one answer determines the next question.
- Pass `input` as a string, a content block, or an array of blocks. Serialize application JSON and conversation history as text. Adjacent text blocks concatenate without a separator, so include spaces or newlines explicitly.
- Put media in `input`, not `instructions`. For `image`, `audio`, `video`, or `document` (PDF), supply the actual `mime_type` and either base64 `data` or a supported `uri`. Use a Files API URI instead of a direct `gs://` URI. Check the [input limits](https://aistudio.google.com/docs/decisions-api#input) before sending large files.

## Call and verify the endpoint

- Use the [SDK guide](https://aistudio.google.com/docs/decisions-api) or [POST JSON](https://aistudio.google.com/api-reference/decisions/create-decision) to `https://generativelanguage.googleapis.com/v1beta/decisions` with `x-goog-api-key` from `GEMINI_API_KEY`.
- If `GEMINI_API_HTTP_PROXY` is set, configure the client to use it explicitly. Otherwise keep the client’s normal proxy settings.
- Keep credentials out of command arguments, URLs, and logs. Send real input only when the user has authorized Google to process it.
- For a live smoke test, check the typed answers, not just HTTP status. Below, expect `damaged.noul > 0.5`, `replacement.noul < 0.5`, and `remedy.choice == "refund"` under `answers`. Verify `damage.score` against the probability-weighted level indices, allowing for floating-point error.

```json
{
  "model": "gemini-decision-2",
  "input": "The mug arrived cracked. Please refund me instead of sending a replacement.",
  "questions": {
    "damaged": {"type": "noul", "instructions": "Does the customer report damage?"},
    "replacement": {"type": "noul", "instructions": "Does the customer request a replacement?"},
    "remedy": {
      "type": "choice",
      "instructions": "Which remedy does the customer request?",
      "criteria": {"refund": "Money back", "replacement": "Another mug", "other": "Neither"}
    },
    "damage": {
      "type": "score",
      "instructions": "How severe is the reported damage?",
      "criteria": ["No damage", "Cosmetic blemish", "Cracked but in one piece", "Shattered"]
    }
  }
}
```

## Distinguish failure from a negative answer

- Check HTTP status first. The [guide](https://aistudio.google.com/docs/decisions-api#request) documents safety blocks as HTTP 400 with an `error.code`; invalid requests also return 400. Inspect the error before classifying it. Report HTTP or transport failures without exposing credentials or payloads.
- If Google returns `User location is not supported for the API use`, check [available regions](https://ai.google.dev/gemini-api/docs/available-regions) instead of rewriting the question.
- Check [`prompt_feedback.block_reason`](https://aistudio.google.com/api-reference/decisions#Resource:CreateDecisionResponse) before reading `answers`. If set, the entire request was blocked and no decisions were evaluated.
- Match each `answers[id].type` to `questions[id].type` and read the field named by that type. Report missing or mismatched answers as errors, never as false or zero.

## Set action thresholds

- Choose thresholds for the specific question and cost of false positives and false negatives. Tune on representative labeled examples and evaluate on separate cases. Escalate ambiguous or high-stakes outcomes.
- If decisions depend on probability calibration, compare predicted event probabilities with observed frequencies on labeled data. Repeat after a material model or input shift. A `score` confidence value measures concentration, so it cannot stand in for the probability of a correct action.

References: Google, *Decisions API*; Chuan Guo et al., *On Calibration of Modern Neural Networks*; Yaniv Ovadia et al., *Can You Trust Your Model’s Uncertainty? Evaluating Predictive Uncertainty Under Dataset Shift*.
