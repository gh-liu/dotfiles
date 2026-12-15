import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { Type } from "typebox";
import { defineTool, getAgentDir } from "@earendil-works/pi-coding-agent";
import { bounded, MAX_ERROR_BODY_BYTES } from "../core/bounds.ts";
import { resolveRoleConfig } from "../core/role-settings.ts";
import { failureResult, runChildSession } from "../core/session-runner.ts";
import { createRenderCall, renderResult } from "../ui/renderer.ts";
import { buildSubagentSpec } from "./subagent.ts";

const readmePath = fileURLToPath(new URL("../README.md", import.meta.url));
const instructions = `You are Scout. Gather verifiable facts from local files, not recommendations or final judgments. Search first, then read relevant sections. Return concise findings with file:line references and note any gaps or conflicting evidence. Leave diagnosis and design decisions to the parent.`;

export const scout = defineTool({
  name: "scout",
  label: "Scout",
  description: `Gather facts across local files with a lightweight read-only agent (no shell, MCP, edits, or parent history). Use for code mapping, tracing references, or extracting log/doc evidence, rather than trivial lookups, diagnosis (subagent), or judgment (oracle). Read the Scout section of ${readmePath} before first use for boundaries, sessions, and settings.`,
  promptSnippet: "Gather concise, cited facts across local files with a lightweight read-only agent.",
  exposure: "model-only",
  executionMode: "parallel",
  parameters: Type.Object({
    description: Type.String({ minLength: 1, maxLength: 160, description: "Short task title for the UI." }),
    task: Type.String({ minLength: 1, description: "Self-contained factual question, search scope, and evidence needed." }),
  }),
  async execute(_id, { description, task }, signal, onUpdate, ctx) {
    const meta = { startedAt: Date.now(), writeBoundary: "strict-readonly", uiBadge: "Read-only" } as const;
    if (signal?.aborted) return failureResult("cancelled", "Scout cancelled.", ctx, meta);
    const agentDir = getAgentDir();
    let config;
    try {
      config = resolveRoleConfig("scout", ctx.cwd, agentDir, ctx.isProjectTrusted());
      if (!config.model) throw new Error("Missing scout.model in settings.json.");
    } catch (error) {
      const message = bounded(error instanceof Error ? error.message : String(error), MAX_ERROR_BODY_BYTES);
      return failureResult("error", `Scout failed: ${message}`, ctx, meta);
    }
    const spec = buildSubagentSpec({ description, task, readOnly: true }, agentDir);
    return runChildSession({
      ...spec,
      label: "Scout",
      sessionNamePrefix: "Scout",
      sessionDir: join(agentDir, "sessions", "scout"),
      systemPrompt: `${spec.systemPrompt}\n\n${instructions}`,
    }, { description, task, model: config.model, thinking: config.thinkingLevel ?? "low" }, signal, onUpdate, ctx);
  },
  renderCall: createRenderCall("scout"),
  renderResult,
});
