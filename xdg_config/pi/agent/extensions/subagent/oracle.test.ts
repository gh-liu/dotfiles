import { homedir } from "node:os";
import { mkdtemp, mkdir, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { initTheme, ModelRuntime, SessionManager, type ExtensionFactory, type ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import { Container } from "@earendil-works/pi-tui";
import { oracle, resolveOracleConfig } from "./oracle.ts";
import { renderResult } from "./renderer.ts";
import { runSubagent, type Details } from "./runner.ts";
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

test("inherits parent model and thinkingLevel when oracle config is empty, injects parent session file, and exposes read-only + bash + codemode", async () => {
  respond = (_body, response) => answer(response, { content: "Oracle advice: invariant holds." });
  const parentPath = join(root, "parent-session.jsonl");
  const ctx = await makeContext({ parentSessionFile: parentPath });

  const result = await oracle.execute("call-1", { task: "Check invariant in foo.ts" }, undefined, undefined, ctx);

  expect(result.isError).toBe(false);
  expect(result.content[0]).toEqual({ type: "text", text: "Oracle advice: invariant holds." });
  expect(result.details.effectiveModel).toBe("fixture/parent-model");
  expect(result.details.requestedThinking).toBe("low");
  expect(result.details.readOnly).toBe(true);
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
  expect(userText).toContain(`Parent session file: ${parentPath}`);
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
    oracle: { model: "fixture/oracle-model", thinkingLevel: "xhigh" },
  }));
  await mkdir(join(root, ".pi"), { recursive: true });
  await writeFile(join(root, ".pi", "settings.json"), JSON.stringify({
    oracle: { model: "fixture/parent-model" },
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
    oracle: { thinkingLevel: "turbo" },
  }));
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Invalid oracle\.thinkingLevel in global settings\.json/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    oracle: { model: "   " },
  }));
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Invalid oracle\.model in global settings\.json/);

  for (const badModel of ["gpt-6.2", "fixture/", "/oracle-model"]) {
    await writeFile(join(agentDir, "settings.json"), JSON.stringify({
      oracle: { model: badModel },
    }));
    expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Invalid oracle\.model in global settings\.json/);
  }

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    oracle: { thinking: "xhigh" },
  }));
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Unknown oracle setting key\(s\) in global settings\.json: thinking/);
});

test("surfaces JSON parse errors in global or trusted project settings.json and ignores untrusted project errors", async () => {
  await writeFile(join(agentDir, "settings.json"), "{ invalid json");
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Failed to load global settings\.json/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    oracle: { model: "fixture/oracle-model", thinkingLevel: "medium" },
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
    oracle: { thinkingLevel: "xhigh" },
  }));
  expect(resolveOracleConfig(root, agentDir, true)).toEqual({
    model: "fixture/oracle-model",
    thinkingLevel: "xhigh",
  });
});

