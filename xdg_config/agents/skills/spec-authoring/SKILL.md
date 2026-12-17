---
name: spec-authoring
description: Author and revise software specifications throughout their lifecycle. Use when drafting normative external contracts, documenting error, state-transition, and compatibility rules, linking specifications to authoritative schemas, or keeping spec-first and spec-anchored documents lean and synchronized.
metadata:
  kind: tactic
---

# Spec authoring

Author or revise a software specification that turns an agreed direction into an unambiguous contract document for review or implementation handoff. Keep the document focused on external contracts, normative obligations, and lifecycle boundaries rather than private internals or boilerplate templates. Skip this skill for localized edits whose existing code, schemas, and tests already capture the contract.

## Separate normative contracts from internals and context

- Write normative clauses against external interfaces, wire or storage formats, persisted records, and visible side effects. Keep private helper names, internal data structures, and internal call sequences out of the specification unless they are part of the public contract.
- Separate binding requirements from background and examples. Follow the project’s convention for requirement levels. If using BCP 14, declare it and reserve the special meanings for uppercase keywords such as `MUST`, `SHOULD`, and `MAY`.
- Replace vague qualifiers (“handle appropriately”, “reasonable retry”, “gracefully”) with concrete rules so readers and coding agents do not silently resolve ambiguity in conflicting ways.
- Organize settled decisions, explicit non-goals, and open questions into distinct sections. Leave unresolved contract choices explicitly open instead of inventing defaults to finish the draft.

## Document negative space and evolution contracts

- Specify full input and output contract rules: required vs. optional fields, defaults, unknown-field behavior, idempotency keys, ordering or pagination rules, and payload or rate limits.
- Document error and partial-failure contracts by caller action (retryable vs. terminal, invalid request vs. dependency failure, ambiguous timeout), stating what persisted state changes are allowed on failure and how callers or operators recover. State known abstraction leak conditions honestly (such as eventual consistency windows, ordering limits, or lock behavior) instead of hiding them.
- For stateful resources or protocols, document off-nominal transitions alongside the normal path—illegal transitions, duplicate deliveries, out-of-order events, cancellation, and timeouts—explicitly stating both forbidden corruptions and terminal completion or recovery states.
- When a specification spans persisted formats, public APIs, or rolling deployments, document compatibility and evolution rules—covering both documented schemas and observable behaviors callers may rely on (Hyrum's Law)—along with unknown-version handling, migration, rollback, and deprecation conditions.
- Check compatibility in each supported direction. A new response enum value may be legal in the new schema while breaking an older reader. State how that reader handles unknown values or how rollout prevents the mismatch.

## Keep the specification lean and linked to executable truth

- Place binding `MUST`/`MUST NOT` rules, key contract invariants, and explicit prohibitions near the top of the document so coding agents and reviewers encounter hard constraints before background context.
- Exclude codebase tours, directory trees, and restatements of details directly readable in the repository; redundant prose inflates agent exploration cost without improving adherence.
- Reference authoritative schemas, type definitions, interface IDLs, or existing test suites for mechanically checkable details instead of duplicating them in long Markdown prose.
- Maintain one concise specification document (or update an existing one) rather than splitting medium-sized work across separate boilerplate files (`requirements.md`, `design.md`, `tasks.md`), unless repository conventions require multiple files.

## Manage specification lifecycle and revisions

- Declare the document's lifecycle at the top: **spec-first** (a disposable task specification archived or removed after merge) or **spec-anchored** (a durable specification kept synchronized with code). Do not write one-off implementation notes as permanent docs.
- For a spec-anchored document, identify its authoritative location, state which code changes require updating the spec, and link the commands or suites that check conformance; leave architectural rationale and re-evaluation triggers to ADRs.
- When revising an existing specification, compare it against current code and active contracts first, list concrete divergences, and edit only the affected clauses.

## Examples

**Idempotent charges.** For 24 hours after a `POST /charges` completes, a retry by the same merchant with the same key and equivalent payload MUST return the original status and body. A different payload under that key MUST return `409 Conflict`. Neither case may create another charge. Define payload equivalence and in-flight retries separately.

**Late payment.** On `payment.succeeded`, a pending order becomes paid and records the receipt. A replay returns `200` without changing the paid order. A cancelled order MUST stay cancelled and schedule refund reconciliation once per payment, even on redelivery. An unknown `order_id` returns `404`.

**Explicit open question over silent disambiguation.** Instead of *"Handle stale reads gracefully during replica lag"*, write: *"Open question: When the read replica lags behind a committed write, should `GET /account` wait up to 200ms, route to primary, or return stale data with a staleness header? Implementation is blocked until resolved."*

**Lean spec linked to executable truth.** Instead of pasting a 200-line JSON schema and repository directory overview into `SPEC.md`, open with five `MUST`/`MUST NOT` contract clauses and error semantics, reference `proto/billing/v1/charge.proto` as the authoritative schema, and link the conformance tests.

For empirical studies, failure data, and the limits of specification workflows, see [Evidence and field notes](references/evidence.md).

References: Scott Bradner, *Key words for use in RFCs to Indicate Requirement Levels* (RFC 2119); David L. Parnas and Paul C. Clements, *A Rational Design Process: How and Why to Fake It* (IEEE TSE 1986); Daniel M. Berry, Erik Kamsties, and Michael M. Krieger, *From Contract Drafting to Software Specification*; Robyn R. Lutz, *Analyzing Software Requirements Errors in Safety-Critical, Embedded Systems* (IEEE RE 1993); Chris Newcombe et al., *How Amazon Web Services Uses Formal Methods* (CACM 2015); Shyam Agarwal et al., *Spec-Driven Development as Prescribed and as Practiced* (arXiv:2608.25202); Barry Leiba, *Ambiguity of Uppercase vs Lowercase in RFC 2119 Key Words* (RFC 8174); Google, *AIP-180: Backwards Compatibility*.
