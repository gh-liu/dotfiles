import { homedir } from "node:os";
import { mkdtemp, mkdir, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { initTheme, ModelRuntime, SessionManager, type ExtensionFactory, type ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import { Container, stripTerminalSequences } from "@earendil-works/pi-tui";
import { oracle, resolveOracleConfig } from "./interfaces/tools/oracle.ts";
import { buildSubagentSpec } from "./interfaces/tools/subagent.ts";
import { createRenderCall, renderResult } from "./interfaces/ui/renderer.ts";
import { ARGS_TRUNCATED_SUFFIX } from "./domain/bounds.ts";
import { runChildSession } from "./application/delegation-service.ts";
import type { Details } from "./domain/types.ts";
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
  root = await mkdtemp(join(tmpdir(), "pi-oracle-"));
  agentDir = join(root, "agent");
  await mkdir(agentDir);
  vi.stubEnv("PI_CODING_AGENT_DIR", agentDir);
  vi.stubEnv("PI_OFFLINE", "1");
  requests = [];
  const port = await startFixtureServer(server);
  await writeFile(join(agentDir, "models.json"), JSON.stringify({
    providers: {
      fixture: {
        api: "openai-completions",
        baseUrl: `http://127.0.0.1:${port}/v1`,
        apiKey: "fixture-key",
        models: [
          { id: "parent-model", contextWindow: 128000, maxTokens: 4096, reasoning: true },
          { id: "oracle-model", contextWindow: 128000, maxTokens: 4096, reasoning: true },
        ],
      },
    },
  }));
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ retry: { enabled: false }, oracle: {} }));
});

afterEach(async () => {
  await stopFixtureServer(server);
  vi.unstubAllEnvs();
  await rm(root, { recursive: true, force: true });
});

async function makeContext(opts?: { trusted?: boolean; parentSessionFile?: string }): Promise<ExtensionToolContext> {
  const runtime = await ModelRuntime.create({
    modelsPath: join(agentDir, "models.json"),
    authPath: join(agentDir, "auth.json"),
  });
  return {
    cwd: root,
    model: runtime.getModel("fixture", "parent-model")!,
    thinkingLevel: "low",
    isProjectTrusted: () => opts?.trusted ?? false,
    sessionManager: {
      getSessionFile: () => opts?.parentSessionFile,
    },
  } as unknown as ExtensionToolContext;
}

test("inherits parent model and thinkingLevel when oracle config is empty, defaults to blind review, and exposes read-only + bash + codemode", async () => {
  respond = (_body, response) => answer(response, { content: "Oracle advice: invariant holds." });
  const parentPath = join(root, "parent-session.jsonl");
  const ctx = await makeContext({ parentSessionFile: parentPath });

  const result = await oracle.execute("call-1", { task: "Check invariant in foo.ts" }, undefined, undefined, ctx);

  expect(result.isError).toBe(false);
  expect(result.content[0]).toEqual({ type: "text", text: "Oracle advice: invariant holds." });
  expect(result.details.effectiveModel).toBe("fixture/parent-model");
  expect(result.details.requestedThinking).toBe("low");
  expect(result.details.writeBoundary).toBe("advisory-readonly");
  expect(result.details.uiBadge).toBe("Blind");
  expect(result.details.sessionFile).toContain(join("sessions", "oracle"));

  expect(requests).toHaveLength(1);
  const req = requests[0];
  const toolNames = (req.tools ?? []).map((t: any) => t.function.name).sort();
  expect(toolNames).toEqual(["bash", "codemode", "find", "grep", "ls", "read"]);
  expect(toolNames).not.toContain("write");
  expect(toolNames).not.toContain("edit");
  expect(toolNames).not.toContain("subagent");
  expect(toolNames).not.toContain("oracle");

  const systemMsg = req.messages.find((m: any) => m.role === "system")?.content ?? "";
  expect(systemMsg).toContain("You are the Oracle");
  expect(systemMsg).toContain("NEVER modify the filesystem");

  const userContent = req.messages.find((m: any) => m.role === "user")?.content;
  const userText = typeof userContent === "string"
    ? userContent
    : (userContent ?? []).map((part: any) => part.text ?? "").join("\n");
  expect(userText).toContain("Check invariant in foo.ts");
  expect(userText).toContain("Blind review mode");
  expect(userText).not.toContain(parentPath);
  expect(userText).not.toContain("Parent session file:");
});

test("loads MCP servers for codemode via createMcpExtension", async () => {
  await writeFile(join(agentDir, "mcp.json"), JSON.stringify({
    mcpServers: {
      exa: {
        url: "http://127.0.0.1:1/mcp",
        description: "Search current external information and fetch webpages.",
      },
    },
  }));
  respond = (_body, response) => answer(response, { content: "Checked MCP listing." });
  const ctx = await makeContext();
  const result = await oracle.execute("call-mcp", { task: "Verify MCP server visibility" }, undefined, undefined, ctx);

  expect(result.isError).toBe(false);
  const systemMsg = requests[0].messages.find((m: any) => m.role === "system")?.content ?? "";
  expect(systemMsg).toContain("mcp__exa");
  expect(systemMsg).toContain("Search current external information and fetch webpages.");
});

