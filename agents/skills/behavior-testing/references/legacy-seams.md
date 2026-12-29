# Isolating legacy code and characterization tests

Guidance for poorly tested or tightly coupled code in [behavior testing](../SKILL.md).

## Pinch-point seams

- Before editing poorly tested legacy code, trace its callers and data flow (an effect sketch) to pick a narrow pinch-point entry that covers the affected paths.
- Introduce a seam only to isolate slow, non-deterministic, or external dependencies, or to observe unreturned external effects.
- Prefer plain data inputs or signature-preserving parameter/interface seams over import monkey-patching, global test setters, or subclass overrides of internal methods.

## Characterization tests

- Pin untouched legacy paths with characterization tests that assert actual observed behavior—including quirks callers may rely on—rather than assumed behavior.
- If characterization exposes a suspected defect outside task scope, preserve the current behavior during refactoring and flag the ambiguity explicitly.

## Configuration and CLI entry points

- After editing a routing, lint, or CLI configuration file, run the tool's real validation or dry-run command against representative inputs inside an isolated temporary `HOME` and XDG directory rather than relying on syntax inspection alone.
