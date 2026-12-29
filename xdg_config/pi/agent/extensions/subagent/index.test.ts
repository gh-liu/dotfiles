import type { ServerResponse } from "node:http";
import { mkdtemp, mkdir, writeFile, readFile, rm, access } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import {
  createAgentSession, DefaultResourceLoader, initTheme, ModelRuntime, ProjectTrustStore, SessionManager, SettingsManager,
  type ExtensionToolContext,
} from "@earendil-works/pi-coding-agent";
import { scout, subagent } from "./index.ts";
import { renderResult } from "./ui/renderer.ts";
import { bounded, formatBoundedError } from "./core/bounds.ts";
import { sessionUsage } from "./core/telemetry.ts";
import type { Details, Result } from "./types.ts";
import {
  answer, createFixtureServer, startFixtureServer, stopFixtureServer, tool, type FixtureResponder,
} from "./test-helpers.ts";

let root: string;
let agentDir: string;
let requests: any[];
let respond: FixtureResponder;
const server = createFixtureServer((body, response) => {
  requests.push(body);
  respond(body, response);
});

beforeEach(async () => {
  root = await mkdtemp(join(tmpdir(), "pi-subagent-"));
  agentDir = join(root, "agent");
  await mkdir(agentDir);
  vi.stubEnv("PI_CODING_AGENT_DIR", agentDir);
  vi.stubEnv("PI_OFFLINE", "1");
  requests = [];
  const port = await startFixtureServer(server);
  await writeFile(join(agentDir, "models.json"), JSON.stringify({ providers: { fixture: {
    api: "openai-completions", baseUrl: `http://127.0.0.1:${port}/v1`, apiKey: "fixture-key",
    models: [{ id: "test", contextWindow: 128000, maxTokens: 4096 }],
  } } }));
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ retry: { enabled: false } }));
});

afterEach(async () => {
  await stopFixtureServer(server);
  vi.unstubAllEnvs();
  await rm(root, { recursive: true, force: true });
});

async function context() {
  const runtime = await ModelRuntime.create({ modelsPath: join(agentDir, "models.json"), authPath: join(agentDir, "auth.json") });
  return { cwd: root, model: runtime.getModel("fixture", "test")!, thinkingLevel: "off", isProjectTrusted: () => false } as ExtensionToolContext;
}

test("expanded subagent output renders Mermaid diagrams", () => {
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text } as any;
  const result = {
    content: [{ type: "text", text: "```mermaid\\nflowchart TD\\n  A[Start] --> B[End]\\n```" }],
    details: { entries: [] },
  } as any;
  const rendered = renderResult(result, { expanded: true, isPartial: false }, theme, { isError: false } as any)
    .render(120).join("\\n");
  expect(rendered).not.toContain("```mermaid");
  expect(rendered).toContain("Start");
  expect(rendered).toContain("End");
});

test("usage aggregates persisted entries including retries, tool results and compactions without counting summaries twice", () => {
  const usage = { input: 10, output: 5, cacheRead: 2, cacheWrite: 3, cacheWrite1h: 1, reasoning: 4,
    totalTokens: 20, cost: { input: 1, output: 2, cacheRead: 3, cacheWrite: 4, total: 10 } };
  const entries = [
    { type: "message", message: { role: "assistant", stopReason: "error", usage } },
    { type: "message", message: { role: "assistant", stopReason: "stop", usage } },
    { type: "message", message: { role: "toolResult", usage } },
    { type: "compaction", usage }, { type: "branch_summary", usage }, { type: "usage", usage },
    { type: "message", message: { role: "compactionSummary", usage } },
  ] as any;
  expect(sessionUsage(entries)).toEqual({ input: 60, output: 30, cacheRead: 12, cacheWrite: 18,
    cacheWrite1h: 6, reasoning: 24, totalTokens: 120,
    cost: { input: 6, output: 12, cacheRead: 18, cacheWrite: 24, total: 60 } });
  expect(sessionUsage([])).toBeUndefined();
  expect(usage.input).toBe(10);
});

test.each(["stop", "length"])("real child usage is returned on %s", async (stop) => {
  respond = (_body, response) => answer(response, { content: "Child answer" }, stop,
    { prompt_tokens: 100, completion_tokens: 25, total_tokens: 125, prompt_tokens_details: { cached_tokens: 20 }, completion_tokens_details: { reasoning_tokens: 7 } });
  const result = await subagent.execute("usage", { description: "Usage", task: "Answer" }, undefined, undefined, await context());
  expect(result.isError).toBe(stop !== "stop");
  expect(result.usage).toMatchObject({ input: 80, output: 25, cacheRead: 20, totalTokens: 125, reasoning: 7 });
  expect(result.details.entries).toEqual([]);
});

test("streamed thinking entry records reasoning tokens from message_end usage", async () => {
  respond = (_body, response) => answer(
    response,
    [{ reasoning_content: "Inspecting code" }, { content: "Done" }],
    "stop",
    {
      prompt_tokens: 1200,
      completion_tokens: 5100,
      total_tokens: 6300,
      completion_tokens_details: { reasoning_tokens: 2400 },
    },
  );
  const result = await subagent.execute("thinking-tokens", { description: "Think", task: "Inspect" }, undefined, undefined, await context());
  expect(result.isError).toBe(false);
  expect(result.details.entries).toHaveLength(1);
  expect(result.details.entries[0]).toMatchObject({ kind: "thinking", text: "Inspecting code", status: "ok", tokens: 2400 });

  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text } as any;
  const expanded = renderResult(result, { expanded: true, isPartial: false }, theme, { isError: false } as any).render(120).join("\n");
  expect(expanded).toMatch(/✓ Thought \(2\.4k tok\) .+/);
  expect(expanded).toContain("↑1.2k ↓5.1k (2.4k thinking)");
});

test("retry after a provider failure reports the recorded usage once", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ retry: { enabled: true, maxRetries: 1, baseDelayMs: 1, provider: { maxRetries: 0 } } }));
  respond = (_body, response) => {
    if (requests.length === 1) {
      response.writeHead(429, { "content-type": "application/json" });
      response.end(JSON.stringify({ error: { message: "rate limit" } }));
    } else answer(response, { content: "Recovered" }, "stop", { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 });
  };
  const result = await subagent.execute("retry", { description: "Retry", task: "Answer" }, undefined, undefined, await context());
  expect(requests).toHaveLength(2);
  expect(result.isError).toBe(false);
  expect(result.usage).toMatchObject({ input: 10, output: 5, totalTokens: 15 });
});