test("overrides model and thinkingLevel from global settings.json and respects project trust", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    retry: { enabled: false },
    subagent: { oracle: { model: "fixture/oracle-model", thinkingLevel: "xhigh" } },
  }));
  await mkdir(join(root, ".pi"), { recursive: true });
  await writeFile(join(root, ".pi", "settings.json"), JSON.stringify({
    subagent: { oracle: { model: "fixture/parent-model" } },
  }));

  expect(resolveOracleConfig(root, agentDir, false)).toEqual({
    model: "fixture/oracle-model",
    thinkingLevel: "xhigh",
  });
  expect(resolveOracleConfig(root, agentDir, true)).toEqual({
    model: "fixture/parent-model",
    thinkingLevel: "xhigh",
  });

  respond = (_body, response) => answer(response, { content: "Overridden oracle response." });
  const ctx = await makeContext({ trusted: false });
  const result = await oracle.execute("call-2", { task: "Review architecture" }, undefined, undefined, ctx);

  expect(result.isError).toBe(false);
  expect(result.details.effectiveModel).toBe("fixture/oracle-model");
  expect(result.details.requestedThinking).toBe("xhigh");
});

test("rejects invalid oracle settings in settings.json", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    subagent: { oracle: { thinkingLevel: "turbo" } },
  }));
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Invalid oracle\.thinkingLevel in global settings\.json/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    subagent: { oracle: { model: "   " } },
  }));
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Invalid oracle\.model in global settings\.json/);

  for (const badModel of ["gpt-6.2", "fixture/", "/oracle-model"]) {
    await writeFile(join(agentDir, "settings.json"), JSON.stringify({
      subagent: { oracle: { model: badModel } },
    }));
    expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Invalid oracle\.model in global settings\.json/);
  }

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    subagent: { oracle: { thinking: "xhigh" } },
  }));
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Unknown oracle setting key\(s\) in global settings\.json: thinking/);
});

test("surfaces JSON parse errors in global or trusted project settings.json and ignores untrusted project errors", async () => {
  await writeFile(join(agentDir, "settings.json"), "{ invalid json");
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Failed to load global settings\.json/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    subagent: { oracle: { model: "fixture/oracle-model", thinkingLevel: "medium" } },
  }));
  await mkdir(join(root, ".pi"), { recursive: true });
  await writeFile(join(root, ".pi", "settings.json"), "{ broken project json");

  expect(resolveOracleConfig(root, agentDir, false)).toEqual({
    model: "fixture/oracle-model",
    thinkingLevel: "medium",
  });
  expect(() => resolveOracleConfig(root, agentDir, true)).toThrow(/Failed to load project settings\.json/);

  // Trusted project overriding only thinkingLevel preserves global model
  await writeFile(join(root, ".pi", "settings.json"), JSON.stringify({
    subagent: { oracle: { thinkingLevel: "xhigh" } },
  }));
  expect(resolveOracleConfig(root, agentDir, true)).toEqual({
    model: "fixture/oracle-model",
    thinkingLevel: "xhigh",
  });
});

test("oracle.execute returns structured error Result on invalid config or empty task", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    subagent: { oracle: { thinking: "xhigh" } },
  }));
  const ctx = await makeContext();

  const badConfig = await oracle.execute("call-bad-cfg", { task: "Review diff" }, undefined, undefined, ctx);
  expect(badConfig.isError).toBe(true);
  expect(badConfig.details.status).toBe("error");
  expect(badConfig.details.writeBoundary).toBe("advisory-readonly");
  expect(badConfig.details.uiBadge).toBe("Blind");
  expect(badConfig.content[0]).toEqual({
    type: "text",
    text: expect.stringMatching(/^Oracle failed: Unknown oracle setting key\(s\) in global settings\.json: thinking/),
  });

  await writeFile(join(agentDir, "settings.json"), "{ invalid json");
  const preAborted = new AbortController();
  preAborted.abort();
  const cancelledBeforeConfig = await oracle.execute("call-pre-aborted", { task: "Review diff" }, preAborted.signal, undefined, ctx);
  expect(cancelledBeforeConfig.isError).toBe(true);
  expect(cancelledBeforeConfig.details.status).toBe("cancelled");
  expect(cancelledBeforeConfig.details.uiBadge).toBe("Blind");
  expect(cancelledBeforeConfig.content[0]).toEqual({ type: "text", text: "Oracle cancelled." });

  const cancelledWithContext = await oracle.execute(
    "call-pre-aborted-ctx",
    { task: "Review diff", includeParentSession: true },
    preAborted.signal,
    undefined,
    ctx,
  );
  expect(cancelledWithContext.isError).toBe(true);
  expect(cancelledWithContext.details.status).toBe("cancelled");
  expect(cancelledWithContext.details.uiBadge).toBeUndefined();

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ subagent: { oracle: {} } }));
  const emptyTask = await oracle.execute("call-empty", { task: "   " }, undefined, undefined, ctx);
  expect(emptyTask.isError).toBe(true);
  expect(emptyTask.details.status).toBe("error");
  expect(emptyTask.details.uiBadge).toBe("Blind");
  expect(emptyTask.content[0]).toEqual({ type: "text", text: "Oracle failed: Missing oracle task." });
});

