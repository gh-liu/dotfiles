---
name: domain-driven-design
description: Model the business model of a workflow. Use when naming decisions and events in domain language, separating conflicting meanings, or deciding which facts must stay consistent under concurrency and retries. Skip routine CRUD that does not need a business model.
metadata:
  kind: strategy
---

# Domain-driven design

Domain-driven design (DDD) models business decisions in the language of the domain. Use bounded contexts to separate meanings and aggregates to protect business invariants. Start from a concrete workflow; for routine CRUD, do not mirror each table with an aggregate or service.

## Discover the decision in business language

- Start with one real workflow. Identify the request, decision maker, required facts, and resulting state. Ask a domain expert for two almost identical cases that require different outcomes. What fact changes the decision?
- Compare business examples and policies with tests and current behavior. If they disagree, ask the domain owner which outcome is correct for that case. Until then, distinguish the observed behavior from the proposed rule.
- Build a ubiquitous language with domain experts. Distinguish a command that can fail (`ReserveRefund`) from a fact that has occurred (`RefundReserved`). Replace vague verbs like “process” with the actual decision. Use the same terms in conversation, code, and tests within that context.
- For a disputed workflow, consider EventStorming: order the events with domain experts, then work backward to commands, actors, and policies. Mark gaps and disagreements; a timeline inferred from code is not stakeholder agreement.

## Separate business capabilities from model boundaries

- A subdomain describes part of the business problem. A bounded context is where a particular model and vocabulary apply. A deployment unit is an operational choice. Do not infer a one-to-one mapping from tables, teams, or services.
- Spend the most modeling effort on the core capabilities that differentiate the business. For supporting work, model only the rules it owns. For generic capabilities, check whether an existing solution fits before building a custom model.
- Consider separate models when a term implies conflicting rules, identities, or lifecycles. Different views of the same fact alone do not justify a split. Ask which decisions can change independently and which require constant coordination.
- Distinguish current and proposed boundaries on the context map. For each crossing, name the authoritative source, downstream consumer, contract, and translation. If an upstream concept would distort the local model, isolate its translation in an anti-corruption layer rather than sharing the upstream entity.

## Derive aggregates from invariants

- State what must be true after every successful commit and which temporary inconsistencies the business permits. Find two commands that could each pass alone but jointly violate a rule. The shared facts they must protect reveal the candidate consistency boundary.
- Choose the smallest aggregate that can enforce the rule. Route changes through its root and identify how concurrent writes are serialized or rejected. A root method alone cannot prevent stale writes. Do not pull related objects into the aggregate just for navigation or reporting.
- Track an entity by identity across changes. Use an immutable value object when equal values are interchangeable. For example, if a later address book edit must not change an existing order, store a shipping address snapshot on the order.
- Put decisions on the objects that own the facts, or in a domain service when no one object naturally owns the rule. Keep I/O and transaction coordination in the application layer.
- If a hard rule spans proposed aggregates, revisit ownership or provide an explicit atomic guarantee. Do not silently replace it with eventual consistency. When delay is acceptable, name the pending state, completion or recovery owner, and what a duplicate, late, or failed message does.
- For retries, define what identifies one business intent, who remembers it, and for how long. Test both a reused key with different parameters and two legitimate commands with identical payloads.

## Challenge the model against the system

- Trace one command from its entry point to the rule, durable write, and observable result. Check for other paths that bypass the rule. For a proposed model, name where the rule would be enforced and what would falsify it.
- Distinguish internal domain events from external integration contracts. If another context relies on a committed fact, explain how it will learn of the change after a crash and why a rollback cannot publish a false fact.
- Replay the contrasting cases and any relevant race or retry. Show which rule prevents an invalid result and how legitimate work can still finish. If a boundary adds coordination without protecting a rule or separating meanings, try a simpler model.
- In an existing system, check dependency cycles and changes that repeatedly cross the proposed boundary. Treat these as clues, not proof. Try a module boundary for one workflow before proposing a service split. DDD alone does not require microservices, CQRS, or event sourcing.

## Examples

**An approved return is not a paid refund.** Returns decides whether goods are eligible for return. Payments decides how much can be refunded against a capture. Translate `ReturnApproved` into a request for Payments, not a shared `Order.refunded` flag. A payment refusal must not erase the approval or tell the customer that money moved.

**Two valid requests, one violated rule.** Suppose completed refunds plus active reservations must never exceed the captured amount. Two returns each request a USD 70 refund against the same USD 100 payment. Both can pass a stale balance check. Reserve atomically against one balance per payment capture: one succeeds, leaving USD 30. A retry with the same request ID must not reserve twice.

**A timeout is not a refusal.** If the provider may have paid, keep the reservation pending while Payments reconciles the outcome. On confirmed success, move the amount from reserved to completed; on definitive failure, release it. Handle duplicate confirmations without counting the refund twice.

For research findings, source data, and the limits of these heuristics, see [Evidence and field notes](references/evidence.md).

References: Eric Evans, *Domain-Driven Design Reference*; Vaughn Vernon, *Effective Aggregate Design*; Martin Fowler, *Bounded Context* and *Ubiquitous Language*; Malcolm Featonby, *Making Retries Safe with Idempotent APIs*.