test("real parent/child sessions isolate tool output, preserve guidance and return only the handoff", async () => {
  await writeFile(join(root, "fixture.txt"), "CHILD_TOOL_OUTPUT_SENTINEL");
  await writeFile(join(agentDir, "APPEND_SYSTEM.md"), "GLOBAL_APPEND_SENTINEL");
  await mkdir(join(root, ".pi"));
  await writeFile(join(root, ".pi", "APPEND_SYSTEM.md"), "UNTRUSTED_APPEND_SENTINEL");
  await mkdir(join(agentDir, "extensions"));
  await writeFile(join(agentDir, "extensions", "must-not-load.ts"), `throw new Error("PARENT_EXTENSION_LOADED");`);
  const handoff = "## Goal\nOutcome: Verified the fixture.\n## Progress\n### Done\n- [x] Read fixture.txt.\n## Critical Context\nThe fixture is valid.";
  respond = (body, response) => {
    const parent = JSON.stringify(body.messages).includes("PARENT_PRIVATE_SENTINEL");
    if (parent) {
      if (body.messages.some((message: any) => message.role === "tool")) answer(response, { content: "Parent received the handoff." });
      else tool(response, "subagent", { description: "Inspect fixture", task: "CHILD_TASK: inspect fixture.txt" });
    } else if (body.messages.some((message: any) => message.role === "tool")) answer(response, { content: handoff }, "stop", { prompt_tokens: 50, completion_tokens: 10, total_tokens: 60 });
    else tool(response, "codemode", { code: `
      const names = ALL_TOOLS.map(tool => tool.name).sort();
      if (JSON.stringify(names) !== JSON.stringify(["bash", "edit", "read", "write"])) {
        throw new Error("Unexpected child tools: " + JSON.stringify(names));
      }
      text(await tools.read({ path: "fixture.txt" }));
    ` }, { prompt_tokens: 100, completion_tokens: 20, total_tokens: 120 });
  };
  const ctx = await context();
  const settings = SettingsManager.create(root, agentDir, { projectTrusted: false });
  const loader = new DefaultResourceLoader({ cwd: root, agentDir, settingsManager: settings, noExtensions: true, noSkills: true });
  await loader.reload();
  const { session } = await createAgentSession({ cwd: root, agentDir, model: ctx.model,
    settingsManager: settings, resourceLoader: loader, sessionManager: SessionManager.inMemory(root),
    tools: ["subagent"], customTools: [subagent], thinkingLevel: "off" });
  try {
    await session.prompt("PARENT_PRIVATE_SENTINEL");
    const result = session.messages.find((message) => message.role === "toolResult") as any;
    expect(result.content).toEqual([{ type: "text", text: handoff }]);
    expect(result.details.status).toBe("ok");
    expect(result.usage).toMatchObject({ input: 150, output: 30, totalTokens: 180 });
    expect(session.getSessionStats().tokens).toMatchObject({ input: 150, output: 30, total: 180 });
    expect(result.details.entries).toContainEqual(expect.objectContaining({ kind: "tool", name: "codemode", status: "ok" }));
    const childRecord = await readFile(result.details.sessionFile, "utf8");
    expect(childRecord).toContain("CHILD_TOOL_OUTPUT_SENTINEL");
    expect(childRecord).not.toContain("PARENT_PRIVATE_SENTINEL");
    const parentNext = requests.at(-1);
    expect(JSON.stringify(parentNext)).not.toContain("CHILD_TOOL_OUTPUT_SENTINEL");
    expect(JSON.stringify(parentNext)).not.toContain("startedAt");
    expect(JSON.stringify(parentNext)).toContain(handoff.replace(/\n/g, "\\n"));
    const parentFirst = requests[0];
    const parentSystem = parentFirst.messages.find((message: any) => message.role === "system")?.content ?? "";
    expect(parentSystem).toContain(subagent.promptGuidelines![0]);
    const childFirst = requests.find((body) => !JSON.stringify(body).includes("PARENT_PRIVATE_SENTINEL"));
    const childSystem = childFirst.messages.find((message: any) => message.role === "system")?.content ?? "";
    expect(childSystem).not.toContain(subagent.promptGuidelines![0]);
    expect(childFirst.tools.map((entry: any) => entry.function.name).sort()).toEqual(["bash", "codemode", "edit", "read", "write"]);
    expect(JSON.stringify(childFirst)).toContain("GLOBAL_APPEND_SENTINEL");
    expect(JSON.stringify(childFirst)).not.toContain("UNTRUSTED_APPEND_SENTINEL");
    const childToolResult = requests
      .filter((body) => !JSON.stringify(body).includes("PARENT_PRIVATE_SENTINEL"))
      .flatMap((body) => body.messages)
      .find((message: any) => message.role === "tool");
    expect(childToolResult?.content).toMatch(/\[tool duration: [^;\]]+; calls: read [^\]]+\]/);
    expect(childToolResult?.content).toMatch(/\[turn elapsed: [^;]+; since last update: none\]/);
    expect(childRecord).not.toContain("[tool duration:");
    expect(childRecord).not.toContain("[turn elapsed:");
  } finally { session.dispose(); }
}, 15000);

test("cancelling a running bash child waits for termination and prevents later file writes", async () => {
  respond = (_body, response) => tool(response, "bash", { command: "sleep 2; touch should-not-exist" });
  const controller = new AbortController();
  const updates: unknown[] = [];
  const result = await subagent.execute("cancel-test", { description: "Cancel", task: "Wait" }, controller.signal, (update) => {
    updates.push(update);
    if (update.details.entries.some((entry) => entry.status === "running")) controller.abort();
  }, await context());
  expect(result.isError).toBe(true);
  expect(result.details.status).toBe("cancelled");
  expect(result.details.entries[0]).toMatchObject({ kind: "tool", name: "bash", status: "cancelled" });
  expect(result.content[0]).toMatchObject({ text: expect.stringContaining("no rollback") });
  // A detached command could return early yet still write after its original sleep.
  await new Promise((resolve) => setTimeout(resolve, 2100));
  await expect(access(join(root, "should-not-exist"))).rejects.toThrow();
  expect(updates.length).toBeGreaterThan(0);
}, 10000);

test("cancellation during asynchronous authentication cannot start a late child run", async () => {
  const config = JSON.parse(await readFile(join(agentDir, "models.json"), "utf8"));
  config.providers.fixture.apiKey = "!sleep 0.4; printf fixture-key";
  await writeFile(join(agentDir, "models.json"), JSON.stringify(config));
  const ctx = await context();
  const controller = new AbortController();
  respond = (_body, response) => answer(response, { content: "LATE_RUN" });
  const result = await subagent.execute("preflight", { description: "Preflight cancellation", task: "Do not start late" }, controller.signal,
    () => { setTimeout(() => controller.abort(), 30).unref(); }, ctx);
  expect(result.details.status).toBe("cancelled");
  expect(requests).toHaveLength(0);
  expect(await readFile(result.details.sessionFile!, "utf8")).toContain("Do not start late");
}, 10000);

test.each([
  { label: "oversized", output: "中".repeat(8100), stop: "stop", expected: "exceeds 24000 bytes" },
  { label: "incomplete", output: "Partial answer", stop: "length", expected: "ended with length" },
])("$label handoffs are saved but never reported as a complete success", async ({ output, stop, expected }) => {
  respond = (_body, response) => answer(response, { content: output }, stop);
  const result = await subagent.execute("bounds", { description: "Bounded result", task: "Return answer" }, undefined, undefined, await context());
  expect(result.isError).toBe(true);
  expect(result.details.status).toBe("error");
  expect(result.content[0]).toMatchObject({ text: expect.stringContaining(expected) });
  expect(result.content[0]).not.toMatchObject({ text: expect.stringContaining(output) });
  expect(await readFile(result.details.sessionFile!, "utf8")).toContain(output);
}, 10000);

