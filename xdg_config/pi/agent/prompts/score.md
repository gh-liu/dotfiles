---
description: Assess supplied options without edits and recommend only when the evidence supports a stable choice
argument-hint: "[candidate options]"
---

Score and compare: ${@:-the candidate options under discussion for the latest requirement or problem in the current session}

Strategy:
- If no candidate options were supplied, ask for them and stop.
- Check supplied options against current requirements and hard constraints first, then compare eligible options using explicit criteria, comparable evidence, and stability checks.

Output:
- Show eligibility, comparable evidence and scores, sensitivity or switching conditions, and any stable recommendation or reason to withhold it.

Boundary: Read-only. Assess only supplied options, recommend only a stable unique leader, leave the final decision to the user, and never send private evidence externally without authorization.
