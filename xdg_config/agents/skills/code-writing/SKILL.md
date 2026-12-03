---
name: code-writing
description: Implement, modify, or refactor production code with minimal scope while encoding invariants in types, schemas, or assertions. Use when turning an agreed design, clear requirement, or confirmed bug diagnosis into code changes, rather than when clarifying ambiguous goals, reading unfamiliar code, diagnosing an unknown root cause, or writing tests alone.
---

# Code writing

Change only what the agreed goal and constraints require, keeping behavior predictable and invariants explicit. Confirm that the requirement, design, or root cause is settled first—stop to clarify or diagnose if not.

## Keep the diff minimal and local

- Before editing, inspect surrounding implementations, callers, and error handling so new code follows established project patterns.
- Solve the target problem without bundling unrelated cleanups, renames, or style churn. If existing or parallel edits outside your scope conflict with the change, report the conflict and narrow your footprint.
- When refactoring, keep observable behavior unchanged and separate structural changes from behavior changes.
- Extract a helper or module only when it simplifies a caller, shares logic across call sites, or owns a distinct responsibility; otherwise keep the code inline.
- Decompose modules around design decisions likely to change (data representations, external formats, policies) rather than execution steps, favoring deep modules with simple interfaces that hide complexity over shallow pass-through wrappers.

## Encode invariants in code

- Enforce long-term constraints with types, schemas, state transitions, or runtime assertions rather than relying on comments or caller discipline alone.
- Design operations so harmless edge cases need no special-case error handling where domain semantics allow.
- Reserve comments for non-obvious rationale and interface invariants that the code and types cannot express; never restate what the code already says.

## Advance in coherent steps

- Break multi-part edits into small steps that keep contracts consistent. Update an interface and the in-repository callers, tests, or configurations it affects together, and preserve external contracts and persisted formats unless a breaking migration is agreed.
- If implementation reveals a broken assumption, hidden coupling, or contract conflict that invalidates the agreed approach, stop and surface the finding—keeping partial edits intact rather than silently reverting or stacking workarounds, and listing the modified files and incomplete state.

## Examples

**Type boundary over comment.** Instead of passing a raw `string` with `// caller must trim and lowercase` across handlers, construct a `NormalizedHandle` at input parsing and accept `NormalizedHandle` in downstream function signatures.

**Fail explicitly at boundaries.** Instead of catching a malformed timeout setting and falling back to zero, reject the invalid value at startup with the offending key and expected format.

References: John Ousterhout, *A Philosophy of Software Design*; Kent Beck, *Tidy First?*; David L. Parnas, *On the Criteria To Be Used in Decomposing Systems into Modules* (CACM 1972).