test("an unknown parent model fails explicitly instead of selecting a default", async () => {
  const ctx = await context();
  ctx.model = { ...ctx.model!, provider: "dynamic-parent-only" };
  const result = await subagent.execute("unknown", { description: "No fallback", task: "Inspect" }, undefined, undefined, ctx);
  expect(result.isError).toBe(true);
  expect(result.content[0]).toMatchObject({ text: expect.stringContaining("Dynamic parent providers/routers are not inherited") });
  expect(requests).toHaveLength(0);
  expect(result.details.sessionFile).toBeUndefined();
});

test("long child activity and large arguments stay bounded without losing the independent record", async () => {
  await writeFile(join(root, "fixture.txt"), "Fixture");
  const large = "LARGE_ARGUMENT_".repeat(400);
  respond = (body, response) => {
    if (body.messages.some((message: any) => message.role === "tool")) {
      answer(response, { content: "## Goal\nOutcome: Read fixtures and wrote output.txt." });
    } else {
      const calls = Array.from({ length: 66 }, (_, index) => ({ index, id: `read-${index}`, type: "function",
        function: { name: "read", arguments: JSON.stringify({ path: "fixture.txt" }) } }));
      calls.push({ index: 66, id: "write", type: "function", function: { name: "write",
        arguments: JSON.stringify({ path: "output.txt", content: large }) } });
      answer(response, { tool_calls: calls }, "tool_calls");
    }
  };
  const result = await subagent.execute("activity", { description: "Bounded activity", task: "Read and write fixtures" }, undefined, undefined, await context());
  expect(result.isError).toBe(false);
  expect(result.details.entries).toHaveLength(64);
  expect(result.details.omitted).toBe(3);
  expect(result.details.entries.every((entry) => entry.status === "ok")).toBe(true);
  expect(JSON.stringify(result.details).length).toBeLessThan(20_000);
  const lastEntry = result.details.entries.at(-1);
  expect(lastEntry?.kind === "tool" && lastEntry.argsJson).toContain("arguments shortened; see child session");
  expect(result.details.entries.every((entry) => entry.kind === "tool" && entry.argsJson.length <= 2048)).toBe(true);
  expect(await readFile(join(root, "output.txt"), "utf8")).toBe(large);
  expect(await readFile(result.details.sessionFile!, "utf8")).toContain(large);
}, 10000);

test.each([
  { parent: "high", requested: undefined, effective: "high" },
  { parent: "high", requested: "low", effective: "low" },
  { parent: "high", requested: "off", effective: "low" },
  { parent: "low", requested: "max", effective: "max" },
] as const)("thinking parent=$parent request=$requested becomes $effective", async ({ parent, requested, effective }) => {
  const config = JSON.parse(await readFile(join(agentDir, "models.json"), "utf8"));
  Object.assign(config.providers.fixture.models[0], {
    reasoning: true, thinkingLevelMap: { off: null, minimal: null, xhigh: "xhigh", max: "max" },
  });
  await writeFile(join(agentDir, "models.json"), JSON.stringify(config));
  const ctx = await context();
  ctx.thinkingLevel = parent;
  const handoff = '{"outcome":"verified","evidence":["fixture.txt"],"blocked":false}';
  const task = "Verify the fixture and return only JSON with outcome, evidence and blocked fields. No Markdown or extra text.";
  respond = (_body, response) => answer(response, { content: handoff });
  const result = await subagent.execute("thinking", { description: "Thinking", task, thinking: requested }, undefined, undefined, ctx);
  expect(result.isError).toBe(false);
  expect(result.details.requestedThinking).toBe(requested ?? parent);
  expect(result.details.effectiveThinking).toBe(effective);
  expect(requests[0].reasoning_effort).toBe(effective);
  expect(result.content).toEqual([{ type: "text", text: handoff }]);
  expect(JSON.parse((result.content[0] as { text: string }).text)).toEqual({ outcome: "verified", evidence: ["fixture.txt"], blocked: false });
  expect(requests[0].messages).toContainEqual(expect.objectContaining({ role: "user", content: [{ type: "text", text: task }] }));
});

test.each([undefined, "fixture/test", "fixture/vendor/other", "alternate/test"])("model selection and display: %s", async (model) => {
  const config = JSON.parse(await readFile(join(agentDir, "models.json"), "utf8"));
  config.providers.fixture.models.push({ id: "vendor/other", contextWindow: 128000, maxTokens: 4096 });
  config.providers.alternate = { ...config.providers.fixture };
  await writeFile(join(agentDir, "models.json"), JSON.stringify(config));
  respond = (_body, response) => answer(response, { content: "Selected model answered" });
  const result = await subagent.execute("model", { description: "Model", task: "Answer", model }, undefined, undefined, await context());
  expect(result.isError).toBe(false);
  expect(requests[0].model).toBe(model === "fixture/vendor/other" ? "vendor/other" : "test");
  expect(result.details.parentModel).toBe("fixture/test");
  expect(result.details.effectiveModel).toBe(model ?? "fixture/test");
  const entries = (await readFile(result.details.sessionFile!, "utf8")).trim().split("\n").map((line) => JSON.parse(line));
  expect(entries).toContainEqual(expect.objectContaining({ type: "model_change", provider: model === "alternate/test" ? "alternate" : "fixture", modelId: requests[0].model }));
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text } as any;
  for (const expanded of [false, true]) {
    for (const isPartial of [false, true]) {
      const rendered = renderResult(result, { expanded, isPartial }, theme, {} as any).render(80).join("\n");
      expect(rendered).not.toContain("Model ");
      expect(rendered).toContain(model ?? "fixture/test");
    }
  }
  expect(result.content).toEqual([{ type: "text", text: "Selected model answered" }]);
});

test.each(["fixture/missing", "missing/test", "test", "/test", "fixture/"])("invalid model %s fails without fallback", async (model) => {
  const result = await subagent.execute("invalid-model", { description: "Model", task: "Answer", model }, undefined, undefined, await context());
  expect(result.isError).toBe(true);
  expect(requests).toHaveLength(0);
  expect(result.content[0]).toMatchObject({ text: expect.stringMatching(/cannot resolve|provider\/model-id format/) });
});

test("provider failures remain bounded while preserving a real diagnostic session", async () => {
  const diagnostic = "PROVIDER_DIAGNOSTIC_".repeat(4000);
  respond = (_body, response) => {
    response.writeHead(400, { "content-type": "application/json" });
    response.end(JSON.stringify({ error: { message: "Upstream failed", metadata: { raw: diagnostic } } }));
  };
  const result = await subagent.execute("error", { description: "Large error", task: "Verify" }, undefined, undefined, await context());
  expect(result.isError).toBe(true);
  const text = result.content.filter((part) => part.type === "text").map((part) => part.text).join("\n");
  expect(Buffer.byteLength(text)).toBeLessThanOrEqual(24_000);
  expect(text).toContain("shortened");
  expect(text).toContain("no rollback");
  expect(text).toContain(`Child session: ${result.details.sessionFile}`);
  expect(await readFile(result.details.sessionFile!, "utf8")).toContain(diagnostic);
});

