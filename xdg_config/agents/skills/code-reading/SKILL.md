---
name: code-reading
description: Trace code from a concrete input to an observable result and explain how it behaves or what a change does at the right level. Use when giving code walkthroughs, answering behavior questions, tracing callers affected by a diff, or explaining diffs, commits, or fixes, rather than for single-definition lookups, auditing changes for defects, implementing changes, or diagnosing an unknown failure.
metadata:
  kind: practice
---

# Code reading

Trace the code before explaining it, then lead with observable behavior rather than implementation detail or reading steps. For small, self-contained code or diffs, read directly and check only the surrounding context needed to answer.

## Trace the execution path

- Follow one concrete input or event from entry to observable result, anchoring on entry handlers, type definitions, state mutations, invariant checks, and tests before diving into dense logic.
- Open a helper's implementation whenever the answer depends on its exact behavior, side effects, or edge cases; never present an uninspected helper as verified fact.
- Traverse actual incoming and outgoing dependencies—callers, argument and error handling, and where values originate, change, and are consumed—including unchanged callers outside a diff.
- Check indirect dispatch paths (interface implementations, callbacks, event handlers, configuration) when direct call sites do not appear, and flag any path you cannot verify statically.

## Check for gaps

- With a diff, read substantive hunks in order—skipping generated files, lockfiles, or mechanical edits unless relevant—and trace any unaccounted hunk through its callers or consumers.
- Without a diff, verify the traced path against a concrete call site or test for preconditions, state setup, failure branches, or assertions that contradict or complicate the explanation.

## Explain at the right level

- Make the first sentence state what the code does or what now behaves differently rather than narrating your reading passes, citing only the source locations that verify the claim and flagging unverified runtime, configuration, or product assumptions.
- Describe behavior in domain abstractions (sessions, headers, jobs, lifetimes) before raw syntax, compare the same case before and after for a change without inventing a before path for new behavior, and quote exact signatures, settings, or short call trees only when exact text, order, or ownership matters.

## Examples

**Lead with orchestration, not a field rename.** Child jobs now inherit the export's deadline, so page renders stop when the export times out. Previously the worker ignored the deadline because it arrived under the wrong field name.

**Name ownership, not just the symptom.** The renderer now frees the tab's frame buffer after the last callback reads it. Previously, closing the tab freed the buffer while a callback could still use it.

References: Sean Goedecke, *How to read code*; Felienne Hermans, *The Programmer's Brain*; Amy J. Ko et al., *An Exploratory Study of How Developers Seek, Relate, and Collect Relevant Information during Software Maintenance Tasks* (IEEE TSE 2006).
