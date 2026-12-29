import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { Type } from "typebox";
import { StringEnum } from "@earendil-works/pi-ai";
import { createCodemodeExtension, defineTool, getAgentDir } from "@earendil-works/pi-coding-agent";
import { MAX_HANDOFF_BYTES } from "../core/bounds.ts";
import { resolveRoleConfig } from "../core/role-settings.ts";
import { failureResult, runChildSession } from "../core/session-runner.ts";
import {
  THINKING_LEVELS,
  type ChildAgentSpec,
  type Result,
  type RunnerContext,
  type SubagentParams,
  type Thinking,
} from "../types.ts";
import { renderCall, renderResult } from "../ui/renderer.ts";

export const WRITE_TOOLS = ["read", "write", "edit", "bash", "codemode"];
export const READ_ONLY_TOOLS = ["read", "grep", "find", "ls", "codemode"];
export const ADVISORY_READ_ONLY_TOOLS = [...READ_ONLY_TOOLS, "bash"];
export const EXCLUDED_TOOLS = ["subagent", "oracle", "scout"];

const readmePath = fileURLToPath(new URL("../README.md", import.meta.url));

export function handoffPrompt(readOnly: boolean): string {
  const intro = readOnly
    ? "You are a fresh, one-shot strict-readonly child agent. Complete only the assigned task in the working directory without modifying files or running shell commands. You cannot see the parent conversation. Unless the task explicitly names a session file to inspect, do not search for or read parent or agent session transcripts. Follow applicable project guidance and skills, but do not delegate or launch other agents. This is context isolation, not an OS sandbox."
    : "You are a fresh, one-shot child agent. Complete only the assigned task in the working directory. You cannot see the parent conversation. Do not search for or read parent or agent session transcripts unless the task explicitly names a session file to inspect. Follow applicable project guidance and skills, but do not delegate or launch other agents. Execute only work already authorized by the parent brief; parent permission hooks are not inherited, and this is not an OS sandbox. If a requested operation needs additional approval, is destructive, or causes an external side effect outside the brief, stop and report the blocker instead of proceeding. Do not make unrelated changes or revert other people's work.";
  const tools = readOnly
    ? "You have only read, grep, find, ls, and codemode tools. Prefer a single codemode script when batching multiple reads or searches. Parent extensions, MCP tools, write/edit/bash tools, and extension-registered dynamic providers (such as classifier or image models not in static config) are unavailable even if mentioned in inherited guidance or skills."
    : "You have only read, write, edit, bash, and codemode tools. Prefer a single codemode script when batching multiple reads, searches, or tool calls. Parent extensions, MCP tools, and extension-registered dynamic providers (such as classifier or image models not in static config) are unavailable even if mentioned in inherited guidance or skills.";
  return `${intro}

${tools}

Follow the deliverable and output format specified in the task. If it requests strict output such as JSON, return only that output: no Markdown fences, preamble, extra sections or trailing commentary. Do not impose a compact/continuation template unless requested.

When no output format is specified, return a concise, outcome-first handoff: give the direct answer or achieved outcome, then only the evidence, validation results, uncertainties, blockers and genuine remaining work needed by the parent. Use headings only when helpful; omit empty sections and do not repeat the task. Preserve relevant exact file paths, symbols and important errors. Distinguish verified facts from inference and unverified claims.

Always keep the final response under ${MAX_HANDOFF_BYTES} UTF-8 bytes, ideally under 1200 words or 6000 characters. Do not return raw thinking, transcripts or long command output. Do not report runtime thinking-level adjustments; the tool records them separately.`;
}