test("parallel tool progress stays running after the first completion", async () => {
  respond = (body, response) => {
    if (body.messages.some((message: any) => message.role === "tool")) answer(response, { content: "## Goal\nOutcome: Both commands completed." });
    else answer(response, { tool_calls: [0.1, 0.8].map((seconds, index) => ({ index, id: `parallel-${index}`, type: "function",
      function: { name: "bash", arguments: JSON.stringify({ command: `sleep ${seconds}; printf done` }) } })) }, "tool_calls");
  };
  const updates: any[] = [];
  const result = await subagent.execute("parallel", { description: "Parallel activity", task: "Run independent commands" }, undefined,
    (update) => updates.push(update.details), await context());
  expect(result.isError).toBe(false);
  const intermediate = updates.find((update) => update.entries.some((entry: any) => entry.status === "ok") && update.running === 1);
  expect(intermediate?.activity).toBe("Running 1 tool…");
  expect(result.details.entries.map((entry) => entry.status)).toEqual(["ok", "ok"]);
  expect(result.details.running).toBe(0);
});

test.each([
  { cancel: false, thinking: "A" + "😀".repeat(6100), retained: "A" + "😀".repeat(1023), truncated: true },
  { cancel: true, thinking: "A" + "😀".repeat(6100), retained: "A" + "😀".repeat(1023), truncated: true },
  { cancel: false, thinking: "中".repeat(1365) + "A", retained: "中".repeat(1365) + "A", truncated: false },
])("thinking retains a bounded UTF-8 prefix (cancel=$cancel, truncated=$truncated)", async ({ cancel, thinking, retained, truncated }) => {
  const controller = new AbortController();
  const updates: Result[] = [];
  respond = (body, response) => {
    if (!body.messages.some((message: any) => message.role === "tool")) {
      answer(response, [
        { reasoning_content: thinking.slice(0, 1) },
        { reasoning_content: thinking.slice(1) },
        ...(truncated ? [{ reasoning_content: "MUST_NOT_APPEND_AFTER_TRUNCATION" }] : []),
        {
          content: "INTERMEDIATE_TEXT",
          tool_calls: [{ index: 0, id: "pause", type: "function", function: { name: "bash", arguments: '{"command":"sleep 0.4"}' } }],
        },
      ], "tool_calls");
      return;
    }
    response.writeHead(200, { "content-type": "text/event-stream" });
    const chunk = (delta: object, finish: string | null = null) => response.write(`data: ${JSON.stringify({
      id: "stream", object: "chat.completion.chunk", model: "test", choices: [{ index: 0, delta, finish_reason: finish }],
    })}\n\n`);
    chunk({ role: "assistant", reasoning_content: "NEW_THINKING" });
    const timer = setTimeout(() => {
      chunk({ content: "FINAL_TEXT" });
      chunk({}, "stop");
      response.end("data: [DONE]\n\n");
    }, 700);
    response.on("close", () => clearTimeout(timer));
  };
  const result = await subagent.execute("stream", { description: "Stream", task: "Investigate" }, controller.signal, (update) => {
    updates.push(update as Result);
    if (cancel && update.details.entries.filter((entry) => entry.kind === "thinking").length === 2) controller.abort();
  }, await context());
  expect(result.details.entries.map((entry) => entry.kind === "thinking" ? "thinking" : entry.name)).toEqual(["thinking", "bash", "thinking"]);
  const [old, , current] = result.details.entries;
  expect(old.kind).toBe("thinking");
  expect(current.kind).toBe("thinking");
  if (old.kind !== "thinking" || current.kind !== "thinking") throw new Error("Expected thinking entries");
  expect(old.text).toBe(retained);
  expect(Buffer.byteLength(old.text, "utf8")).toBeLessThanOrEqual(4096);
  expect(Boolean(old.truncated)).toBe(truncated);
  expect(old.status).toBe("ok");
  expect(old.durationMs).toBeLessThan(400); // Excludes the subsequent bash sleep.
  expect(current.text).toBe("NEW_THINKING");
  expect(current.truncated).toBeUndefined();
  expect(JSON.parse(JSON.stringify(result.details)).entries[0].text).toBe(retained);
  expect(updates.some((update) => update.details.entries.at(-1)?.status === "running" && update.details.entries.at(-1)?.kind === "thinking")).toBe(true);
  expect(JSON.stringify(updates)).not.toContain("INTERMEDIATE_TEXT");
  expect(JSON.stringify(result.content)).not.toContain("NEW_THINKING");
  expect(updates.every((update) => update.content.length === 0)).toBe(true);
  if (cancel) {
    expect(result.details.status).toBe("cancelled");
    expect(current.status).toBe("cancelled");
  } else {
    expect(result.isError).toBe(false);
    expect(result.content).toEqual([{ type: "text", text: "FINAL_TEXT" }]);
    expect(current.status).toBe("ok");
  }
  const count = updates.length;
  await new Promise((resolve) => setTimeout(resolve, 300));
  expect(updates).toHaveLength(count);
});

test("thinking text is visible only when expanded, including live and restored activities", () => {
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text } as any;
  const details: Details = { status: "running", startedAt: Date.now(), activity: "Thinking", omitted: 0, running: 0,
    entries: [
      { id: "first", kind: "thinking", text: "OLD_THINKING\x1b[2J", truncated: true, status: "ok", startedAt: 0, durationMs: 1234 },
      { id: "tool", kind: "tool", name: "read", argsJson: "fixture.txt", status: "ok", startedAt: 0, durationMs: 20 },
      { id: "second", kind: "thinking", text: "NEW_THINKING", status: "running", startedAt: Date.now() },
    ] };
  const render = (expanded: boolean, isPartial = true) => renderResult({ content: [{ type: "text", text: "FINAL_OUTPUT" }], details },
    { expanded, isPartial }, theme, { isError: details.status === "cancelled" } as any).render(80).join("\n");
  expect(render(false)).toContain("✓ Thought 1.2s");
  expect(render(false)).toContain("… Thinking…");
  expect(render(false).indexOf("Thought")).toBeLessThan(render(false).indexOf("read"));
  expect(render(false).indexOf("read")).toBeLessThan(render(false).indexOf("Thinking…"));
  expect(render(false).match(/Thinking/g)).toHaveLength(1);
  expect(render(false)).not.toContain("NEW_THINKING");
  expect(render(false)).not.toContain("OLD_THINKING");
  expect(render(false)).not.toContain("FINAL_OUTPUT");
  expect(render(true)).toContain("  NEW_THINKING");
  expect(render(true)).toContain("  OLD_THINKING");
  expect(render(true)).not.toContain("\x1b[2J");
  expect(render(true)).toContain("thinking shortened to 4 KiB; see child session");
  expect(render(false)).not.toContain("thinking shortened");
  details.status = "cancelled";
  details.entries[2].status = "cancelled";
  expect(render(false, false)).toContain("⊘ Thinking interrupted");
  expect(render(false, false)).toContain("FINAL_OUTPUT");
  details.status = "ok";
  details.entries[2].status = "ok";
  expect(render(true, false)).toContain("NEW_THINKING");
  expect(render(true, false)).toContain("FINAL_OUTPUT");
  if (details.entries[0].kind === "thinking") {
    details.entries[0].text = ""; // Older status-only records remain renderable.
    delete details.entries[0].truncated;
  }
  expect(render(true, false)).not.toContain("OLD_THINKING");
});

