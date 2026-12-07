import { createServer, type Server } from "node:http";
import { mkdtemp, mkdir, writeFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { ModelRuntime, type ExtensionAPI, type ExtensionToolContext, type ToolDefinition } from "@earendil-works/pi-coding-agent";
import registerSubagentExtension from "./index.ts";
import { explorer, resolveExplorerConfig } from "./tools/explorer.ts";
import { buildSubagentSpec } from "./tools/subagent.ts";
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
  root = await mkdtemp(join(tmpdir(), "pi-explorer-"));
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
          { id: "fast-model", contextWindow: 128000, maxTokens: 4096, reasoning: true },
        ],
      },
    },
  }));
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ retry: { enabled: false }, explorer: {} }));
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
    thinkingLevel: "medium",
    isProjectTrusted: () => opts?.trusted ?? false,
    sessionManager: {
      getSessionFile: () => opts?.parentSessionFile,
    },
  } as unknown as ExtensionToolContext;
}

function captureRegisteredTools(): Map<string, ToolDefinition<any, any>> {
  const registered = new Map<string, ToolDefinition<any, any>>();
  const pi = {
    registerTool(def: ToolDefinition<any, any>) {
      registered.set(def.name, def);
    },
    on() {},
  } as unknown as ExtensionAPI;
  registerSubagentExtension(pi);
  return registered;
}

function createLocalMcpServer(calls: Array<{ name: string; arguments: unknown }>): Server {
  return createServer((req, res) => {
    const chunks: Buffer[] = [];
    req.on("data", (chunk) => chunks.push(chunk));
    req.on("end", () => {
      if (req.method !== "POST") {
        res.statusCode = 405;
        res.end();
        return;
      }
      const message = JSON.parse(Buffer.concat(chunks).toString("utf8"));
      if (message.method === "notifications/initialized") {
        res.statusCode = 202;
        res.end();
        return;
      }
      res.setHeader("content-type", "application/json");
      if (message.method === "initialize") {
        res.end(JSON.stringify({
          jsonrpc: "2.0",
          id: message.id,
          result: {
            protocolVersion: "2025-03-26",
            capabilities: { tools: {} },
            serverInfo: { name: "local-mcp", version: "1.0.0" },
          },
        }));
        return;
      }
      if (message.method === "tools/list") {
        res.end(JSON.stringify({
          jsonrpc: "2.0",
          id: message.id,
          result: {
            tools: [{
              name: "lookup",
              description: "Look up a fact by key.",
              inputSchema: {
                type: "object",
                properties: { key: { type: "string" } },
                required: ["key"],
              },
            }],
          },
        }));
        return;
      }
      if (message.method === "tools/call") {
        calls.push({ name: message.params.name, arguments: message.params.arguments });
        res.end(JSON.stringify({
          jsonrpc: "2.0",
          id: message.id,
          result: {
            content: [{ type: "text", text: `fact:${message.params.arguments.key}=42` }],
          },
        }));
        return;
      }
      res.statusCode = 400;
      res.end(JSON.stringify({ jsonrpc: "2.0", id: message.id, error: { code: -32601, message: "Method not found" } }));
    });
  });
}

test("registers explorer via extension entrypoint, enforces explorer read-only prompt, inherits parent settings, and injects parent session file", async () => {
  const registeredTools = captureRegisteredTools();
  const registeredExplorer = registeredTools.get("explorer");
  expect(registeredExplorer).toBeDefined();

  respond = (_body, response) => answer(response, { content: "Found target at src/app.ts:42." });
  const parentPath = join(root, "parent-session.jsonl");
  const ctx = await makeContext({ parentSessionFile: parentPath });

  const result = await registeredExplorer!.execute(
    "call-1",
    { task: "Locate entrypoint for widget registration" },
    undefined,
    undefined,
    ctx,
  );

  expect(result.isError).toBe(false);
  expect(result.content[0]).toEqual({ type: "text", text: "Found target at src/app.ts:42." });
  expect(result.details.effectiveModel).toBe("fixture/parent-model");
  expect(result.details.requestedThinking).toBe("medium");
  expect(result.details.writeBoundary).toBe("advisory-readonly");
  expect(result.details.uiBadge).toBeUndefined();
  expect(result.details.sessionFile).toContain(join("sessions", "explorer"));

  expect(requests).toHaveLength(1);
  const req = requests[0];
  const toolNames = (req.tools ?? []).map((t: any) => t.function?.name);
  expect(toolNames).toEqual(expect.arrayContaining(["read", "grep", "find", "ls", "bash", "codemode"]));
  for (const forbidden of ["write", "edit", "subagent", "oracle", "explorer"]) {
    expect(toolNames).not.toContain(forbidden);
  }
  const systemMsg = req.messages.find((m: any) => m.role === "system")?.content ?? "";
  expect(systemMsg).toContain("You are the Explorer");
  expect(systemMsg).toContain("NEVER modify the filesystem");
  expect(systemMsg).not.toContain("You are the Oracle");

  const userMsg = JSON.stringify(req.messages.find((m: any) => m.role === "user")?.content);
  expect(userMsg).toContain("Locate entrypoint for widget registration");
  expect(userMsg).toContain(parentPath);
});

