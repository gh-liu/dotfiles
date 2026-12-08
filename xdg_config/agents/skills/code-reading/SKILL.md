---
name: code-reading
description: Trace code from a concrete input to an observable result and explain how it behaves or what a change does at the right level. Use when giving code walkthroughs, answering behavior questions, tracing callers affected by a diff, or explaining diffs, commits, or fixes, rather than for single-definition lookups, auditing changes for defects, implementing changes, or diagnosing an unknown failure.
metadata:
  kind: practice
---

# Code reading

Trace code from a concrete input to an observable result, then explain behavior at the domain level rather than narrating your reading passes. For small, self-contained code or diffs, check only the surrounding context needed to answer.

## Trace without blind spots

- For broad or unfamiliar codebases, build a top-down map first—domain goals and entry points, component boundaries and data flow, then module contracts—before diving into line-level implementation details only where the task requires it.
- Open a helper's implementation whenever the answer depends on its behavior, side effects, or edge cases; never present an uninspected helper as verified fact.
- Trace incoming and outgoing dependencies—including unchanged callers outside a diff—and verify the path against a concrete call site or test for preconditions or failure branches that complicate the explanation.
- Check indirect dispatch paths (interface implementations, callbacks, event handlers, configuration) when direct call sites do not appear, and flag any path that cannot be verified statically.

## Explain behavior first

- Open with what the code does or what now behaves differently instead of recounting which files you opened.
- Describe behavior in domain abstractions (sessions, headers, jobs, lifetimes) before raw syntax; for changes, compare the same case before and after without inventing a before path for new behavior.
- Quote exact signatures, settings, or short call trees only when exact text, order, or ownership matters.

## Examples

**Top-down map before deep reads.** When onboarding to an unfamiliar service, inspect entry points, package boundaries, data flow, and exported contracts first to orient the explanation, then open only the implementation files on the requested path instead of reading every module sequentially.

**Lead with orchestration, not a field rename.** Child jobs now inherit the export's deadline, so page renders stop when the export times out. Previously the worker ignored the deadline because it arrived under the wrong field name.

**Name ownership, not just the symptom.** The renderer now frees the tab's frame buffer after the last callback reads it. Previously, closing the tab freed the buffer while a callback could still use it.

References: Sean Goedecke, *How to read code*; Felienne Hermans, *The Programmer's Brain*.