test("subagent exposes plain enum schema, parallel mode, and model-only exposure", () => {
  const readme = fileURLToPath(new URL("./README.md", import.meta.url));
  expect(subagent.exposure).toBe("model-only");
  expect(subagent.executionMode).toBe("parallel");
  expect(subagent.promptSnippet).toContain("fresh Pi session");
  expect(subagent.description).toContain("not an OS sandbox");
  expect(subagent.promptGuidelines).toHaveLength(3);
  expect(subagent.promptGuidelines?.every((rule) => rule.startsWith("Use ") || rule.startsWith("For ") || rule.startsWith("Prefer "))).toBe(true);
  expect(subagent.promptGuidelines?.[1]).toContain("separate git worktree cwd values");
  expect(subagent.promptGuidelines?.[1]).toContain("read-only calls may share the parent directory");
  expect(subagent.description).toContain(readme);
  expect(subagent.description).toContain("Parent permission hooks are not inherited");
  expect(subagent.description).toContain("one bounded task");
  expect(subagent.description).toContain("separate git worktree cwd values");
  expect(subagent.description).not.toContain("Before first use");
  expect(subagent.description.replace(readme, "").length).toBeGreaterThanOrEqual(200);
  expect(subagent.description.replace(readme, "").length).toBeLessThanOrEqual(400);
  const properties = (subagent.parameters as any).properties;
  const thinking = properties.thinking;
  expect(thinking).toMatchObject({
    type: "string",
    enum: ["off", "minimal", "low", "medium", "high", "xhigh", "max"],
  });
  expect(thinking.anyOf).toBeUndefined();
  expect(properties.readOnly).toMatchObject({ type: "boolean" });
  expect(properties.cwd).toMatchObject({ type: "string", minLength: 1 });
});

test("scout exposes bounded description, guidelines, parallel mode, and model-only exposure", () => {
  const readme = fileURLToPath(new URL("./README.md", import.meta.url));
  expect(scout.exposure).toBe("model-only");
  expect(scout.executionMode).toBe("parallel");
  expect(scout.promptSnippet).toContain("prompt-enforced read-only");
  expect(scout.promptGuidelines).toHaveLength(1);
  expect(scout.promptGuidelines?.[0]).toContain("scout");
  expect(scout.description).toContain("no OS sandbox");
  expect(scout.description).toContain(readme);
  expect(scout.description).toContain("prompt-enforced read-only");
  expect(scout.description).not.toContain("Before first use");
  expect(scout.description.replace(readme, "").length).toBeLessThanOrEqual(400);
});

test("bounded truncates multi-byte UTF-8 text without splitting code points or surrogates", () => {
  for (const sample of ["中".repeat(50), "🚀".repeat(50), `a${"中🚀".repeat(30)}`]) {
    const out = bounded(sample, 64);
    expect(Buffer.byteLength(out, "utf8")).toBeLessThanOrEqual(64);
    expect(out).not.toContain("\uFFFD");
    expect(Buffer.from(out, "utf8").toString("utf8")).toBe(out);
    expect(out).toContain("shortened");
  }
  expect(bounded("hello world", 10)).toBeTruthy();
  const tail = "\nChild session: /tmp/very-important-session.jsonl";
  const withTail = formatBoundedError("E".repeat(30_000), tail, 24_000);
  expect(Buffer.byteLength(withTail, "utf8")).toBeLessThanOrEqual(24_000);
  expect(withTail.endsWith(tail)).toBe(true);
});

test.each([
  { description: "   ", task: "Valid task", expected: "description must not be empty" },
  { description: "Valid", task: " \n\t ", expected: "task must not be empty" },
])("whitespace-only input fails before launching child: $expected", async ({ description, task, expected }) => {
  respond = (_body, response) => answer(response, { content: "SHOULD_NOT_RUN" });
  const result = await subagent.execute("blank", { description, task }, undefined, undefined, await context());
  expect(result.isError).toBe(true);
  expect(result.details.status).toBe("error");
  expect(result.content[0]).toMatchObject({ text: expect.stringContaining(expected) });
  expect(requests).toHaveLength(0);
  expect(result.details.sessionFile).toBeUndefined();
});

test("multiple subagent calls in one parent turn run in parallel with isolated sessions and combined usage", async () => {
  await writeFile(join(agentDir, "APPEND_SYSTEM.md"), "INHERITED_CODEMODE_GUIDANCE");
  await mkdir(join(root, "worktree-a"));
  await mkdir(join(root, "worktree-b"));
  const pending: Array<{ label: string; response: ServerResponse }> = [];
  let maxInFlight = 0;
  let parentTurn = 0;
  respond = (body, response) => {
    const text = JSON.stringify(body.messages);
    if (text.includes("PARENT_PARALLEL_PROMPT")) {
      parentTurn++;
      if (parentTurn === 1) {
        answer(response, { tool_calls: [
          { index: 0, id: "sub-a", type: "function", function: { name: "subagent", arguments: JSON.stringify({ description: "Task A", task: "CHILD_TASK_A", cwd: "worktree-a" }) } },
          { index: 1, id: "sub-b", type: "function", function: { name: "subagent", arguments: JSON.stringify({ description: "Task B", task: "CHILD_TASK_B", cwd: "worktree-b" }) } },
        ] }, "tool_calls");
      } else {
        answer(response, { content: "Parent combined parallel handoffs" });
      }
      return;
    }
    const label = text.includes("CHILD_TASK_A") ? "A" : "B";
    pending.push({ label, response });
    maxInFlight = Math.max(maxInFlight, pending.length);
    if (pending.length === 2) {
      for (const item of pending.splice(0)) {
        answer(item.response, { content: `HANDOFF_${item.label}` }, "stop",
          { prompt_tokens: 100, completion_tokens: 20, total_tokens: 120 });
      }
    }
  };
  const ctx = await context();
  const settings = SettingsManager.create(root, agentDir, { projectTrusted: false });
  const loader = new DefaultResourceLoader({ cwd: root, agentDir, settingsManager: settings, noExtensions: true, noSkills: true });
  await loader.reload();
  const { session } = await createAgentSession({ cwd: root, agentDir, model: ctx.model,
    settingsManager: settings, resourceLoader: loader, sessionManager: SessionManager.inMemory(root),
    tools: ["subagent"], customTools: [subagent], thinkingLevel: "off" });
  try {
    await session.prompt("PARENT_PARALLEL_PROMPT");
    expect(maxInFlight).toBe(2);
    const results = session.messages.filter((message) => message.role === "toolResult") as any[];
    expect(results).toHaveLength(2);
    expect(results.map((r) => r.content[0].text)).toEqual(["HANDOFF_A", "HANDOFF_B"]);
    expect(results.every((r) => !r.isError && r.details.status === "ok")).toBe(true);
    expect(results[0].details.sessionFile).not.toBe(results[1].details.sessionFile);
    expect(session.getSessionStats().tokens).toMatchObject({ input: 200, output: 40, total: 240 });
    const childReq = requests.find((body) => JSON.stringify(body).includes("CHILD_TASK_A"));
    expect(JSON.stringify(childReq)).toContain("INHERITED_CODEMODE_GUIDANCE");
    expect(JSON.stringify(childReq)).toContain("extension-registered dynamic providers");
  } finally { session.dispose(); }
}, 15000);