test("cancels cleanly with AbortSignal when MCP is enabled and bounds session_shutdown teardown", async () => {
  await writeFile(join(agentDir, "mcp.json"), JSON.stringify({
    mcpServers: {
      exa: {
        url: "http://127.0.0.1:1/mcp",
        description: "External search",
      },
    },
  }));
  const controller = new AbortController();
  respond = (_body, response) => {
    controller.abort();
    response.writeHead(200, { "content-type": "text/event-stream" });
    response.end("data: [DONE]\n\n");
  };
  const ctx = await makeContext();
  const cancelled = await oracle.execute("call-cancel", { task: "Long review" }, controller.signal, undefined, ctx);
  expect(cancelled.isError).toBe(true);
  expect(cancelled.details.status).toBe("cancelled");
  expect(cancelled.content[0]).toEqual({
    type: "text",
    text: expect.stringContaining("Oracle cancelled."),
  });

  // Verify session_shutdown is skipped when cancelled after createAgentSession but before bindExtensions
  let shutdownCount = 0;
  const hangingExt: ExtensionFactory = (pi) => {
    pi.on("session_shutdown", async () => {
      shutdownCount++;
      await new Promise(() => {});
    });
  };

  const midInitAbort = new AbortController();
  const origAppendThinking = SessionManager.prototype.appendThinkingLevelChange;
  const appendSpy = vi.spyOn(SessionManager.prototype, "appendThinkingLevelChange").mockImplementationOnce(function (
    this: SessionManager,
    level,
  ) {
    const res = origAppendThinking.call(this, level);
    midInitAbort.abort();
    return res;
  });
  try {
    const skipped = await runChildSession(
      {
        ...buildSubagentSpec({ description: "abort-before-bind", task: "noop", readOnly: true }, agentDir),
        label: "Oracle",
        extensionFactories: [hangingExt],
        bindExtensions: true,
        extensionShutdownTimeoutMs: 50,
      },
      { description: "abort-before-bind", task: "noop" },
      midInitAbort.signal,
      undefined,
      ctx,
    );
    expect(appendSpy).toHaveBeenCalledTimes(1);
    expect(skipped.details.status).toBe("cancelled");
    expect(shutdownCount).toBe(0);
  } finally {
    appendSpy.mockRestore();
  }

  respond = (_body, response) => answer(response, { content: "Done." });
  const started = Date.now();
  const boundedShutdown = await runChildSession(
    {
      ...buildSubagentSpec({ description: "bounded-shutdown", task: "say done", readOnly: true }, agentDir),
      label: "Oracle",
      extensionFactories: [hangingExt],
      bindExtensions: true,
      extensionShutdownTimeoutMs: 50,
    },
    { description: "bounded-shutdown", task: "say done" },
    undefined,
    undefined,
    ctx,
  );
  expect(boundedShutdown.isError).toBe(false);
  expect(shutdownCount).toBe(1);
  expect(Date.now() - started).toBeLessThan(2000);
});

test("oracle child can execute bash inspection commands", async () => {
  let turn = 0;
  respond = (_body, response) => {
    turn++;
    if (turn === 1) {
      tool(response, "bash", { command: "echo oracle-bash-ok" });
      return;
    }
    answer(response, { content: "Observed bash output." });
  };
  const ctx = await makeContext();
  const result = await oracle.execute("call-3", { task: "Inspect workspace with bash" }, undefined, undefined, ctx);

  expect(result.isError).toBe(false);
  expect(result.details.toolCount).toBe(1);
  expect(result.content[0]).toEqual({ type: "text", text: "Observed bash output." });
  const toolResultMsg = requests[1].messages.find((m: any) => m.role === "tool");
  expect(JSON.stringify(toolResultMsg)).toContain("oracle-bash-ok");
});

test("falls back safely from Markdown and syntax highlighting when global theme is uninitialized", () => {
  // Runs before initTheme() is called in this test file.
  const theme = { fg: (_color: string, text: string) => text } as any;
  const details: Details = {
    status: "ok",
    startedAt: 0,
    durationMs: 500,
    activity: "Complete",
    omitted: 0,
    running: 0,
    entries: [
      { kind: "tool", id: "b1", name: "bash", argsJson: JSON.stringify({ command: "git status" }), status: "ok", startedAt: 0, durationMs: 10 },
      { kind: "tool", id: "c1", name: "codemode", argsJson: JSON.stringify({ code: "const x = 1;" }), status: "ok", startedAt: 0, durationMs: 12 },
    ],
  };
  const rendered = renderResult(
    { content: [{ type: "text", text: "### Heading\n**Bold**" }], details },
    { expanded: true, isPartial: false },
    theme,
    { isError: false } as any,
  ).render(80).join("\n");
  expect(rendered).toContain("✓ bash $ git status 10ms");
  expect(rendered).toContain("  ╰─ const x = 1;");
  expect(rendered).toContain("### Heading");
  expect(rendered).toContain("**Bold**");

  const uninitCall = createRenderCall("oracle")(
    { description: "Check", task: "Inspect `foo` and **bar**" },
    theme,
    { expanded: true } as any,
  ).render(80).join("\n");
  expect(uninitCall).toContain("Inspect `foo` and **bar**");
});

