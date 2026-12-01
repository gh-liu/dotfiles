import { mkdtemp, mkdir, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { ModelRuntime, SessionManager, type ExtensionFactory, type ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import { oracle, resolveOracleConfig } from "./oracle.ts";
import { runSubagent } from "./runner.ts";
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
  expect(() => resolveOracleConfig(root, agentDir, false)).toThrow(/Failed to parse global settings\.json/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    oracle: { model: "fixture/oracle-model", thinkingLevel: "medium" },
  }));
  await mkdir(join(root, ".pi"), { recursive: true });
  await writeFile(join(root, ".pi", "settings.json"), "{ broken project json");

  expect(resolveOracleConfig(root, agentDir, false)).toEqual({
    model: "fixture/oracle-model",
    thinkingLevel: "medium",
  });
  expect(() => resolveOracleConfig(root, agentDir, true)).toThrow(/Failed to parse project settings\.json/);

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
  expect(result.content[0]).toEqual({ type: "text", text: "Observed bash output." });
  const toolResultMsg = requests[1].messages.find((m: any) => m.role === "tool");
  expect(JSON.stringify(toolResultMsg)).toContain("oracle-bash-ok");
});