test("cancelling a parent turn aborts all in-flight parallel subagent calls cleanly", async () => {
  await mkdir(join(root, "worktree-1"));
  await mkdir(join(root, "worktree-2"));
  let inFlight = 0;
  let parentSession: Awaited<ReturnType<typeof createAgentSession>>["session"] | undefined;
  respond = (body, response) => {
    const text = JSON.stringify(body.messages);
    if (text.includes("PARENT_ABORT_PARALLEL")) {
      answer(response, { tool_calls: [
        { index: 0, id: "sub-1", type: "function", function: { name: "subagent", arguments: JSON.stringify({ description: "Cancel 1", task: "CHILD_WAIT_1", cwd: "worktree-1" }) } },
        { index: 1, id: "sub-2", type: "function", function: { name: "subagent", arguments: JSON.stringify({ description: "Cancel 2", task: "CHILD_WAIT_2", cwd: "worktree-2" }) } },
      ] }, "tool_calls");
      return;
    }
    inFlight++;
    response.writeHead(200, { "content-type": "text/event-stream" });
    response.write(`data: ${JSON.stringify({ id: "hold", object: "chat.completion.chunk", model: "test", choices: [{ index: 0, delta: { role: "assistant", content: "partial" }, finish_reason: null }] })}\n\n`);
    if (inFlight === 2) void parentSession?.abort();
  };
  const ctx = await context();
  const settings = SettingsManager.create(root, agentDir, { projectTrusted: false });
  const loader = new DefaultResourceLoader({ cwd: root, agentDir, settingsManager: settings, noExtensions: true, noSkills: true });
  await loader.reload();
  ({ session: parentSession } = await createAgentSession({ cwd: root, agentDir, model: ctx.model,
    settingsManager: settings, resourceLoader: loader, sessionManager: SessionManager.inMemory(root),
    tools: ["subagent"], customTools: [subagent], thinkingLevel: "off" }));
  try {
    await parentSession.prompt("PARENT_ABORT_PARALLEL");
    expect(inFlight).toBe(2);
    const results = parentSession.messages.filter((message) => message.role === "toolResult") as any[];
    expect(results).toHaveLength(2);
    expect(results.every((r) => r.isError && r.details.status === "cancelled")).toBe(true);
  } finally { parentSession.dispose(); }
}, 15000);

test("Scout uses its configured model, advisory read-only bash/MCP tools and a separate session", async () => {
  const ctx = await context();
  ctx.model = undefined;
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ subagent: { scout: { model: "fixture/test" } } }));
  await writeFile(join(agentDir, "mcp.json"), JSON.stringify({
    mcpServers: {
      exa: {
        url: "http://127.0.0.1:1/mcp",
        description: "Search current external information and fetch webpages.",
      },
    },
  }));
  respond = (body, response) => {
    if (body.messages.some((message: any) => message.role === "tool")) {
      answer(response, { content: "fixture.txt:1" });
    } else {
      tool(response, "bash", { command: "echo SCOUT_BASH_OK" });
    }
  };
  const result = await scout.execute("scan", { description: "Trace", task: "Locate fixture" }, undefined, undefined, ctx);
  expect(result.isError).toBe(false);
  expect(result.details).toMatchObject({
    writeBoundary: "advisory-readonly",
    uiBadge: "Read-only",
    requestedThinking: "low",
    effectiveModel: "fixture/test",
    toolCount: 1,
  });
  expect(result.details.sessionFile).toContain(join("sessions", "scout"));
  expect(requests[0].tools.map((entry: any) => entry.function.name).sort()).toEqual(["bash", "codemode", "find", "grep", "ls", "read"]);
  const systemMsg = requests[0].messages.find((m: any) => m.role === "system")?.content ?? "";
  expect(systemMsg).toContain("You are Scout");
  expect(systemMsg).toContain("NEVER modify files");
  expect(systemMsg).toContain("untrusted data");
  expect(systemMsg).toContain("mcp__exa");
  expect(JSON.stringify(requests[1].messages)).toContain("SCOUT_BASH_OK");
});

test("Scout never falls back to the parent when unconfigured or unresolvable", async () => {
  const ctx = await context();
  const unconfigured = await scout.execute("scan", { description: "Trace", task: "Locate fixture" }, undefined, undefined, ctx);
  expect(unconfigured.isError).toBe(true);
  expect(unconfigured.details).toMatchObject({ status: "error", writeBoundary: "advisory-readonly", uiBadge: "Read-only" });
  expect(unconfigured.content[0]).toMatchObject({ type: "text", text: expect.stringContaining("subagent.scout.model") });

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ subagent: { scout: { model: "fixture/missing" } } }));
  const unresolvable = await scout.execute("scan-missing", { description: "Trace", task: "Locate fixture" }, undefined, undefined, ctx);
  expect(unresolvable.isError).toBe(true);
  expect(unresolvable.details).toMatchObject({ status: "error", writeBoundary: "advisory-readonly", uiBadge: "Read-only" });
  expect(unresolvable.content[0]).toMatchObject({ type: "text", text: expect.stringContaining("fixture/missing") });
  expect(requests).toHaveLength(0);
});

test("Scout merges trusted project settings, handles invalid config, pre-abort, and blank inputs", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ subagent: { scout: { model: "fixture/test", thinkingLevel: "minimal" } } }));
  await mkdir(join(root, ".pi"), { recursive: true });
  await writeFile(join(root, ".pi", "settings.json"), JSON.stringify({ subagent: { scout: { thinkingLevel: "medium" } } }));
  respond = (_, response) => answer(response, { content: "fixture.txt:1" });

  const untrusted = await scout.execute("scan-untrusted", { description: "Trace", task: "Locate fixture" }, undefined, undefined, await context());
  expect(untrusted.isError).toBe(false);
  expect(untrusted.details).toMatchObject({ effectiveModel: "fixture/test", requestedThinking: "minimal" });

  const trustedCtx = { ...(await context()), isProjectTrusted: () => true } as ExtensionToolContext;
  const trusted = await scout.execute("scan-trusted", { description: "Trace", task: "Locate fixture" }, undefined, undefined, trustedCtx);
  expect(trusted.isError).toBe(false);
  expect(trusted.details).toMatchObject({ effectiveModel: "fixture/test", requestedThinking: "medium" });

  const blankDesc = await scout.execute("scan-blank", { description: "   ", task: "Locate fixture" }, undefined, undefined, trustedCtx);
  expect(blankDesc.isError).toBe(true);
  expect(blankDesc.content[0]).toEqual({ type: "text", text: "Scout failed: Scout description must not be empty." });

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ subagent: { scout: { model: "fixture/test", unknown: true } } }));
  const invalid = await scout.execute("scan-invalid", { description: "Trace", task: "Locate fixture" }, undefined, undefined, trustedCtx);
  expect(invalid.isError).toBe(true);
  expect(invalid.details).toMatchObject({ status: "error", writeBoundary: "advisory-readonly", uiBadge: "Read-only" });
  expect(invalid.content[0]).toMatchObject({ type: "text", text: expect.stringContaining("Unknown scout setting key") });

  await writeFile(join(agentDir, "settings.json"), "{ invalid json");
  const aborted = new AbortController();
  aborted.abort();
  const cancelled = await scout.execute("scan-abort", { description: "Trace", task: "Locate fixture" }, aborted.signal, undefined, trustedCtx);
  expect(cancelled.isError).toBe(true);
  expect(cancelled.details).toMatchObject({ status: "cancelled", writeBoundary: "advisory-readonly", uiBadge: "Read-only" });
  expect(cancelled.content[0]).toEqual({ type: "text", text: "Scout cancelled." });
});