test("renders semantic tool args, codemode grouping, cached usage, edge cases, and Child session visibility", () => {
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text } as any;
  const home = homedir();
  const details: Details = {
    status: "ok",
    startedAt: 0,
    durationMs: 142_300,
    activity: "Complete",
    omitted: 0,
    running: 0,
    toolCount: 6,
    writeBoundary: "advisory-readonly",
    sessionFile: "/tmp/oracle-session.jsonl",
    effectiveCwd: `${home}/tools`,
    effectiveThinking: "xhigh",
    requestedThinking: "xhigh",
    usage: {
      input: 1500,
      output: 320,
      cacheRead: 2400,
      cacheWrite: 0,
      totalTokens: 4220,
      cost: { input: 0.02, output: 0.02, cacheRead: 0, cacheWrite: 0, total: 0.04 },
    },
    entries: [
      { kind: "tool", id: "c1", name: "bash", argsJson: JSON.stringify({ command: "git diff --cached" }), status: "ok", startedAt: 0, durationMs: 142 },
      { kind: "tool", id: "c2", name: "read", argsJson: JSON.stringify({ path: `${home}/tools/..env`, offset: 10, limit: 20 }), status: "ok", startedAt: 0, durationMs: 12 },
      { kind: "tool", id: "c3", name: "ls", argsJson: JSON.stringify({}), status: "ok", startedAt: 0, durationMs: 3 },
      { kind: "tool", id: "c4", name: "grep", argsJson: JSON.stringify({ pattern: "drainErrors", path: "  " }), status: "ok", startedAt: 0, durationMs: 4 },
      { kind: "tool", id: "c5", name: "read", argsJson: JSON.stringify({ path: home, offset: 10, limit: 0 }), status: "ok", startedAt: 0, durationMs: 2 },
      { kind: "tool", id: "cm1", name: "codemode", argsJson: JSON.stringify({ code: `await tools.read({});\nawait tools.grep({});${ARGS_TRUNCATED_SUFFIX}` }), argsTruncated: true, status: "ok", startedAt: 0, durationMs: 39 },
      { kind: "tool", id: "cm1/1", parentId: "cm1", name: "read", argsJson: JSON.stringify({ path: `${home}/tools/foo.ts` }), status: "ok", startedAt: 0, durationMs: 4 },
      { kind: "tool", id: "cm1/2", parentId: "cm1", name: "read", argsJson: JSON.stringify({ path: `${home}/tools/bar.ts` }), status: "ok", startedAt: 0, durationMs: 3 },
      { kind: "tool", id: "cm1/3", parentId: "cm1", name: "grep", argsJson: JSON.stringify({ pattern: "x", path: `${home}/other/src` }), status: "ok", startedAt: 0, durationMs: 5 },
      { kind: "tool", id: "cm2", name: "codemode", argsJson: JSON.stringify({ code: "// @options: {\"timeout_ms\": 1000}\n// Score options\nreturn 1;" }), codeLines: 3, status: "ok", startedAt: 0, durationMs: 59_950 },
    ],
  };

  const reused = new Container();
  const collapsedComp = renderResult(
    { content: [{ type: "text", text: "### Summary\n**All checks passed**" }], details },
    { expanded: false, isPartial: false },
    theme,
    { lastComponent: reused, isError: false } as any,
  );
  expect(collapsedComp).toBe(reused);
  const collapsed = stripTerminalSequences(collapsedComp.render(120).join("\n"));
  expect(collapsed).toContain("✓ bash $ git diff --cached 142ms");
  expect(collapsed).toContain("✓ read ..env:10-29 12ms");
  expect(collapsed).toContain("✓ ls . 3ms");
  expect(collapsed).toContain("✓ grep /drainErrors/ 4ms");
  expect(collapsed).not.toContain("in  ");
  expect(collapsed).toContain("✓ read ~:10+ 2ms");
  expect(collapsed).toContain("✓ codemode (read ×2, grep) 39ms");
  expect(collapsed).not.toContain("foo.ts");
  expect(collapsed).toContain("✓ codemode Score options 1m 0s");
  expect(collapsed).not.toContain("Read-only");
  expect(collapsed.trimEnd().split("\n").at(-1)?.trim()).toBe("Took 2m 22s · 6 tools · $0.04");
  expect(collapsed).not.toContain("Session:");

  // Expanded view shows indented nested calls, script body, Markdown output, and reveals Child session when entries are truncated
  const expanded = stripTerminalSequences(renderResult(
    { content: [{ type: "text", text: "### Summary\n**All checks passed**" }], details },
    { expanded: true, isPartial: false },
    theme,
    { isError: false } as any,
  ).render(120).join("\n"));
  expect(expanded).toContain("  ✓ read foo.ts 4ms");
  expect(expanded).toContain("  ✓ grep /x/ in ~/other/src 5ms");
  expect(expanded).toContain("  ╭─ await tools.read({});");
  expect(expanded).toContain("  ╰─ await tools.grep({});");
  expect(expanded).not.toContain("arguments shortened");
  expect(expanded).toContain("script shortened; see child session");
  expect(expanded).toContain("Summary");
  expect(expanded).toContain("All checks passed");
  expect(expanded).toContain("xhigh · ↑1.5k ↓320 · 2.4k cached");
  expect(expanded).not.toContain("**All checks passed**");
  expect(expanded).toContain("Session: /tmp/oracle-session.jsonl");

  // Child session appears on error or omitted > 0; tiny cost avoids scientific notation
  const errorDetails: Details = {
    ...details,
    status: "error",
    usage: { ...details.usage!, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0.00001 } },
  };
  const errored = stripTerminalSequences(renderResult(
    { content: [{ type: "text", text: "**Error text**" }], details: errorDetails },
    { expanded: true, isPartial: false },
    theme,
    { isError: true } as any,
  ).render(120).join("\n"));
  expect(errored).toContain("**Error text**");
  expect(errored).toContain("<$0.0001");
  expect(errored).toContain("Session: /tmp/oracle-session.jsonl");
});