export function buildSubagentSpec(params: SubagentParams, agentDir = getAgentDir()): ChildAgentSpec {
  const readOnly = params.readOnly === true;
  return {
    label: "Subagent",
    writeBoundary: readOnly ? "strict-readonly" : "writable",
    ...(readOnly ? { uiBadge: "Read-only" } : {}),
    tools: readOnly ? READ_ONLY_TOOLS : WRITE_TOOLS,
    excludeTools: EXCLUDED_TOOLS,
    systemPrompt: handoffPrompt(readOnly),
    extensionFactories: [createCodemodeExtension()],
    bindExtensions: false,
    sessionDir: join(agentDir, "sessions", "subagents"),
    sessionNamePrefix: "Subagent",
    promptText: params.task,
  };
}

export function runSubagent(
  params: SubagentParams,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: RunnerContext,
): Promise<Result> {
  const startedAt = Date.now();
  const writeBoundary = params.readOnly === true ? "strict-readonly" : "writable";
  const uiBadge = params.readOnly === true ? "Read-only" : undefined;
  if (signal?.aborted) {
    return Promise.resolve(failureResult("cancelled", "Subagent cancelled.", ctx, {
      startedAt,
      writeBoundary,
      uiBadge,
    }));
  }

  try {
    const config = resolveRoleConfig("subagent", ctx.cwd, getAgentDir(), ctx.isProjectTrusted());
    const request = {
      ...params,
      model: params.model ?? config.model,
      thinking: params.thinking ?? config.thinkingLevel,
    };
    return runChildSession(buildSubagentSpec(request), request, signal, onUpdate, ctx);
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return Promise.resolve(failureResult("error", `Subagent failed: ${message}`, ctx, {
      startedAt,
      writeBoundary,
      uiBadge,
    }));
  }
}

export const delegationParameters = Type.Object({
  description: Type.String({ minLength: 1, maxLength: 160, description: "Short task title for the UI." }),
  task: Type.String({
    minLength: 1,
    description:
      "Self-contained brief: goal, references (file paths/lines over pasted blocks), scope/non-goals, write boundaries, user constraints/approvals, acceptance checks and deliverable format.",
  }),
  model: Type.Optional(
    Type.String({
      minLength: 3,
      description: "Override with a configured provider/model-id; unknown models fail without fallback.",
    }),
  ),
  thinking: Type.Optional(
    Type.Unsafe<Thinking>(
      StringEnum(THINKING_LEVELS, {
        description:
          "Override for a clear task-specific benefit; user instructions win. Unsupported levels may be clamped.",
      }),
    ),
  ),
  readOnly: Type.Optional(
    Type.Boolean({
      description: "Restrict child to read, grep, find, ls, and codemode (no write, edit, or bash). Defaults to false.",
    }),
  ),
  cwd: Type.Optional(
    Type.String({
      minLength: 1,
      description:
        "Working directory for the child (absolute or relative to parent cwd), e.g. a git worktree. Defaults to parent cwd.",
    }),
  ),
});

export const subagent = defineTool({
  name: "subagent",
  label: "Subagent",
  description: `Delegate one bounded task to a fresh Pi session with isolated context, not an OS sandbox. Use for independent work, fresh-context execution, or strict read-only analysis; edits may persist after cancellation. Parent permission hooks are not inherited; delegate only authorized work. Parallel writable children require separate git worktree cwd values. Reference: ${readmePath}.`,
  promptSnippet: "Delegate bounded work to a fresh Pi session with explicit read-only or writable boundaries.",
  promptGuidelines: [
    "Use subagent for independent tasks, long or noisy build/test/debug loops, fresh-context implementation, or strict read-only analysis when the result is more useful than inline work.",
    "Use subagent with separate git worktree cwd values for parallel writable calls; read-only calls may share the parent directory.",
    "Use subagent for execution or runtime diagnosis loops; prefer scout for factual exploration and oracle for neutral review of high-impact work or unresolved technical trade-offs.",
  ],
  exposure: "model-only",
  executionMode: "parallel",
  parameters: delegationParameters,
  execute: (_id, params, signal, onUpdate, ctx) => runSubagent(params, signal, onUpdate, ctx),
  renderCall,
  renderResult,
});
