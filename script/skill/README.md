# Skill semantic lint scripts

Opt-in online checks for `agents/skills/` descriptions and bodies, plus offline unit tests for the lint verdict logic. See [../../agents/skills/README.md#semantic-lint](../../agents/skills/README.md#semantic-lint) for the pass/fail gates.

## Requirements

- Run from the repository root with Node.js 24+ and `GEMINI_API_KEY` set in the environment.
- Calls the [Google Decisions API](https://aistudio.google.com/docs/decisions-api) directly with `gemini-decision-2`.
- The managed Pi SDK only parses local frontmatter; set `PI_CODING_AGENT_DIR` if its installation is outside `~/.pi/agent`.
- Optional `GEMINI_API_HTTP_PROXY` requires a Node release with `http.setGlobalProxyFromEnv` (tested on Node 26.13.1).

## Commands

```sh
node script/skill/lint-fit.mjs
node script/skill/lint-mismatch.mjs
node --test script/skill/lint.test.mjs
```

- Pass `--json` to either lint script to print all rows with unrounded probabilities.
- Exit status: `0` pass, `1` findings, `2` incomplete or invalid run. An incomplete run is not a verdict.

## Data and cost

- Each online command sends one request per source skill to Google.
- The shared input contains the body and examples, excluding frontmatter, the leading title, and the final `References:` line. Each question includes only its target description.
- `lint-fit.mjs` asks three questions per body; `lint-mismatch.mjs` asks one per other description, for `N × (N − 1)` judgments.
- Neither command expands linked files or reads installed copies.
- Only run on trusted, shareable content. Do not enable online lint by default in CI.