test("streams details.usage during tool execution and preserves valid JSON for multiline >2 KiB args", async () => {
  const bigCommand = `sleep 0.35 && echo ${`"line"\n`.repeat(400)}`;
  let turn = 0;
  respond = (_body, response) => {
    turn++;
    if (turn === 1) {
      tool(response, "bash", { command: bigCommand }, { prompt_tokens: 100, completion_tokens: 20, total_tokens: 120 });
      return;
    }
    if (turn === 2) {
      tool(response, "codemode", { code: `const x = "quoted";\n`.repeat(150) });
      return;
    }
    answer(response, { content: "Done." }, "stop", { prompt_tokens: 120, completion_tokens: 10, total_tokens: 130 });
  };
  const ctx = await makeContext();
  const seenDuringTool: Details[] = [];
  const result = await oracle.execute("call-stream-usage", { task: "Run large command" }, undefined, (partial) => {
    if (partial.details.running > 0) seenDuringTool.push(partial.details);
  }, ctx);

  expect(result.isError).toBe(false);
  expect(seenDuringTool.some((d) => (d.usage?.input ?? 0) > 0)).toBe(true);
  for (const name of ["bash", "codemode"]) {
    const call = result.details.entries.find((e) => e.kind === "tool" && e.name === name);
    expect(call?.kind).toBe("tool");
    if (call?.kind !== "tool") throw new Error("Expected tool entry");
    expect(call.argsTruncated).toBe(true);
    expect(call.argsJson.length).toBeLessThanOrEqual(2048);
    expect(() => JSON.parse(call.argsJson)).not.toThrow();
  }
});