test("discovers and invokes a local MCP server tool through codemode", async () => {
  const mcpCalls: Array<{ name: string; arguments: unknown }> = [];
  const mcpServer = createLocalMcpServer(mcpCalls);
  const mcpPort = await startFixtureServer(mcpServer);
  try {
    await writeFile(join(agentDir, "mcp.json"), JSON.stringify({
      mcpServers: {
        local: {
          url: `http://127.0.0.1:${mcpPort}/mcp`,
          description: "Local lookup server for test.",
        },
      },
    }));

    let turn = 0;
    respond = (_body, response) => {
      turn++;
      if (turn === 1) {
        return tool(response, "codemode", {
          code: 'const ns = await describeNamespace("local"); const out = await tools.mcp__local__lookup({ key: "alpha" }); return { ns, out };',
        });
      }
      return answer(response, { content: "Verified MCP lookup: fact:alpha=42" });
    };

    const ctx = await makeContext();
    const result = await explorer.execute("call-mcp-live", { task: "Look up alpha via MCP" }, undefined, undefined, ctx);

    expect(result.isError).toBe(false);
    expect(result.content[0]).toEqual({ type: "text", text: "Verified MCP lookup: fact:alpha=42" });
    expect(mcpCalls).toEqual([{ name: "lookup", arguments: { key: "alpha" } }]);
    expect(requests).toHaveLength(2);
    const toolResultMsg = JSON.stringify(requests[1].messages);
    expect(toolResultMsg).toContain("fact:alpha=42");
  } finally {
    await stopFixtureServer(mcpServer);
  }
});

test("overrides model and thinkingLevel from global and trusted project settings.json", async () => {
  respond = (_body, response) => answer(response, { content: "Fast scan complete." });
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({
    retry: { enabled: false },
    explorer: { model: "fixture/fast-model", thinkingLevel: "low" },
  }));
  await mkdir(join(root, ".pi"), { recursive: true });
  await writeFile(join(root, ".pi", "settings.json"), JSON.stringify({
    explorer: { thinkingLevel: "minimal" },
  }));

  const untrustedCtx = await makeContext({ trusted: false });
  const untrustedResult = await explorer.execute("call-2", { task: "Scan routes" }, undefined, undefined, untrustedCtx);
  expect(untrustedResult.isError).toBe(false);
  expect(untrustedResult.details.effectiveModel).toBe("fixture/fast-model");
  expect(untrustedResult.details.requestedThinking).toBe("low");

  const trustedCtx = await makeContext({ trusted: true });
  const trustedResult = await explorer.execute("call-3", { task: "Scan routes" }, undefined, undefined, trustedCtx);
  expect(trustedResult.isError).toBe(false);
  expect(trustedResult.details.effectiveModel).toBe("fixture/fast-model");
  expect(trustedResult.details.requestedThinking).toBe("minimal");
});

test("rejects invalid explorer settings in settings.json and returns structured error on empty task", async () => {
  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ explorer: { extraKey: true } }));
  expect(() => resolveExplorerConfig(root, agentDir, false)).toThrow(/Unknown explorer setting key/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ explorer: { model: "not-a-model" } }));
  expect(() => resolveExplorerConfig(root, agentDir, false)).toThrow(/Invalid explorer\.model/);

  await writeFile(join(agentDir, "settings.json"), JSON.stringify({ explorer: { thinkingLevel: "turbo" } }));
  expect(() => resolveExplorerConfig(root, agentDir, false)).toThrow(/Invalid explorer\.thinkingLevel/);

  const ctx = await makeContext();
  const emptyTask = await explorer.execute("call-empty", { task: "   " }, undefined, undefined, ctx);
  expect(emptyTask.isError).toBe(true);
  expect(emptyTask.details.status).toBe("error");
  expect(emptyTask.content[0]).toEqual({
    type: "text",
    text: expect.stringContaining("Explorer failed: Missing explorer task."),
  });
});

test("subagent excludes explorer to prevent nested delegation", () => {
  const spec = buildSubagentSpec({ description: "Inspect", task: "Check files", readOnly: true }, agentDir);
  expect(spec.excludeTools).toContain("explorer");
});

test("explorer tool definition enforces prompt-only read-only wording, bounded description, and parallel model-only contract", () => {
  const readme = fileURLToPath(new URL("./README.md", import.meta.url));
  expect(explorer.exposure).toBe("model-only");
  expect(explorer.executionMode).toBe("parallel");
  expect(explorer.promptSnippet).toContain("read-only by instruction");
  expect(explorer.description).toContain(readme);
  expect(explorer.description).toContain("prompt-enforced read-only");
  expect(explorer.description.replace(readme, "").length).toBeLessThanOrEqual(400);
});
