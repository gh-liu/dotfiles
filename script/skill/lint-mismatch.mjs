import { fit, main } from "./lint.mjs";

export const mismatchLint = {
  name: "mismatch",
  cross: true,
  questions: { fit },
  check({ aligned, partial, unrelated }) {
    // The winning label can hide a tie. Compare the returned probabilities directly.
    const failures = aligned >= Math.max(partial, unrelated) ? ["aligned is highest or tied"] : [];
    return { aligned, partial, unrelated, failures };
  },
};

await main(import.meta.url, mismatchLint);
