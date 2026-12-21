import { readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { canonicalPath, comparePaths } from "./environment.ts";

export interface WorktreeScope {
  kind: "git" | "dir";
  root: string;
}

interface ActiveWritableLock {
  scope: WorktreeScope;
  targetCwd: string;
  description: string;
}

const activeWritableLocks = new Map<symbol, ActiveWritableLock>();

function isGitWorktreeMarker(gitPath: string): boolean {
  let stats;
  try {
    stats = statSync(gitPath);
  } catch {
    return false;
  }
  if (stats.isDirectory()) return true;
  if (!stats.isFile()) return false;
  try {
    const head = readFileSync(gitPath, "utf8").slice(0, 512).trimStart();
    return /^gitdir:\s+\S+/i.test(head);
  } catch {
    return false;
  }
}

export function resolveWorktreeScope(targetCwd: string): WorktreeScope {
  const canonicalTarget = canonicalPath(targetCwd);
  let current = canonicalTarget;
  while (true) {
    if (isGitWorktreeMarker(join(current, ".git"))) {
      return { kind: "git", root: current };
    }
    const parent = dirname(current);
    if (parent === current) break;
    current = parent;
  }
  return { kind: "dir", root: canonicalTarget };
}

export function scopesConflict(a: WorktreeScope, b: WorktreeScope): boolean {
  if (a.kind === "git" && b.kind === "git") {
    return comparePaths(a.root, b.root).same;
  }
  const forward = comparePaths(a.root, b.root);
  if (forward.same || forward.within) return true;
  return comparePaths(b.root, a.root).within;
}

export function acquireWritableWorktreeLock(targetCwd: string, description: string): () => void {
  const resolvedCwd = canonicalPath(targetCwd);
  const scope = resolveWorktreeScope(resolvedCwd);
  for (const active of activeWritableLocks.values()) {
    if (scopesConflict(scope, active.scope)) {
      const noun = scope.kind === "git" && active.scope.kind === "git" ? "git worktree" : "working directory";
      throw new Error(
        `Concurrent writable subagent calls cannot share ${noun} (${scope.root}); "${active.description}" is already running in ${active.targetCwd}. Pass a separate git worktree cwd or set readOnly: true.`,
      );
    }
  }
  const token = Symbol(description);
  activeWritableLocks.set(token, { scope, targetCwd: resolvedCwd, description });
  let released = false;
  return () => {
    if (released) return;
    released = true;
    activeWritableLocks.delete(token);
  };
}
