# Agent skills

Authoring conventions for self-maintained L2 skills, based on the [Agent Skills specification](https://agentskills.io/specification). See [../../xdg_config/agents/README.md](../../xdg_config/agents/README.md) for L0–L3 placement rules and `skillsu` sync after edits.

## Content scope

Each piece of skill guidance should help answer at least one of three questions.

- **Working agreements — How do we work with people?** Cover collaboration, communication, decision authority, and when to seek input.
- **Engineering taste — How do we make good engineering decisions?** Explain trade-offs, judgment criteria, and when a default would be wrong.
- **Engineering practices — How do we do good engineering?** Describe methods, tools, procedures, and ways to verify the outcome.

A skill may address any subset of these questions. Evaluate supporting facts, concepts, and examples in the context of the decision or action they inform. These questions require no extra sections or labels.

## Layout and frontmatter

Each skill lives in `<name>/SKILL.md`, with optional supporting files under `scripts/`, `references/`, or `assets/` linked by relative paths. Move large templates, reference tables, datasets, or extended examples into `references/` to keep `SKILL.md` focused.

```markdown
---
name: <skill-name>
description: <What the skill does.> Use when <concrete task or decision>.
metadata:
  kind: <strategy | tactic | practice>
---
```

- `name`: Match the parent directory name (1–64 lowercase ASCII letters, digits, and single internal hyphens). Use a natural noun phrase with the domain or object first. Prefer two words, but keep a single established term (`debugging`) or a longer name when it clarifies the scope. Use established terms (`solution-design`, `git-commit`) rather than forcing an `-ing` ending.
- `description`: Use a single line (at most 1024 characters). Quote YAML-sensitive text such as `: ` or `# `. Avoid multiline block scalars.
- `metadata.kind`: Spec-compliant `string -> string` authoring label validated against `{strategy, tactic, practice}` by `script/tests/test_agent_resources.py`; it is not injected into model routing lists. Classify each self-maintained skill under the boundaries below.
- **Routing**: Start with the task, then give concrete triggers in a `Use when ...` sentence. Add an exclusion only to distinguish a likely competing task. Do not name sibling skills or summarize the procedure here.

## Structure and prose

- **Language and clarity**: Write instructions in English following [technical-writing](../../xdg_config/agents/optional-skills/technical-writing/SKILL.md) (ASD-STE100 principles): use concrete subjects and imperative verbs, express one main idea per sentence, and keep terminology consistent. Keep each bullet to one focused rule (roughly 1–2 sentences, under ~55 words) instead of packing multiple independent rules into one paragraph.
- **Signal density and formatting**: Avoid hard line or word caps on the `SKILL.md` body (Goodhart's Law—only `description` has a 1024-character spec limit), and instead maximize signal-to-token ratio (Data-Ink Ratio / MDL / Omit Needless Words): keep only non-obvious deltas whose removal would cause the model to make a wrong decision, offload large templates, reference tables, datasets, or extended examples to `references/` via progressive disclosure, and keep one paragraph or bullet per line without hard column wrapping or decorative horizontal rules (`---`).
- **Information order**: Present each skill in three layers without forcing fixed boilerplate headings (`What` / `Why` / `How`):
  1. **What it is**: Open under `# Title` with 1 sentence stating the skill's core purpose or stance—optionally with a brief failure-mode anchor showing what goes wrong without it. Do not open with procedural steps.
  2. **When to use or skip**: Follow with 1–2 sentences stating entry, skip, or depth-scaling criteria—inline in the opening paragraph for short skills (keeping the opening paragraph to 1–3 sentences total and free of execution steps), or as the first `##` section when scope judgment is complex. Avoid lengthy motivation prose.
  3. **How to apply**: Use flat, imperative `##` sections for the decisions or actions the agent takes instead of nesting everything under a single `## How` heading. For strategy skills, organize by decision points or execution stages; for tool or CLI skills, organize by task workflows, safety guardrails, and post-action verification. State each rule once instead of repeating it across principles, workflow steps, stopping criteria, and anti-pattern lists.
- **Examples**: Give a set of examples a `## Examples` heading with a bold label per example. Put a single illustrative artifact, such as a commit message, in a fenced block under the rule it illustrates.
- **References**: When a skill draws on books, papers, or standards, add a single-line `References:` footer at the end of `SKILL.md` listing only authors and titles (no separate `## References` heading or book summaries).

## Boundaries and layering

- **Strategy vs. tactics (`metadata.kind`)**: Keep judgment frameworks orthogonal to carrier/tool execution so skills compose cleanly without drift:
  - `strategy`: Tool- and carrier-independent judgment or framing principles (e.g., `problem-definition`, `solution-design`, `code-implementation`, `behavior-testing`, `code-reading`, `debugging`). Do not bind specific document templates, layout rules, or CLI commands.
  - `tactic`: Tool/CLI workflows, document/record governance, or communication craft (e.g., `git-commit`). Do not duplicate general reasoning principles owned by a `strategy` skill.
  - `practice`: Tightly coupled strategy and execution hygiene for a single closed-loop task. Allow this only when the tactical hygiene has no standalone reuse outside that strategy and splitting them would risk partial loading; still separate judgment criteria from execution hygiene inside the file.
- **Cross-skill boundaries**: Keep each skill self-contained and composable without conflicting defaults for the same decision. Split peer `strategy` skills along independently enterable decisions and deliverables; merge them when splitting would risk partial loading that breaks a closed loop (such as framing a problem together with its observable pass conditions). When a self-maintained skill overlaps with a third-party skill, narrow its scope in `description` via negative triggers rather than editing the third-party skill.
- **Neighbor skills**: Skills that compete for similar requests must give shared words distinct meanings. A problem's pass condition is not an implementation plan or test suite; generating and qualitatively comparing designs is not formal weighted scoring of a fixed shortlist; tracing normal code behavior is not defect review or failure diagnosis; authoring tests is not formal Pass/Fail/Inconclusive verification.
- **Progressive disclosure & lint**: Keep entry criteria, core judgment rules, stop conditions, and explicit links to `references/` inside `SKILL.md` so every positive promise in `description` stays verifiable in the main file (semantic lint does not expand linked files).
- **Decoupled from prompts**: L2 skills must not depend on a specific slash prompt, harness command, or install path; L3 prompts likewise stay decoupled and rely on skill descriptions for routing.
- **Inventory vs. kind**: Keep the human inventory in [skill inventory](../../xdg_config/agents/README.md#6-自建-skills-清单). `metadata.kind` stays an authoring label and does not define that inventory.
- **L0 overlap**: Treat [AGENTS.md](../../xdg_config/agents/AGENTS.md) as the source of global collaboration and engineering rules. Keep only skill-specific decisions, mechanics, and counterexamples. Mention internal process labels only where a workflow risks exposing them in the answer.

## Semantic lint

Run these opt-in checks from the repository root with Node.js 24+ and `GEMINI_API_KEY` in the environment. They call the [Google Decisions API](https://aistudio.google.com/docs/decisions-api) directly with `gemini-decision-2`. The managed Pi SDK only parses local frontmatter. Set `PI_CODING_AGENT_DIR` if its installation is outside `~/.pi/agent`. An optional `GEMINI_API_HTTP_PROXY` requires a Node release with `http.setGlobalProxyFromEnv` (tested on Node 26.13.1).

```sh
node script/skill/lint-fit.mjs
node script/skill/lint-mismatch.mjs
```

- **Fit:** Each skill must have P(aligned) ≥ 95%, P(overpromise) ≤ 10%, and P(missing) ≤ 10%. All three gates apply to every skill, not their average.
- **Coverage:** One four-way question distinguishes an unadvertised independent task (`missing`), omitted supporting details (`detail`), explicit coverage (`complete`), and an extra promise (`extra`). Only P(missing) counts as omission, even if another label wins. Overpromise remains a separate check.
- **Mismatch:** Pair each body with every other description in both directions. Fail if P(aligned) is highest, including ties with P(partial) or P(unrelated). The table lists failing pairs, body first.
- Both commands use unrounded probabilities. Add `--json` for all rows. Exit status: `0` pass, `1` findings, `2` incomplete or invalid run. An incomplete run is not a verdict.
- **Data and cost:** Each command sends one request per source skill to Google. The shared input contains the body and examples, excluding frontmatter, the leading title and the final references line. Each question includes only its target description. Fit asks three questions per body. Mismatch asks one per other description, for N × (N − 1) judgments. Neither command expands linked files or reads installed copies. Only run on trusted, shareable content. Do not enable online lint by default in CI.
- Run `node --test script/skill/lint.test.mjs` for offline checks. Check findings against the actual guidance before editing. Agreement does not establish routing accuracy.

## Validation and lifecycle

- **Ablation delta test**: Name a representative failure that a rule prevents. Drop rules already covered elsewhere. For routing edits, replay explicit requests, implicit matches, adjacent tasks and cases needing no skill in fresh sessions with the same model, harness and starting state. Check discovery, selection and final behavior separately. A correct result after explicit invocation does not establish automatic routing.
- **Counterexample-driven authoring**: When creating or revising a skill, anchor rules to concrete failure modes (e.g., an underspecified design missing SLOs, a solution-leaking problem statement, or an On-CPU profile missing an Off-CPU lock wait) and distill the highest-leverage contrasts (`Instead of X, write Y`) into `## Examples`.
- **Conditional guidance**: Distinguish hard constraints from defaults. State when a recommendation applies, what trade-off justifies it, and when a different choice would be preferable.
- **Example correctness**: Review examples as rigorously as the rules they illustrate. Make material assumptions explicit and check that examples preserve the relevant contracts and invariants.
- **Evidence boundaries**: Match the strength of each conclusion to the evidence supporting it. Identify what a check establishes, what it cannot establish, and which assumptions limit the result.
- **Trigger-driven evolution**: Add a skill only for a recurring real gap rather than to fill a taxonomy table; revise an existing skill when real sessions expose a concrete blind spot, and merge or retire skills whose delta has been absorbed or that stop firing.