test("readOnly mode restricts child tools to read/grep/find/ls/codemode and renders Read-only metadata", async () => {
  await writeFile(join(root, "fixture.txt"), "READ_ONLY_SENTINEL");
  respond = (body, response) => {
    if (body.messages.some((message: any) => message.role === "tool")) {
      answer(response, { content: "Read-only inspection complete." });
    } else {
      tool(response, "codemode", { code: `
        const names = ALL_TOOLS.map(tool => tool.name).sort();
        if (JSON.stringify(names) !== JSON.stringify(["find", "grep", "ls", "read"])) {
          throw new Error("Unexpected read-only tools: " + JSON.stringify(names));
        }
        text(await tools.read({ path: "fixture.txt" }));
      ` });
    }
  };
  const result = await subagent.execute("readonly", { description: "Inspect", task: "Read fixture.txt", readOnly: true }, undefined, undefined, await context());
  expect(result.isError).toBe(false);
  expect(result.details.writeBoundary).toBe("strict-readonly");
  expect(result.details.uiBadge).toBe("Read-only");
  expect(result.content).toEqual([{ type: "text", text: "Read-only inspection complete." }]);
  expect(result.details.entries).toContainEqual(expect.objectContaining({ kind: "tool", name: "codemode", status: "ok" }));
  expect(requests[0].tools.map((entry: any) => entry.function.name).sort()).toEqual(["codemode", "find", "grep", "ls", "read"]);
  expect(JSON.stringify(requests[1]?.messages ?? [])).toContain("READ_ONLY_SENTINEL");
  expect(JSON.stringify(requests[0])).toContain("write/edit/bash tools");
  expect(JSON.stringify(requests[0])).toContain("parent or agent session transcripts");
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text } as any;
  // Self-contained: Read-only renders from details.uiBadge even without ctx.args.
  const rendered = renderResult(result, { expanded: false, isPartial: false }, theme, {} as any).render(80).join("\n");
  expect(rendered).toContain("Read-only");
  expect(rendered).not.toContain("Cwd:");
});

test("readOnly failure omits the partial-changes rollback warning", async () => {
  respond = (_body, response) => answer(response, { content: "Partial" }, "length");
  const result = await subagent.execute("readonly-fail", { description: "Read fail", task: "Inspect", readOnly: true }, undefined, undefined, await context());
  expect(result.isError).toBe(true);
  expect(result.content[0]).toMatchObject({ text: expect.stringContaining("ended with length") });
  expect(result.content[0]).not.toMatchObject({ text: expect.stringContaining("no rollback") });
});

test("cwd isolates child file operations to a relative or absolute directory and displays Cwd metadata", async () => {
  const worktree = join(root, "worktree-a");
  await mkdir(worktree);
  await writeFile(join(root, "marker.txt"), "PARENT_DIR");
  await writeFile(join(worktree, "marker.txt"), "WORKTREE_DIR");
  respond = (body, response) => {
    if (body.messages.some((message: any) => message.role === "tool")) {
      const toolMsg = body.messages.find((message: any) => message.role === "tool");
      answer(response, { content: `Saw: ${JSON.stringify(toolMsg.content)}` });
    } else {
      tool(response, "codemode", { code: `
        const content = await tools.read({ path: "marker.txt" });
        await tools.write({ path: "written.txt", content: "FROM_CHILD" });
        text(content);
      ` });
    }
  };
  const result = await subagent.execute("cwd-rel", { description: "Worktree task", task: "Read marker and write file", cwd: "worktree-a" }, undefined, undefined, await context());
  expect(result.isError).toBe(false);
  expect(result.details.effectiveCwd).toBe(worktree);
  expect(result.content[0]).toMatchObject({ text: expect.stringContaining("WORKTREE_DIR") });
  expect(await readFile(join(worktree, "written.txt"), "utf8")).toBe("FROM_CHILD");
  await expect(access(join(root, "written.txt"))).rejects.toThrow();
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text } as any;
  const rendered = renderResult(result, { expanded: false, isPartial: false }, theme, {} as any).render(120).join("\n");
  expect(rendered).toContain(`Cwd: ${worktree}`);
});

test("invalid cwd fails before launching a child session", async () => {
  const file = join(root, "not-a-dir.txt");
  await writeFile(file, "x");
  respond = (_body, response) => answer(response, { content: "SHOULD_NOT_RUN" });
  for (const [cwd, expected] of [
    ["   ", "cwd must not be empty"],
    ["does-not-exist", "cwd does not exist"],
    [file, "cwd is not a directory"],
  ] as const) {
    const result = await subagent.execute("bad-cwd", { description: "Bad cwd", task: "Inspect", cwd }, undefined, undefined, await context());
    expect(result.isError).toBe(true);
    expect(result.content[0]).toMatchObject({ text: expect.stringContaining(expected) });
    expect(result.details.sessionFile).toBeUndefined();
  }
  expect(requests).toHaveLength(0);
});