test("oracle.execute returns structured error Result on invalid config or empty task", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    oracle: { thinking: "xhigh" },
  }));
  const ctx = await makeContext();

  const badConfig = await oracle.execute("call-bad-cfg", { task: "Review diff" }, undefined, undefined, ctx);
  expect(badConfig.isError).toBe(true);
  expect(badConfig.details.status).toBe("error");
  expect(badConfig.details.readOnly).toBe(true);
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
  expect(cancelledBeforeConfig.content[0]).toEqual({ type: "text", text: "Oracle cancelled." });

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ oracle: {} }));
  const emptyTask = await oracle.execute("call-empty", { task: "   " }, undefined, undefined, ctx);
  expect(emptyTask.isError).toBe(true);
  expect(emptyTask.details.status).toBe("error");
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
    const skipped = await runSubagent(
      { description: "abort-before-bind", task: "noop", readOnly: true },
      midInitAbort.signal,
      undefined,
      ctx,
      { extensionFactories: [hangingExt], bindExtensions: true, extensionShutdownTimeoutMs: 50, errorLabel: "Oracle" },
    );
    expect(appendSpy).toHaveBeenCalledTimes(1);
    expect(skipped.details.status).toBe("cancelled");
    expect(shutdownCount).toBe(0);
  } finally {
    appendSpy.mockRestore();
  }

  respond = (_body, response) => answer(response, { content: "Done." });
  const started = Date.now();
  const boundedShutdown = await runSubagent(
    { description: "bounded-shutdown", task: "say done", readOnly: true },
    undefined,
    undefined,
    ctx,
    { extensionFactories: [hangingExt], bindExtensions: true, extensionShutdownTimeoutMs: 50, errorLabel: "Oracle" },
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

test("falls back safely from Markdown to plain Text when global theme is uninitialized", () => {
  // Runs before initTheme() is called in this test file.
  const theme = { fg: (_color: string, text: string) => text } as any;
  const details: Details = {
    status: "ok", startedAt: 0, durationMs: 500, activity: "Complete", calls: [], omitted: 0, running: 0,
  };
  const rendered = renderResult(
    { content: [{ type: "text", text: "### Heading\n**Bold**" }], details },
    { expanded: true, isPartial: false },
    theme,
    { isError: false } as any,
  ).render(80).join("\n");
  expect(rendered).toContain("### Heading");
  expect(rendered).toContain("**Bold**");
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
    readOnly: true,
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
    calls: [
      { id: "c1", name: "bash", args: JSON.stringify({ command: "git diff --cached" }), status: "ok", startedAt: 0, durationMs: 142 },
      { id: "c2", name: "read", args: JSON.stringify({ path: `${home}/tools/..env`, offset: 10, limit: 20 }), status: "ok", startedAt: 0, durationMs: 12 },
      { id: "c3", name: "ls", args: JSON.stringify({}), status: "ok", startedAt: 0, durationMs: 3 },
      { id: "c4", name: "grep", args: JSON.stringify({ pattern: "drainErrors", path: "  " }), status: "ok", startedAt: 0, durationMs: 4 },
      { id: "c5", name: "read", args: JSON.stringify({ path: home, offset: 10, limit: 0 }), status: "ok", startedAt: 0, durationMs: 2 },
      { id: "cm1", name: "codemode", args: JSON.stringify({ code: "await tools.read({});\nawait tools.grep({});" }), argsTruncated: true, status: "ok", startedAt: 0, durationMs: 39 },
      { id: "cm1/1", parentId: "cm1", name: "read", args: JSON.stringify({ path: `${home}/tools/foo.ts` }), status: "ok", startedAt: 0, durationMs: 4 },
      { id: "cm1/2", parentId: "cm1", name: "read", args: JSON.stringify({ path: `${home}/tools/bar.ts` }), status: "ok", startedAt: 0, durationMs: 3 },
      { id: "cm1/3", parentId: "cm1", name: "grep", args: JSON.stringify({ pattern: "x", path: `${home}/other/src` }), status: "ok", startedAt: 0, durationMs: 5 },
      { id: "cm2", name: "codemode", args: JSON.stringify({ code: "// @options: {\"timeout_ms\": 1000}\n// Score options\nreturn 1;" }), codeLines: 3, status: "ok", startedAt: 0, durationMs: 59_950 },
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
  const collapsed = collapsedComp.render(120).join("\n");
  expect(collapsed).toContain("✓ bash $ git diff --cached 142ms");
  expect(collapsed).toContain("✓ read ..env:10-29 12ms");
  expect(collapsed).toContain("✓ ls . 3ms");
  expect(collapsed).toContain("✓ grep /drainErrors/ 4ms");
  expect(collapsed).not.toContain("in  ");
  expect(collapsed).toContain("✓ read ~:10+ 2ms");
  expect(collapsed).toContain("✓ codemode (read ×2, grep) 39ms");
  expect(collapsed).not.toContain("foo.ts");
  expect(collapsed).toContain("✓ codemode Score options 1m 0s");
  expect(collapsed).toContain("Read-only · Thinking xhigh · 6 tools · ↑1.5k ↓320 · 2.4k cached · $0.04 · Took 2m 22s");
  expect(collapsed).not.toContain("Child session:");

  // Expanded view shows indented nested calls, script body, Markdown output, and still hides Child session on success
  const expanded = renderResult(
    { content: [{ type: "text", text: "### Summary\n**All checks passed**" }], details },
    { expanded: true, isPartial: false },
    theme,
    { isError: false } as any,
  ).render(120).join("\n");
  expect(expanded).toContain("  ✓ read foo.ts 4ms");
  expect(expanded).toContain("  ✓ grep /x/ in ~/other/src 5ms");
  expect(expanded).toContain("await tools.read({});");
  expect(expanded).toContain("script shortened; see child session");
  expect(expanded).toContain("Summary");
  expect(expanded).toContain("All checks passed");
  expect(expanded).not.toContain("**All checks passed**");
  expect(expanded).not.toContain("Child session:");

  // Child session appears on error or omitted > 0; tiny cost avoids scientific notation
  const errorDetails: Details = {
    ...details,
    status: "error",
    usage: { ...details.usage!, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0.00001 } },
  };
  const errored = renderResult(
    { content: [{ type: "text", text: "**Error text**" }], details: errorDetails },
    { expanded: true, isPartial: false },
    theme,
    { isError: true } as any,
  ).render(120).join("\n");
  expect(errored).toContain("**Error text**");
  expect(errored).toContain("<$0.0001");
  expect(errored).toContain("Child session: /tmp/oracle-session.jsonl");
});

test("streams details.usage during tool execution and preserves valid JSON when tool args exceed 2 KiB", async () => {
  const bigCommand = `sleep 0.35 && echo ${"a".repeat(2500)}`;
  let turn = 0;
  respond = (_body, response) => {
    turn++;
    if (turn === 1) {
      tool(response, "bash", { command: bigCommand }, { prompt_tokens: 100, completion_tokens: 20, total_tokens: 120 });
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
  const bashCall = result.details.calls.find((c) => c.name === "bash");
  expect(bashCall?.argsTruncated).toBe(true);
  expect(() => JSON.parse(bashCall!.args)).not.toThrow();
});
