# Refactoring and interface examples

Extended contrasts for [code implementation](../SKILL.md).

## Deep module over pass-through wrappers

Instead of splitting one flow into `OrderValidator`, `OrderNormalizer`, and `OrderPersister` classes that forward payloads step by step, hide those details behind one `OrderStore.save(rawOrder)` boundary with a narrow interface.

## One abstraction level in the main flow

Instead of writing `validate(order); normalize(order); persist(order)` in the checkout flow, call `save(order)` and keep those steps inside that action. List the steps in the caller only when checkout itself must stop, retry, or branch on each step.

## Explicit states over boolean flags

Instead of tracking `{ isLoading, isError, data, error }` where `isLoading` and `isError` can both be true, model a tagged state—`idle`, `loading`, `ready(data)`, or `failed(error)`—so every state carries only its valid payload.

## Define errors out of existence

Instead of making `unset(key)` throw `KeyNotFoundError` and forcing every cleanup caller to catch it, define `unset(key)` as ensuring `key` is absent so missing keys succeed as a no-op.

## Separate tidying from feature work

When adding retry budgets requires extracting a transport helper from a long client method, extract the helper without altering behavior first, verify existing checks pass, then add the retry policy in the next step.