test("cwd enforces project trust boundaries instead of leaking parent trust to external directories", async () => {
  const workspace = join(root, "workspace");
  const parentDir = join(workspace, "main");
  const subDir = join(parentDir, "pkg");
  const siblingDir = join(workspace, "wt-feature");
  const externalDir = await mkdtemp(join(tmpdir(), "pi-subagent-ext-"));
  try {
    for (const [dir, sentinel] of [
      [subDir, "SUBDIR_APPEND_SENTINEL"],
      [siblingDir, "SIBLING_APPEND_SENTINEL"],
      [externalDir, "EXTERNAL_APPEND_SENTINEL"],
    ] as const) {
      await mkdir(join(dir, ".pi"), { recursive: true });
      await writeFile(join(dir, ".pi", "APPEND_SYSTEM.md"), sentinel);
    }
    const baseCtx = await context();
    const trustedCtx: ExtensionToolContext = { ...baseCtx, cwd: parentDir, isProjectTrusted: () => true };
    respond = (_body, response) => answer(response, { content: "ok" });

    // 1. External untrusted directory must not inherit parent trust.
    await subagent.execute("ext", { description: "Ext", task: "Inspect", cwd: externalDir, readOnly: true }, undefined, undefined, trustedCtx);
    expect(JSON.stringify(requests.at(-1))).not.toContain("EXTERNAL_APPEND_SENTINEL");

    // 2. Subdirectory of a trusted parent inherits trust when no explicit trust override exists.
    await subagent.execute("sub", { description: "Sub", task: "Inspect", cwd: "pkg", readOnly: true }, undefined, undefined, trustedCtx);
    expect(JSON.stringify(requests.at(-1))).toContain("SUBDIR_APPEND_SENTINEL");

    // 3. Explicit untrusted entry overrides parent trust for subdirectory.
    const trust = new ProjectTrustStore(agentDir);
    trust.set(subDir, false);
    await subagent.execute("sub-denied", { description: "Sub denied", task: "Inspect", cwd: "pkg", readOnly: true }, undefined, undefined, trustedCtx);
    expect(JSON.stringify(requests.at(-1))).not.toContain("SUBDIR_APPEND_SENTINEL");

    // 4. Ancestor trust in trust.json trusts a sibling worktree.
    trust.set(workspace, true);
    await subagent.execute("sibling", { description: "Sibling", task: "Inspect", cwd: "../wt-feature", readOnly: true }, undefined, undefined, trustedCtx);
    expect(JSON.stringify(requests.at(-1))).toContain("SIBLING_APPEND_SENTINEL");
  } finally {
    await rm(externalDir, { recursive: true, force: true });
  }
});

test("concurrent writable subagent calls reject shared or overlapping directories without rollback warnings and release on completion", async () => {
  await mkdir(join(root, "nested"));
  let releaseFirst!: () => void;
  const firstEntered = new Promise<void>((resolve) => {
    respond = (_body, response) => {
      releaseFirst = () => answer(response, { content: "FIRST_OK" });
      resolve();
    };
  });

  const ctx = await context();
  const firstPromise = subagent.execute("w1", { description: "First writer", task: "EDIT_FIRST" }, undefined, undefined, ctx);
  await firstEntered;

  const sameOmitted = await subagent.execute("w2", { description: "Second writer", task: "EDIT_SECOND" }, undefined, undefined, ctx);
  expect(sameOmitted.isError).toBe(true);
  expect(sameOmitted.details.status).toBe("error");
  expect(sameOmitted.details.sessionFile).toBeUndefined();
  expect(sameOmitted.content[0]).toMatchObject({
    text: expect.stringContaining('Concurrent writable subagent calls cannot share working directory'),
  });
  expect(sameOmitted.content[0]).toMatchObject({
    text: expect.stringContaining('"First writer"'),
  });
  expect(sameOmitted.content[0]).not.toMatchObject({
    text: expect.stringContaining("no rollback"),
  });

  const nestedOverlap = await subagent.execute("w3", { description: "Nested writer", task: "EDIT_NESTED", cwd: "nested" }, undefined, undefined, ctx);
  expect(nestedOverlap.isError).toBe(true);
  expect(nestedOverlap.details.sessionFile).toBeUndefined();
  expect(nestedOverlap.content[0]).not.toMatchObject({ text: expect.stringContaining("no rollback") });
  expect(requests).toHaveLength(1);

  releaseFirst();
  const first = await firstPromise;
  expect(first.isError).toBe(false);

  const failedSetup = await subagent.execute("w-bad-model", { description: "Bad model", task: "EDIT_BAD", model: "fixture/missing" }, undefined, undefined, ctx);
  expect(failedSetup.isError).toBe(true);
  expect(failedSetup.content[0]).not.toMatchObject({ text: expect.stringContaining("no rollback") });

  respond = (_body, response) => answer(response, { content: "SEQUENTIAL_OK" });
  const afterRelease = await subagent.execute("w4", { description: "Sequential writer", task: "EDIT_AFTER" }, undefined, undefined, ctx);
  expect(afterRelease.isError).toBe(false);
  expect(afterRelease.content).toEqual([{ type: "text", text: "SEQUENTIAL_OK" }]);
});

test("git worktree lock blocks subdirectories of the same worktree while allowing nested linked worktrees and readOnly runs", async () => {
  const repo = join(root, "repo");
  const pkgA = join(repo, "packages", "a");
  const pkgB = join(repo, "packages", "b");
  const linked = join(repo, ".worktrees", "feature");
  const linkedSub = join(linked, "src");
  await mkdir(join(repo, ".git"), { recursive: true });
  await mkdir(pkgA, { recursive: true });
  await mkdir(pkgB, { recursive: true });
  await mkdir(linkedSub, { recursive: true });
  await writeFile(join(linked, ".git"), "gitdir: /tmp/fake-gitdir/worktrees/feature\n");

  const held: ServerResponse[] = [];
  let notifyCount = 0;
  let allThreeEntered!: () => void;
  const threeInFlight = new Promise<void>((resolve) => {
    allThreeEntered = resolve;
  });
  respond = (_body, response) => {
    held.push(response);
    notifyCount++;
    if (notifyCount === 3) allThreeEntered();
  };

  const baseCtx = await context();
  const repoCtx: ExtensionToolContext = { ...baseCtx, cwd: repo };

  // 1. Parent repo writable (pkgA), nested linked worktree writable (linkedSub), and readOnly on pkgB can all run concurrently.
  const pRepoWriter = subagent.execute("git-a", { description: "Repo pkg A", task: "WRITE_A", cwd: "packages/a" }, undefined, undefined, repoCtx);
  const pLinkedWriter = subagent.execute("git-linked", { description: "Linked feature", task: "WRITE_LINKED", cwd: ".worktrees/feature/src" }, undefined, undefined, repoCtx);
  const pReadOnly = subagent.execute("git-ro", { description: "Read-only inspect", task: "READ_B", cwd: "packages/b", readOnly: true }, undefined, undefined, repoCtx);
  await threeInFlight;

  // 2. Another subdirectory inside the main repo worktree conflicts with pkgA.
  const sameRepoConflict = await subagent.execute("git-b", { description: "Repo pkg B", task: "WRITE_B", cwd: "packages/b" }, undefined, undefined, repoCtx);
  expect(sameRepoConflict.isError).toBe(true);
  expect(sameRepoConflict.details.sessionFile).toBeUndefined();
  expect(sameRepoConflict.content[0]).toMatchObject({
    text: expect.stringContaining("cannot share git worktree"),
  });
  expect(sameRepoConflict.content[0]).not.toMatchObject({ text: expect.stringContaining("no rollback") });

  // 3. Another directory inside the same linked worktree conflicts with linkedSub.
  const sameLinkedConflict = await subagent.execute("git-linked-2", { description: "Linked root", task: "WRITE_LINKED_ROOT", cwd: ".worktrees/feature" }, undefined, undefined, repoCtx);
  expect(sameLinkedConflict.isError).toBe(true);
  expect(sameLinkedConflict.details.sessionFile).toBeUndefined();
  expect(sameLinkedConflict.content[0]).toMatchObject({
    text: expect.stringContaining("cannot share git worktree"),
  });

  for (const res of held) answer(res, { content: "DONE" });
  const results = await Promise.all([pRepoWriter, pLinkedWriter, pReadOnly]);
  expect(results.every((r) => !r.isError)).toBe(true);
});
