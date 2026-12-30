---
name: agents-md-authoring
description: Write the repository instructions in a project AGENTS.md. Use when deciding which instructions to keep, scoping rules across directories, resolving stale or conflicting guidance, or checking whether an instruction changes agent behavior. Skip ordinary coding tasks that only need to read those instructions.
metadata:
  kind: tactic
---

# AGENTS.md authoring

A project `AGENTS.md` should change a decision an agent could plausibly get wrong in this repository.

Use this guidance when the instructions themselves are the deliverable. Reading them to perform an ordinary coding task does not call for an instruction audit. For review-only requests, report findings and proposed wording without editing files.

## Find the decisions that need guidance

- Start with a representative task and the paths it touches. Read the applicable instructions, contributor docs, and the scripts or checks that establish the actual workflow. For a new file, look especially for non-obvious entry points, generated files, and checks that can pass without exercising the change.
- For each candidate, name the likely mistake, its consequence, and the action the agent should take instead. Check the premise against current evidence. A single failed run can reveal a tooling defect without establishing a project convention.
- Prefer recurring, hard-to-infer decisions. Record confirmed constraints and costly traps before the first incident when the risk is already clear. Leave isolated workarounds in the task record unless their continued use has an explicit condition for removal.

## Choose the owner and scope

- Keep personal preferences in personal instructions. Put shared project rules where contributors can discover them without the author's global configuration.
- For a mechanical invariant, check whether a safer default or an actionable diagnostic would prevent the mistake. Use pre-action controls for irreversible effects. Keep only the decision the agent still needs to make, such as when to run a check.
- Verify how the target tools discover and combine instructions for the actual working directories. Check ancestor files, overrides, and generated copies before choosing a location. A child file may never load for a task started at the repository root.
- Use the narrowest location that reliably reaches all affected tasks. If a rule spans directories or a tool reads only the root, qualify it by path or trigger in the common file. Avoid repeating the rule in every subtree.
- Trace conflicting rules to their source. Distinguish an intentional exception from an obsolete instruction. If evidence cannot settle a policy choice, show the conflicting clauses and the concrete decision they change. Leave the disputed policy open.

## Write and maintain the instruction

- State the trigger and action together. Include the working directory, command, and observable success condition when they affect the outcome. Explain a surprising constraint briefly. Distinguish mandatory gates from recommended shortcuts.
- Keep the project's language and structure. Replace stale clauses at their source, including templates that generate instructions. Remove a duplicate only after checking that its replacement reaches the same tasks and preserves exceptions.
- Keep architecture tours, volatile inventories, and session history out of the file. Link to authoritative references when the agent needs context. If no candidate changes a decision, explain why no new file or rule is needed.

## Check the effect

- Resolve linked paths and verify command names, prerequisites, and targets against the project. Run safe checks within scope. Distinguish static inspection from observed execution.
- Compare a task that should trigger the rule with a nearby task that should remain unaffected. Check the effective instructions from each relevant starting directory. For a deletion, identify what still prevents the original mistake or why the risk has gone away.
- To measure behavioral impact, replay the same request in fresh contexts with and without the rule. Hold the tool, model, starting directory, and repository state fixed apart from the instruction.
- Check separately whether the tool loaded the rule, the agent changed its action, and the task succeeded; report untested cases and distinguish predicted effects from observations.
- After a model or harness upgrade, replay the original failure without the workaround before carrying it forward.
- For efficiency claims, compare cost or time alongside task outcomes rather than treating token reduction as proof of improvement.

## Examples

**Generated client.** A root-level API change affects both `schema/` and `client/`. If root sessions miss `client/AGENTS.md`, put the trigger at the root. For a repository with a verified generator, write “For API changes, edit `schema/api.yaml` and run `make client` from the repository root. Review the generated diff in `client/`. Direct edits there disappear on regeneration.” A client README edit should skip generation.

**Local exception.** The root guide recommends `make test`, but it skips `native/`. If the guide claims full coverage, correct that claim. Document the native test command where native tasks will see it. Check that a native fix runs the missing suite and a docs edit does not acquire a native toolchain requirement.

**Retired workaround.** A pinned tool once required serial tests. Confirm the supported versions no longer have the defect and check a parallel run before removing the workaround. Preserve the restriction for any supported environment still affected.

References: Thibaud Gloaguen et al., *Evaluating AGENTS.md: Are Repository-Level Context Files Helpful for Coding Agents?*; Jai Lal Lulla et al., *On the Impact of AGENTS.md Files on the Efficiency of AI Coding Agents*.