test("renderer guards ANSI clipping, empty renderCall args, legacy requestedThinking, and running nested cap", () => {
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text } as any;

  const callRenderer = createRenderCall("oracle");
  expect(callRenderer({} as any, theme, { expanded: true } as any).render(80).map((l) => l.trimEnd())).toEqual(["oracle · ◌"]);
  expect(callRenderer({ includeParentSession: true } as any, theme, { expanded: true } as any).render(80).map((l) => l.trimEnd())).toEqual(["oracle"]);

  const ansiAtBoundary = `${"a".repeat(76)}\x1b[31mRED_TAIL`;
  const details: Details = {
    status: "running",
    startedAt: Date.now() - 1000,
    activity: "Running 7 tools…",
    omitted: 0,
    running: 7,
    effectiveThinking: "high",
    entries: [
      { kind: "tool", id: "b1", name: "bash", argsJson: JSON.stringify({ command: ansiAtBoundary }), status: "ok", startedAt: 0, durationMs: 5 },
      { kind: "tool", id: "cm", name: "codemode", argsJson: JSON.stringify({ code: "await Promise.all([]);" }), status: "running", startedAt: 0 },
      ...Array.from({ length: 6 }, (_, i) => ({
        kind: "tool" as const,
        id: `cm/${i}`,
        parentId: "cm",
        name: "read",
        argsJson: JSON.stringify({ path: `f${i}.ts` }),
        status: "running" as const,
        startedAt: 0,
      })),
    ],
  };

  const collapsed = renderResult(
    { content: [], details },
    { expanded: false, isPartial: true },
    theme,
    { isError: false } as any,
  ).render(120).join("\n");
  expect(collapsed).not.toContain("[31m");
  expect(collapsed).not.toContain("undefined →");
  expect(collapsed.trimEnd().split("\n").at(-1)?.trim()).toMatch(/^Elapsed /);
  expect(collapsed).toContain("… (2 more tools running)");
  expect(collapsed).toContain("f3.ts");
  expect(collapsed).not.toContain("f4.ts");

  // Verify task Markdown in expanded renderCall, Thought gutter+backtick color, slow-step warning, and codemode failed color
  const colorSpy = {
    fg: (color: string, text: string) => `<${color}>${text}</${color}>`,
    bold: (text: string) => text,
  } as any;
  const expandedCall = stripTerminalSequences(
    callRenderer({ description: "Review", task: "Check `runner.ts` and **invariants**" }, colorSpy, { expanded: true } as any).render(100).join("\n"),
  );
  expect(expandedCall).toContain("Check runner.ts and invariants");
  expect(expandedCall).not.toContain("**invariants**");

  const styledDetails: Details = {
    status: "ok",
    startedAt: 0,
    durationMs: 2000,
    activity: "Complete",
    omitted: 0,
    running: 0,
    writeBoundary: "advisory-readonly",
    parentModel: "fixture/parent-model",
    effectiveModel: "fixture/oracle-model",
    effectiveThinking: "xhigh",
    requestedThinking: "xhigh",
    entries: [
      { id: "t1", kind: "thinking", text: "Inspect `fitJsonString`, ``a `b` c``, and\n```ts\nconst x = 1;\n```", status: "ok", startedAt: 0, durationMs: 35_000 },
      { kind: "tool", id: "cm", name: "codemode", argsJson: JSON.stringify({}), argsTruncated: true, status: "ok", startedAt: 0, durationMs: 6_000 },
      { kind: "tool", id: "cm/1", parentId: "cm", name: "read", argsJson: JSON.stringify({ path: "a.ts", offset: 1, limit: 10 }), status: "error", startedAt: 0, durationMs: 10 },
      { kind: "tool", id: "cm2", name: "codemode", argsJson: JSON.stringify({}), codeLines: 14, argsTruncated: true, status: "ok", startedAt: 0, durationMs: 5 },
      { kind: "tool", id: "cm3", name: "codemode", argsJson: JSON.stringify({ code: ARGS_TRUNCATED_SUFFIX }), argsTruncated: true, status: "ok", startedAt: 0, durationMs: 4 },
      { kind: "tool", id: "b2", name: "bash", argsJson: JSON.stringify({ command: `echo hi${ARGS_TRUNCATED_SUFFIX}` }), argsTruncated: true, status: "ok", startedAt: 0, durationMs: 8 },
    ],
  };
  const styledCollapsed = renderResult(
    { content: [], details: styledDetails },
    { expanded: false, isPartial: false },
    colorSpy,
    { isError: false } as any,
  ).render(240).join("\n");
  expect(styledCollapsed).toContain("<toolTitle>codemode</toolTitle> <muted>· 14 lines</muted>");
  expect(styledCollapsed).toContain("<toolTitle>codemode</toolTitle> <muted>· truncated</muted>");
  expect(styledCollapsed).not.toContain("{\"code\":");
  expect(styledCollapsed).toContain("<bashMode>$ </bashMode>");
  expect(styledCollapsed).toContain("<muted>…</muted>");

  const styledOut = stripTerminalSequences(renderResult(
    { content: [], details: styledDetails },
    { expanded: true, isPartial: false },
    colorSpy,
    { isError: false } as any,
  ).render(240).join("\n"));
  expect(styledOut).toContain("<toolTitle>Thought</toolTitle> <warning>35.0s</warning>");
  expect(styledOut).toContain("<dim>╭─</dim>  <thinkingText>Inspect </thinkingText><mdCode>`fitJsonString`</mdCode>");
  expect(styledOut).toContain("<mdCode>``a `b` c``</mdCode>");
  expect(styledOut).toContain("<dim>│ </dim>  <thinkingText>```ts</thinkingText>");
  expect(styledOut).toContain("<dim>╰─</dim>  <thinkingText>```</thinkingText>");
  expect(styledOut).not.toContain("<mdCode>```ts</mdCode>");
  expect(styledOut).toContain("<syntaxFunction>read</syntaxFunction>");
  expect(styledOut).toContain("<error>1 failed</error>");
  expect(styledOut).toContain("<syntaxVariable>a.ts</syntaxVariable><syntaxNumber>:1-10</syntaxNumber>");
  expect(styledOut).toContain("<warning> 6.0s</warning>");
  expect(styledOut).toContain("script shortened; see child session");
  expect(styledOut).not.toContain("Read-only");
  expect(styledOut).toContain("<accent>fixture/oracle-model</accent>");
  expect(styledOut).toContain("<thinkingXhigh>xhigh</thinkingXhigh>");

  // Narrow width wraps Thought lines while keeping continuous vertical gutter on every visual line
  const narrowThought = renderResult(
    {
      content: [],
      details: {
        ...styledDetails,
        entries: [{ id: "t2", kind: "thinking", text: "alpha beta gamma delta epsilon zeta eta", status: "ok", startedAt: 0, durationMs: 100 }],
      },
    },
    { expanded: true, isPartial: false },
    theme,
    { isError: false } as any,
  ).render(24);
  const thoughtRows = narrowThought.filter((line) => /^\s*(?:╭─|│ |╰─)/.test(line));
  expect(thoughtRows.length).toBeGreaterThanOrEqual(2);
  expect(thoughtRows[0].startsWith("  ╭─  ")).toBe(true);
  for (const row of thoughtRows.slice(1, -1)) {
    expect(row.startsWith("  │   ")).toBe(true);
  }
  expect(thoughtRows.at(-1)!.startsWith("  ╰─  ")).toBe(true);
});

