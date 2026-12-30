import { join } from "node:path";
import { createCodemodeExtension, getAgentDir } from "@earendil-works/pi-coding-agent";
import { MAX_HANDOFF_BYTES } from "./bounds.ts";
import type { ChildAgentSpec, SubagentParams } from "./types.ts";

export const WRITE_TOOLS = ["read", "write", "edit", "bash", "codemode"];
export const READ_ONLY_TOOLS = ["read", "grep", "find", "ls", "codemode"];
export const ADVISORY_READ_ONLY_TOOLS = [...READ_ONLY_TOOLS, "bash"];
export const EXCLUDED_TOOLS = ["subagent", "oracle", "scout"];

export function handoffPrompt(readOnly: boolean): string {
  const intro = readOnly
    ? "You are a strict-readonly child agent. Complete only the assigned task in the working directory without modifying files or running shell commands. You cannot see the parent conversation. Unless the task explicitly names a session file to inspect, do not search for or read parent or agent session transcripts. Follow applicable project guidance and skills, but do not delegate or launch other agents. This is context isolation, not an OS sandbox."
    : "You are a child agent. Complete only the assigned task in the working directory. You cannot see the parent conversation. Do not search for or read parent or agent session transcripts unless the task explicitly names a session file to inspect. Follow applicable project guidance and skills, but do not delegate or launch other agents. Execute only work already authorized by the parent brief; parent permission hooks are not inherited, and this is not an OS sandbox. If a requested operation needs additional approval, is destructive, has an unresolved requirement ambiguity, or causes an external side effect outside the brief, stop immediately and report what you completed, the exact blocker, and the decision needed so the parent can ask the user and resume you. Do not make unrelated changes or revert other people's work.";
  const tools = readOnly
    ? "You have only read, grep, find, ls, and codemode tools. Prefer a single codemode script when batching multiple reads or searches. Parent extensions, MCP tools, write/edit/bash tools, and extension-registered dynamic providers (such as classifier or image models not in static config) are unavailable even if mentioned in inherited guidance or skills."
    : "You have only read, write, edit, bash, and codemode tools. Prefer a single codemode script when batching multiple reads, searches, or tool calls. Parent extensions, MCP tools, and extension-registered dynamic providers (such as classifier or image models not in static config) are unavailable even if mentioned in inherited guidance or skills.";
  return `${intro}

${tools}

Follow the deliverable and output format specified in the task. If it requests strict output such as JSON, return only that output: no Markdown fences, preamble, extra sections or trailing commentary. Do not impose a compact/continuation template unless requested.

When no output format is specified, return a concise, outcome-first handoff: give the direct answer or achieved outcome, then only the evidence, validation results, uncertainties, blockers and genuine remaining work needed by the parent. Use headings only when helpful; omit empty sections and do not repeat the task. Preserve relevant exact file paths, symbols and important errors. Distinguish verified facts from inference and unverified claims.

Always keep the final response under ${MAX_HANDOFF_BYTES} UTF-8 bytes, ideally under 1200 words or 6000 characters. Do not return raw thinking, transcripts or long command output. Do not report runtime thinking-level adjustments; the tool records them separately.`;
}

export function buildSubagentSpecFromBoundary(
  writeBoundary: "writable" | "strict-readonly",
  promptText: string,
  agentDir = getAgentDir(),
): ChildAgentSpec {
  const readOnly = writeBoundary === "strict-readonly";
  return {
    role: "subagent",
    label: "Subagent",
    writeBoundary,
    ...(readOnly ? { uiBadge: "Read-only" } : {}),
    tools: readOnly ? READ_ONLY_TOOLS : WRITE_TOOLS,
    excludeTools: EXCLUDED_TOOLS,
    systemPrompt: handoffPrompt(readOnly),
    extensionFactories: [createCodemodeExtension()],
    bindExtensions: false,
    sessionDir: join(agentDir, "sessions", "subagents"),
    sessionNamePrefix: "Subagent",
    promptText,
    resumable: true,
  };
}

export function buildSubagentSpec(params: SubagentParams, agentDir = getAgentDir()): ChildAgentSpec {
  const writeBoundary = params.readOnly === true ? "strict-readonly" : "writable";
  return buildSubagentSpecFromBoundary(writeBoundary, params.task, agentDir);
}
