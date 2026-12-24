---
name: code-reading
description: Explain the current state of existing code. Use when walking through concrete inputs and outputs, following direct or indirect calls, or comparing effects on callers before and after a diff. Skip requests for a file location or line number alone, and skip judging whether a change is acceptable.
metadata:
  kind: practice
---

# Code reading

Read code to explain how a specific input produces an observable result. For a walkthrough, trace the execution path. For a diff, explain the observable change for callers. A request for a symbol's location alone needs neither.

## Follow the execution path

- Pick a concrete call site or test. Map the entry point, the component boundaries it crosses, and the final output or side effect. For a small change, inspect only the relevant path.
- Reconstruct the module's underlying theory—its core abstraction, governing invariants, ownership boundary, and where it breaks—rather than listing files in the order you opened them.
- Verify each significant step against the implementation. Check helper preconditions, return values, side effects, and error branches rather than guessing from names.
- Follow indirect calls through interface implementations, callbacks, event handlers, and configuration. If static evidence leaves dispatch ambiguous, use an available call stack or correlated trace to identify the path for that input. Flag unresolved choices and avoid generalizing one trace to every configuration.

## Compare behavior before and after a diff

- Trace both the dependencies a change uses and the callers it affects, including callers outside the diff.
- Compare the same input before and after the change. Distinguish a change in the implementation from a change visible to a caller. For new behavior, do not invent a previous path.

## Explain the result to the reader

- Lead with the observable behavior in domain terms. Include only the steps that explain it, not a log of the files you opened.
- Quote exact signatures, settings, or short call trees when the reader needs to know which component owns a decision or in what order calls occur.

## Examples

**Walk through one request.** For “What does the export endpoint return?”, trace the HTTP handler into the queue and back. A successful enqueue returns a job ID, not a PDF; the worker renders the file later.

**Explain the effect of a diff.** Instead of “The worker now reads `deadline` instead of `timeout`”, say “Child jobs now inherit the export's deadline, so page rendering stops when the export times out. Previously the worker ignored the deadline under the old field name.”

**Name ownership, not just the symptom.** The renderer now frees the tab's frame buffer after the last callback reads it. Previously, closing the tab freed the buffer while a callback could still use it.

References: Peter Naur, *Programming as Theory Building* (Microprocessing and Microprogramming 1985); Sean Goedecke, *How to read code*; Felienne Hermans, *The Programmer's Brain*; Jonathan Sillito et al., *Questions Programmers Ask During Software Evolution Tasks*.
