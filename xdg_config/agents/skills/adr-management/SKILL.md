---
name: adr-management
description: Manage Architecture Decision Records (ADRs) throughout their lifecycle. Use when consulting accepted constraints, documenting rationale and trade-offs, or drafting, deprecating, and superseding records.
metadata:
  kind: tactic
---

# ADR management

Use Architecture Decision Records (ADRs) to preserve the constraints, trade-offs, and applicability limits of architectural choices whose rationale cannot be reconstructed from code or tests alone.

## Consult and scope ADRs

- Check active ADRs for constraints on architectural boundaries, cross-cutting conventions, storage formats, and integrations. When a request conflicts with an accepted decision, identify the affected work. Continue authorized analysis or drafting. Defer conflicting implementation until the project resolves the decision.
- Write an ADR only for decisions that are costly to reverse or constrain future work across components. Leave local implementation choices to code and tests.

## Record decision rationale and lifecycle

- Document the driving constraints, supporting evidence, and only the viable alternatives actually evaluated—never pad the record with dummy options or sales language.
- Record concrete long-term costs, operational burden, and coupling consequences of the chosen option, and link related active ADRs so cross-record dependencies stay traceable.
- Document applicability boundaries and re-evaluation triggers for key assumptions (workload, scale, team, or external systems), separating changes that invalidate the decision from metric signals and windows that trigger review.
- When a review trigger fires, check which assumption changed and which parts of the decision still apply. A threshold crossing calls for review. It does not retire the accepted decision.
- Follow the project's status names and approval process. Preserve accepted decisions and record replacements in new ADRs. When the project has no convention, draft as `Proposed` and edit in place until `Accepted`.
- Link the proposed replacement to the old record. Mark the old decision as superseded only after the replacement is accepted. In the default template, use `Supersedes` and `Superseded by` for those links, and `Deprecated` for retirement without a replacement.

## Format the record

Prefer the repository's existing ADR directory, numbering, language, and template. When none exists, use the Markdown structure below in the project's documentation language:

```markdown
# ADR-<number> <Decision Title>

Status: <Proposed | Accepted | Deprecated | Superseded by ADR-<number>>
Date: <YYYY-MM-DD>
Supersedes: <ADR-<number>, omit if none>
Related: <ADR-<number>, comma-separated; omit if none>

## Context and constraints
<Problem to solve, constraints shaping the choice, and supporting evidence>

## Decision and trade-offs
<Chosen approach, its accepted costs and consequences, why it won, and trade-offs of the alternatives compared>

## Re-evaluation conditions
<Changes that invalidate this approach, and signals or metric thresholds that trigger review>
```

## Examples

**ADR-worthy boundary vs. local choice.** Switching event storage from relational tables to an append-only log with consumer offsets warrants an ADR because it constrains replay, schema evolution, and downstream consumers. Replacing a module-private regex parser with a state machine stays in code and tests.

**Supersede instead of editing history.** Instead of editing `Accepted` `ADR-012` in place when migrating from Redis locks to Postgres advisory locks, draft `ADR-027` as `Proposed` with `Supersedes: ADR-012`. Update `ADR-012` to `Superseded by ADR-027` only when `ADR-027` becomes `Accepted`.

References: Michael Nygard, *Documenting Architecture Decisions*; Olaf Zimmermann, *How to Create Architectural Decision Records (ADRs) — and How Not To*; Philippe Kruchten, Rafael Capilla, and Juan Carlos Dueñas, *The Decision View's Role in Software Architecture Practice* (IEEE Software 2009).
