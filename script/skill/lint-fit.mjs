import { distribution, fit, main, probability } from "./lint.mjs";

const coverage = {
  type: "choice",
  instructions: "Compare the user-facing tasks in the body with the description. What kind of gap, if any, is there?",
  criteria: {
    missing: "A distinct goal a user might request on its own is taught in the body but not advertised, explicitly or implicitly.",
    detail: "The scope matches. Some methods, substeps, examples, or quality checks are not listed.",
    complete: "The description explicitly names all of the primary tasks.",
    extra: "The description covers the main tasks and also advertises extra work the body does not support.",
  },
};

export const fitLint = {
  name: "fit",
  cross: false,
  questions: {
    fit,
    promise: {
      type: "noul",
      instructions: "Does the description advertise a significant task that the body does not teach or support?",
      criteria: {
        true_description: "At least one positive trigger promises a distinct kind of work unsupported by the body.",
        false_description: "Each positive trigger is supported by the guidance, including ordinary applications of it. Negative exclusions are not promises.",
      },
    },
    coverage,
  },
  check({ aligned }, answers) {
    if (answers.promise?.type !== "noul") throw new Error("Expected a risk probability");
    const overpromise = probability(answers.promise.noul);
    const omission = distribution(coverage, answers.coverage).missing;
    const failures = [];
    if (aligned < 0.95) failures.push("aligned < 95%");
    if (overpromise > 0.10) failures.push("overpromise > 10%");
    if (omission > 0.10) failures.push("omission > 10%");
    return { aligned, overpromise, omission, failures };
  },
};

await main(import.meta.url, fitLint);
