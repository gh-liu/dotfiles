# Agent skills

Authoring conventions for self-maintained L2 skills, based on the [Agent Skills specification](https://agentskills.io/specification). See [../README.md](../README.md) for L0–L3 placement rules and `skillsu` sync after edits.

## Layout and frontmatter

Each skill lives in `<name>/SKILL.md`, with optional supporting files under `scripts/`, `references/`, or `assets/` linked by relative paths. Move large templates, reference tables, datasets, or extended examples into `references/` to keep `SKILL.md` focused.

```markdown
---
name: <skill-name>
description: <What the skill does.> Use when <triggers>, rather than <negative triggers>.
metadata:
  kind: <strategy | tactic | practice>
---
```

- `name`: Spec requirement—match the parent directory name (`1–64` characters, lowercase `a-z`, `0-9`, and internal single hyphens; no leading, trailing, or consecutive hyphens). Repo style—prefer a two-word singular noun or gerund phrase (e.g., `behavior-testing`, `code-reading`, `failure-diagnosis`, `git-commit`), keeping plural only when inherent to the concept or product name (e.g., `design-options`, `gemini-decisions`).
- `description`: Write a single-line string (`≤ 1024` characters, target `200–400` characters) to stay compatible with lightweight frontmatter parsers (avoid `>` or `|` multi-line block scalars). Wrap the value in double quotes whenever it contains YAML-significant syntax such as `: ` or `# `.
- `metadata.kind`: Optional spec-compliant `string -> string` governance tag (used for repository audits; not injected into model routing lists). Classify each self-maintained skill as `strategy`, `tactic`, or `practice` under the boundaries below.
- **Routing formula**: Start with an imperative sentence stating what the skill does, followed by a `Use when ..., rather than ...` sentence stating concrete triggers and negative boundaries without naming other skills.

## Structure and prose

- **Language and clarity**: Write instructions in English following [technical-writing](technical-writing/SKILL.md) (ASD-STE100 principles): use concrete subjects and imperative verbs, express one main idea per sentence, and keep terminology consistent. Keep each bullet to one focused rule (roughly 1–2 sentences, under ~55 words) instead of packing multiple independent rules into one paragraph.
- **Signal density and formatting**: Avoid hard line or word caps on the `SKILL.md` body (Goodhart's Law—only `description` has a 1024-character spec limit), and instead maximize signal-to-token ratio (Data-Ink Ratio / MDL / Omit Needless Words): keep only non-obvious deltas whose removal would cause the model to make a wrong decision, offload large templates, reference tables, datasets, or extended examples to `references/` via progressive disclosure, and keep one paragraph or bullet per line without hard column wrapping or decorative horizontal rules (`---`).
- **Information order**: Present each skill in three layers without forcing fixed boilerplate headings (`What` / `Why` / `How`):
  1. **What it is**: Open under `# Title` with 1 sentence stating the skill's core purpose or stance—optionally with a brief failure-mode anchor showing what goes wrong without it. Do not open with procedural steps.
  2. **When to use or skip**: Follow with 1–2 sentences stating entry, skip, or depth-scaling criteria—inline in the opening paragraph for short skills (keeping the opening paragraph to 1–3 sentences total and free of execution steps), or as the first `##` section when scope judgment is complex. Avoid lengthy motivation prose.
  3. **How to apply**: Use flat, imperative `##` sections for the decisions or actions the agent takes instead of nesting everything under a single `## How` heading. For strategy skills, organize by decision points or execution stages; for tool or CLI skills, organize by task workflows, safety guardrails, and post-action verification. State each rule once instead of repeating it across principles, workflow steps, stopping criteria, and anti-pattern lists.
- **Examples**: Give a set of examples a `## Examples` heading with a bold label per example. Put a single illustrative artifact, such as a commit message, in a fenced block under the rule it illustrates.
- **References**: When a skill draws on books, papers, or standards, add a single-line `References:` footer at the end of `SKILL.md` listing only authors and titles (no separate `## References` heading or book summaries).

## Boundaries and layering

- **Strategy vs. tactics (`metadata.kind`)**: Keep judgment frameworks orthogonal to carrier/tool execution so skills compose cleanly without drift:
  - `strategy`: Tool- and carrier-independent judgment or framing principles (e.g., `problem-modeling`, `problem-stating`, `design-options`, `failure-diagnosis`, `code-writing`, `code-review`). Do not bind specific document templates, layout rules, or CLI commands.
  - `tactic`: Tool/CLI workflows, document/record governance, or communication craft (e.g., `technical-writing`, `visual-explanation`, `architecture-decision`, `git-commit`). Do not duplicate general reasoning principles owned by a `strategy` skill.
  - `practice`: Tightly coupled strategy and execution hygiene for a single closed-loop task (e.g., `behavior-testing`, `ablation-study`, `code-reading`). Allow this only when the tactical hygiene has no standalone reuse outside that strategy and splitting them would risk partial loading; still separate judgment criteria from execution hygiene inside the file.
- **Cross-skill boundaries**: Keep each skill self-contained and composable without conflicting defaults for the same decision. When a self-maintained skill overlaps with a third-party skill, narrow its scope in `description` via negative triggers rather than editing the third-party skill.
- **L0 overlap**: Global [AGENTS.md](../AGENTS.md) (L0) already states collaboration rules and engineering principles (such as boundary parsing and explicit failure) and forbids exposing internal process labels. Add only skill-specific mechanics or examples instead of restating them; repeat the process-label reminder only in skills with multi-stage frameworks (such as `problem-modeling`) where the model is prone to echoing section headings (`Step 1`, checklist scores, or framework names).

## Validation and lifecycle

- **Ablation delta test**: Judge every rule or reference block by whether removing it causes the model to fail on a representative bad case—drop defaults the model already follows and rules already enforced in L0.
- **Counterexample-driven authoring**: When creating or revising a skill, anchor rules to concrete failure modes (e.g., an underspecified design missing SLOs, a solution-leaking problem statement, or an On-CPU profile missing an Off-CPU lock wait) and distill the highest-leverage contrasts (`Instead of X, write Y`) into `## Examples`.
- **Trigger-driven evolution**: Add a skill only for a recurring real gap rather than to fill a taxonomy table; revise an existing skill when real sessions expose a concrete blind spot, and merge or retire skills whose delta has been absorbed or that stop firing.