test("captures bounded Activity.error on failed child tool and renders it indented only when expanded", async () => {
  let turn = 0;
  respond = (_body, response) => {
    turn++;
    if (turn === 1) {
      tool(response, "read", { path: "does-not-exist-file.ts" });
      return;
    }
    answer(response, { content: "Handled missing file." });
  };
  const ctx = await makeContext();
  const result = await oracle.execute("call-tool-error", { task: "Try reading missing file" }, undefined, undefined, ctx);

  expect(result.isError).toBe(false);
  const failedCall = result.details.entries.find((e) => e.kind === "tool" && e.name === "read");
  expect(failedCall?.kind).toBe("tool");
  if (failedCall?.kind !== "tool") throw new Error("Expected tool entry");
  expect(failedCall.status).toBe("error");
  expect(failedCall.errorSummary).toBeTruthy();
  expect(failedCall.errorSummary!.length).toBeLessThanOrEqual(241);

  const colorSpy = {
    fg: (color: string, text: string) => `<${color}>${text}</${color}>`,
    bold: (text: string) => text,
  } as any;
  const detailsWithErrors: Details = {
    status: "ok",
    startedAt: 0,
    durationMs: 100,
    activity: "Complete",
    omitted: 0,
    running: 0,
    entries: [
      { kind: "tool", id: "b1", name: "bash", argsJson: JSON.stringify({ command: "false" }), status: "error", errorSummary: "\x1b[31mcommand failed\x1b[0m\nexit code 1", startedAt: 0, durationMs: 15 },
      { kind: "tool", id: "cm", name: "codemode", argsJson: JSON.stringify({ code: "await tools.read({});" }), status: "ok", startedAt: 0, durationMs: 25 },
      { kind: "tool", id: "cm/1", parentId: "cm", name: "read", argsJson: JSON.stringify({ path: "missing.ts" }), status: "error", errorSummary: "ENOENT: no such file", startedAt: 0, durationMs: 5 },
    ],
  };

  const collapsed = renderResult(
    { content: [], details: detailsWithErrors },
    { expanded: false, isPartial: false },
    colorSpy,
    { isError: false } as any,
  ).render(120).join("\n");
  expect(collapsed).not.toContain("command failed");
  expect(collapsed).not.toContain("ENOENT: no such file");

  const expanded = renderResult(
    { content: [], details: detailsWithErrors },
    { expanded: true, isPartial: false },
    colorSpy,
    { isError: false } as any,
  ).render(120).join("\n");
  expect(expanded).not.toContain("\x1b[31m");
  expect(expanded).toContain("  <error>╭─</error> <error>command failed</error>");
  expect(expanded).toContain("  <error>╰─</error> <error>exit code 1</error>");
  expect(expanded).toContain("    <error>╰─</error> <error>ENOENT: no such file</error>");
});

test("renderer replays legacy persisted Details.calls and keeps evicted-parent nested calls indented", () => {
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text } as any;

  // Legacy persisted shape (no entries/writeBoundary/uiBadge; uses calls + ctx.args.readOnly)
  const legacyDetails = {
    status: "ok",
    startedAt: 0,
    durationMs: 42,
    activity: "Complete",
    omitted: 0,
    running: 0,
    readOnly: true,
    calls: [
      { id: "t1", kind: "thinking", name: "Thinking", args: "Legacy thought", status: "ok", startedAt: 0, durationMs: 10 },
      { id: "r1", name: "read", args: JSON.stringify({ path: "legacy.ts" }), status: "error", error: "ENOENT", startedAt: 0, durationMs: 5 },
    ],
  } as unknown as Details;

  const legacyRendered = stripTerminalSequences(renderResult(
    { content: [{ type: "text", text: "Legacy handoff" }], details: legacyDetails },
    { expanded: true, isPartial: false },
    theme,
    { args: { readOnly: true }, isError: false } as any,
  ).render(100).join("\n"));
  expect(legacyRendered).toContain("Legacy thought");
  expect(legacyRendered).toContain("✗ read legacy.ts 5ms");
  expect(legacyRendered).toContain("ENOENT");
  expect(legacyRendered).toContain("⊖");

  // Evicted parent keeps nested children indented under an explicit notice instead of promoting to top-level
  const orphanDetails: Details = {
    status: "running",
    startedAt: Date.now() - 500,
    activity: "Running 1 tool…",
    omitted: 1,
    running: 1,
    entries: [
      { kind: "tool", id: "cm/1", parentId: "evicted-cm", parentEvicted: true, name: "read", argsJson: JSON.stringify({ path: "nested.ts" }), status: "running", startedAt: 0 },
    ],
  };
  const orphanRendered = stripTerminalSequences(renderResult(
    { content: [], details: orphanDetails },
    { expanded: false, isPartial: true },
    theme,
    { isError: false } as any,
  ).render(100).join("\n"));
  expect(orphanRendered).toContain("nested calls from earlier evicted parent");
  expect(orphanRendered).toContain("  … read nested.ts");
  expect(orphanRendered).not.toContain("more tools running");
});

