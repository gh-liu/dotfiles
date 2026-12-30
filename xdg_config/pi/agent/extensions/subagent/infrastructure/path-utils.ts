import { realpathSync, statSync } from "node:fs";
import { isAbsolute, relative, resolve } from "node:path";

export function canonicalPath(dir: string): string {
  try {
    return realpathSync(dir);
  } catch {
    return resolve(dir);
  }
}

export function comparePaths(base: string, target: string): { same: boolean; within: boolean } {
  const rel = relative(canonicalPath(base), canonicalPath(target));
  if (!rel) return { same: true, within: false };
  return { same: false, within: !isAbsolute(rel) && !/^\.\.(?:[\\/]|$)/.test(rel) };
}

export function resolveTargetCwd(parentCwd: string, requested?: string, label = "Subagent"): string {
  if (requested === undefined) return parentCwd;
  const raw = requested.trim();
  if (!raw) throw new Error(`${label} cwd must not be empty.`);
  const target = resolve(parentCwd, raw);
  let stats;
  try {
    stats = statSync(target);
  } catch {
    throw new Error(`${label} cwd does not exist: ${target}`);
  }
  if (!stats.isDirectory()) throw new Error(`${label} cwd is not a directory: ${target}`);
  return target;
}
