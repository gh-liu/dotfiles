---
name: code-reading
description: Trace execution paths and explain code behavior or edit impact. Use when mapping a module's boundaries, ownership, and indirect callers before an edit, walking through concrete inputs and outputs, following direct or indirect calls, or comparing effects on callers before and after a diff. Skip requests for a file location or line number alone.
metadata:
  kind: strategy
---

# Code reading

Read existing code to map its boundaries and ownership, assess caller impact before an edit, trace how a concrete input produces an observable result, and explain behavior or diff effects to a reader. For a walkthrough, trace the execution path; for a diff, explain the observable change for callers. Skip this work for symbol-location lookups alone.

## Map boundaries and ownership

- Reconstruct the module's underlying theory—its core abstraction, governing invariants, state ownership, existing seams and conventions, and where it breaks—rather than listing files in the order you opened them.
- Locate callers, entry points, and hidden side effects before assuming a change is local.

## Follow the execution path

- Pick a concrete call site or test. Map the entry point, the component boundaries it crosses, and the final output or side effect. For a small change, inspect only the relevant path.
- Verify each significant step against the implementation. Check helper preconditions, return values, side effects, and error branches rather than guessing from names or comments.
- Follow indirect calls through interface implementations, callbacks, event handlers, and configuration. If static evidence leaves dispatch ambiguous, use an available call stack or correlated trace to identify the path for that input. Distinguish statically possible paths from runtime-observed paths, flag unresolved choices, and avoid generalizing one trace to every configuration.

## Compare behavior before and after a diff

- Trace the dependencies a change uses, the callers it affects, and other readers of any shared or persisted state it mutates, including outside the diff.
- Compare the same input before and after the change. Distinguish a change in the implementation from a change visible to a caller. For new behavior, do not invent a previous path.

## Explain the result to the reader

- Lead with the observable behavior in domain terms. Include only the steps that explain it, not a log of the files you opened.
- Quote exact signatures, settings, or short call trees when the reader needs to know which component owns a decision or in what order calls occur.

## Examples

**Walk through one request.** For “What does the export endpoint return?”, trace the HTTP handler into the queue and back. A successful enqueue returns a job ID, not a PDF; the worker renders the file later.

**Explain the effect of a diff.** Instead of “The worker now reads `deadline` instead of `timeout`”, say “Child jobs now inherit the export's deadline, so page rendering stops when the export times out. Previously the worker ignored the deadline under the old field name.”

**Name ownership, not just the symptom.** The renderer now frees the tab's frame buffer after the last callback reads it. Previously, closing the tab freed the buffer while a callback could still use it.

References: Peter Naur, *Programming as Theory Building* (Microprocessing and Microprogramming 1985); Sean Goedecke, *How to read code*; Felienne Hermans, *The Programmer's Brain*; Jonathan Sillito et al., *Questions Programmers Ask During Software Evolution Tasks*.