test("oracle tool definition enforces prompt-only read-only wording, bounded description, and parallel model-only contract", () => {
  const readme = fileURLToPath(new URL("./README.md", import.meta.url));
  expect(oracle.exposure).toBe("model-only");
  expect(oracle.executionMode).toBe("parallel");
  expect(oracle.promptSnippet).toContain("neutral, evidence-based");
  expect(oracle.promptSnippet).toContain("read-only expert review");
  expect(oracle.promptGuidelines).toHaveLength(1);
  expect(oracle.promptGuidelines?.[0]).toContain("neutral, evidence-based");
  expect(oracle.promptGuidelines?.[0]).toContain("blind mode (includeParentSession: false)");
  expect(oracle.promptGuidelines?.[0]).toContain("includeParentSession: true");
  expect(oracle.description).toContain("supporting evidence, counterevidence, and alternatives");
  expect(oracle.description).toContain(readme);
  expect(oracle.description).toContain("prompt-enforced read-only");
  expect(oracle.description).toContain("unreviewed self-assessment");
  expect(oracle.description).not.toContain("Before first use");
  expect(oracle.description.replace(readme, "").length).toBeGreaterThanOrEqual(200);
  expect(oracle.description.replace(readme, "").length).toBeLessThanOrEqual(400);
  expect((oracle.parameters as any).properties.task.description).toContain("blind mode");
  expect((oracle.parameters as any).properties.task.description).toContain("context-aware mode");
  expect((oracle.parameters as any).properties).toHaveProperty("includeParentSession");
  expect((oracle.parameters as any).properties.includeParentSession.description).toContain("false (default, blind)");
  expect((oracle.parameters as any).properties.includeParentSession.description).toContain("true (context-aware)");
});

test("handles explicit includeParentSession false/true (with and without parent file) and renders Blind badge", async () => {
  initTheme("dark", false);
  const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text } as any;
  respond = (_body, response) => answer(response, { content: "Blind review: doc omits retry semantics." });
  const parentPath = join(root, "secret-parent-session.jsonl");
  const ctxWithParent = await makeContext({ parentSessionFile: parentPath });

  const blindResult = await oracle.execute(
    "call-blind",
    { task: "Review docs/design.md as a fresh reader", includeParentSession: false },
    undefined,
    undefined,
    ctxWithParent,
  );

  expect(blindResult.isError).toBe(false);
  expect(blindResult.content[0]).toEqual({ type: "text", text: "Blind review: doc omits retry semantics." });
  expect(blindResult.details.uiBadge).toBe("Blind");

  const renderedBlind = stripTerminalSequences(
    renderResult(blindResult, { expanded: true, isPartial: false }, theme, { isError: false } as any)
      .render(100)
      .join("\n"),
  );
  expect(renderedBlind).toContain("◌");

  const extractUserText = (req: any) => {
    const content = req.messages.find((m: any) => m.role === "user")?.content;
    return typeof content === "string" ? content : (content ?? []).map((part: any) => part.text ?? "").join("\n");
  };

  expect(requests).toHaveLength(1);
  const blindUserText = extractUserText(requests[0]);
  expect(blindUserText).toContain("Review docs/design.md as a fresh reader");
  expect(blindUserText).toContain("Blind review mode");
  expect(blindUserText).not.toContain(parentPath);
  expect(blindUserText).not.toContain("Parent session file:");

  // Explicit includeParentSession: true with parent file attaches the path and omits Blind badge
  const contextResult = await oracle.execute(
    "call-ctx-with-file",
    { task: "Check prior review fixes", includeParentSession: true },
    undefined,
    undefined,
    ctxWithParent,
  );
  expect(contextResult.isError).toBe(false);
  expect(contextResult.details.uiBadge).toBeUndefined();
  expect(requests).toHaveLength(2);
  const contextUserText = extractUserText(requests[1]);
  expect(contextUserText).toContain("Check prior review fixes");
  expect(contextUserText).toContain(`Parent session file: ${parentPath}`);
  expect(contextUserText).not.toContain("Blind review mode");

  // Explicit includeParentSession: true without parent file sends only the task
  const ctxWithoutParent = await makeContext();
  const noFileResult = await oracle.execute(
    "call-ctx-no-file",
    { task: "Check invariant without file", includeParentSession: true },
    undefined,
    undefined,
    ctxWithoutParent,
  );
  expect(noFileResult.isError).toBe(false);
  expect(noFileResult.details.uiBadge).toBeUndefined();
  expect(requests).toHaveLength(3);
  const noFileUserText = extractUserText(requests[2]);
  expect(noFileUserText).toContain("Check invariant without file");
  expect(noFileUserText).not.toContain("Parent session file:");
  expect(noFileUserText).not.toContain("Blind review mode");
  expect(noFileUserText).toContain("Context-aware mode was requested");
  expect(noFileUserText).toContain("no readable session file");
});

test("rejects non-boolean includeParentSession with structured error Result", async () => {
  const ctx = await makeContext();
  const result = await oracle.execute(
    "call-bad-flag",
    { task: "Check invariant", includeParentSession: "false" as unknown as boolean },
    undefined,
    undefined,
    ctx,
  );

  expect(result.isError).toBe(true);
  expect(result.details.status).toBe("error");
  expect(result.details.uiBadge).toBeUndefined();
  expect(result.content[0]).toEqual({
    type: "text",
    text: "Oracle failed: Invalid oracle includeParentSession: expected a boolean.",
  });
  expect(requests).toHaveLength(0);
});
