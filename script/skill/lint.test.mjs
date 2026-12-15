import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { fitLint } from "./lint-fit.mjs";
import { mismatchLint } from "./lint-mismatch.mjs";
import { evaluate, skill } from "./lint.mjs";

const skills = ["a", "b", "c"].map(name => ({ name, body: `body ${name}`, description: `desc ${name}` }));

function choice(aligned, partial, unrelated) {
  return { type: "choice", probabilities: { aligned, partial, unrelated } };
}

function scores(aligned, overpromise, omission) {
  return {
    fit: choice(aligned, 1 - aligned, 0),
    promise: { type: "bool", probability: overpromise },
    coverage: {
      type: "choice",
      choice: "complete",
      probabilities: { missing: omission, detail: 0, complete: 1 - omission, extra: 0 },
    },
  };
}

test("strip only the document title and final bibliography, not embedded examples", () => {
  const frontmatter = { name: "a", description: "desc a" };
  const body = "# Title\n\nGuide.\n\n```md\n# Example\n```\n\nReferences: Author, Title.";
  assert.equal(skill("a", { frontmatter, body }).body, "Guide.\n\n```md\n# Example\n```");
  assert.throws(() => skill("b", { frontmatter, body }));
  assert.throws(() => skill("a", { frontmatter, body: "# Title" }));
});

test("fit pairs each body with its own description and accepts equality on all gates", async () => {
  const report = await evaluate(skills, fitLint, async (body, descriptions, questions) => {
    assert.deepEqual(descriptions, [body.replace("body", "desc")]);
    assert.deepEqual(Object.keys(questions), ["fit", "promise", "coverage"]);
    return [scores(0.98, 0.10, 0.10)];
  });
  assert.equal(report.total, 3);
  assert.equal(report.failed, 0);
});

test("fit checks raw probabilities independently and reports all failed gates", async () => {
  for (const [values, expected] of [
    [[0.97999, 0, 0], ["aligned < 98%"]],
    [[1, 0.10001, 0], ["overpromise > 10%"]],
    [[1, 0, 0.10001], ["omission > 10%"]],
    [[0.9, 0.2, 0.2], ["aligned < 98%", "overpromise > 10%", "omission > 10%"]],
  ]) {
    const report = await evaluate([skills[0]], fitLint, async () => [scores(...values)]);
    assert.equal(report.failed, 1);
    assert.deepEqual(report.rows[0].failures, expected);
  }
});

test("omission is P(missing), not uncertainty, omitted detail or an extra promise", async () => {
  for (const label of ["detail", "complete", "extra"]) {
    const result = scores(1, label === "extra" ? 0.9 : 0, 0.04);
    result.coverage.choice = label;
    result.coverage.probabilities = { missing: 0.04, detail: 0.2, complete: 0.2, extra: 0.2, [label]: 0.56 };
    const report = await evaluate([skills[0]], fitLint, async () => [result]);
    assert.equal(report.rows[0].omission, 0.04);
    assert.deepEqual(report.rows[0].failures, label === "extra" ? ["overpromise > 10%"] : []);
  }
});

test("legacy coverage answers and incomplete choice distributions are inconclusive", async () => {
  for (const coverage of [
    { type: "bool", probability: 0 },
    { type: "choice", probabilities: { detail: 0, complete: 1, extra: 0 } },
    { type: "choice", probabilities: { missing: 0, complete: 1 } },
    { type: "choice", probabilities: { missing: 0, detail: 0, complete: 0, extra: 0 } },
  ]) {
    await assert.rejects(evaluate([skills[0]], fitLint, async () => [{ ...scores(1, 0, 0), coverage }]), /a:/);
  }
});

test("mismatch checks both directions, excludes self and fails a tied top even below 50%", async () => {
  const report = await evaluate(skills, mismatchLint, async (body, descriptions, questions) => {
    assert.deepEqual(Object.keys(questions), ["fit"]);
    return descriptions.map(description => {
      const pair = body.at(-1) + description.at(-1);
      const fit = pair === "ab" ? choice(0.40, 0.40, 0.20)
        : pair === "bc" ? choice(0.42, 0.30, 0.28) : choice(0.40, 0.19, 0.41);
      return { fit: { ...fit, choice: "partial" } };
    });
  });
  assert.equal(report.total, 6);
  const pair = row => row.body + row.description;
  assert.deepEqual(report.rows.map(pair).sort(), ["ab", "ac", "ba", "bc", "ca", "cb"]);
  assert.deepEqual(report.rows.filter(r => r.failures.length).map(pair), ["ab", "bc"]);
  assert.equal(report.failed, 2);
});

test("missing, malformed and failed evaluations do not count as a pass or lint violation", async () => {
  for (const result of [[], [{}], [{ fit: choice(1, 0, 0) }], [scores(NaN, 0, 0)],
    [scores(1, -0.1, 0)], [scores(1, 0, 1.01)], [scores(1, null, 0)]]) {
    await assert.rejects(evaluate(skills, fitLint, async () => result), /a:/);
  }
  await assert.rejects(evaluate(skills, mismatchLint, async () => { throw new Error("offline"); }), /a: offline/);
  await assert.rejects(evaluate([], fitLint, async () => []));
  await assert.rejects(evaluate([skills[0]], mismatchLint, async () => []));
});

test("both CLIs reject invalid arguments before loading Pi or sending data", () => {
  for (const name of ["fit", "mismatch"]) {
    const path = fileURLToPath(new URL(`./lint-${name}.mjs`, import.meta.url));
    const run = spawnSync(process.execPath, [path, "--invalid"], { encoding: "utf8", env: {} });
    assert.equal(run.status, 2);
    assert.ok(run.stderr.includes(`Usage: node script/skill/lint-${name}.mjs [--json]`));
  }
});
