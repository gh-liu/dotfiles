import { fileURLToPath } from "node:url";
import { defineTool, getAgentDir } from "@earendil-works/pi-coding-agent";
import { resolveRoleConfig } from "../core/role-settings.ts";
import { failureResult, runChildSession } from "../core/session-runner.ts";
import type { Result, RunnerContext, SubagentParams } from "../types.ts";
import { createRenderCall, renderResult } from "../ui/renderer.ts";
import { buildSubagentSpec, delegationParameters } from "./subagent.ts";

const readmePath = fileURLToPath(new URL("../README.md", import.meta.url));
const workerInstructions = `You are Worker. Deliver the agreed outcome and verify it against the acceptance checks. Never bypass approvals. If a design decision, missing authorization, or a scope change is required, stop and report the blocker to the parent rather than deciding it yourself. For implementation tasks, identify changed files, checks run and their results, and any unverified work.`;

async function runWorker(
  params: SubagentParams,
  signal: AbortSignal | undefined,
  onUpdate: ((result: Result) => void) | undefined,
  ctx: RunnerContext,
): Promise<Result> {
  const agentDir = getAgentDir();
  const base = buildSubagentSpec(params, agentDir);
  const spec = {
    ...base,
    label: "Worker",
    sessionNamePrefix: "Worker",
    systemPrompt: `${base.systemPrompt}\n\n${workerInstructions}`,
  };
  if (signal?.aborted) return failureResult("cancelled", "Worker cancelled.", ctx, spec);
  let config;
  try {
    config = resolveRoleConfig("worker", ctx.cwd, agentDir, ctx.isProjectTrusted());
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return failureResult("error", `Worker failed: ${message}`, ctx, spec);
  }
  const request = {
    ...params,
    model: params.model ?? config.model,
    thinking: params.thinking ?? config.thinkingLevel,
  };
  return runChildSession(spec, request, signal, onUpdate, ctx);
}

export const worker = defineTool({
  name: "worker",
  label: "Worker",
  description: `Delegate a self-contained task to an isolated agent (no parent history, edits persist on cancellation, never bypass user approvals). Use for approved implementation and verification. Model and thinking default to worker settings, then the parent. Before first use, read the Delegation and Worker sections of ${readmePath}.`,
  promptSnippet: "Delegate approved implementation and verification to an isolated agent for a verified outcome and a report of any blockers.",
  exposure: "model-only",
  executionMode: "parallel",
  parameters: delegationParameters,
  execute: (_id, params, signal, onUpdate, ctx) => runWorker(params, signal, onUpdate, ctx),
  renderCall: createRenderCall("worker"),
  renderResult,
});
