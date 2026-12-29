import { mkdtemp, rename, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, expect, test, vi } from "vitest";
import { createReadTool, SessionManager, type ExtensionToolContext } from "@earendil-works/pi-coding-agent";
import { listSessions } from "./index.ts";

let root: string;

function toolContext(cwd: string, sessionManager = SessionManager.create(cwd)): ExtensionToolContext {
  const context: Pick<ExtensionToolContext, "cwd" | "sessionManager"> = { cwd, sessionManager };
  return context as ExtensionToolContext;
}

afterEach(async () => {
  vi.unstubAllEnvs();
  if (root) await rm(root, { recursive: true, force: true });
});

test("lists only session metadata across projects, with readable paths and direct exposure", async () => {
  root = await mkdtemp(join(tmpdir(), "pi-list-sessions-"));
  vi.stubEnv("PI_CODING_AGENT_DIR", join(root, "agent"));
  const cwd = join(root, "project-a");
  const ctx = toolContext(cwd);
  expect((await listSessions.execute("empty", {}, undefined, undefined, ctx)).structuredContent).toEqual([]);

  const named = SessionManager.create(join(root, "project-a"));
  named.appendMessage({ role: "user", content: "Original request", timestamp: Date.now() });
  named.appendSessionInfo("Renamed session");
  const unnamed = SessionManager.create(join(root, "project-b"));
  unnamed.appendMessage({ role: "user", content: "Unnamed request", timestamp: Date.now() });

  const result = await listSessions.execute("list", { currentDirectoryOnly: false }, undefined, undefined, ctx);
  const readme = fileURLToPath(new URL("./README.md", import.meta.url));
  expect(listSessions.exposure).toBe("direct");
  expect(listSessions.promptSnippet).toContain("Pi sessions");
  expect(listSessions.promptGuidelines?.[0]).toContain("authorized scope");
  expect(listSessions.description).toContain(readme);
  expect(listSessions.description).not.toMatch(/before first use/i);
  expect(listSessions.description.replace(readme, "").length).toBeLessThan(350);
  expect(result.structuredContent).toHaveLength(2);
  expect(result.structuredContent).toEqual(expect.arrayContaining([
    { id: named.getSessionId(), title: "Renamed session", path: named.getSessionFile(), cwd: named.getCwd() },
    { id: unnamed.getSessionId(), title: "Unnamed request", path: unnamed.getSessionFile(), cwd: unnamed.getCwd() },
  ]));
  const content = result.content[0];
  if (content.type !== "text") throw new Error("Expected text output");
  expect(JSON.parse(content.text)).toEqual(result.structuredContent);
  const read = await createReadTool(root).execute("read", { path: named.getSessionFile()! });
  expect(read.content).toEqual(expect.arrayContaining([
    expect.objectContaining({ type: "text", text: expect.stringContaining("Original request") }),
  ]));

  const list = async (params: { query?: string; currentDirectoryOnly?: boolean; limit?: number }) =>
    (await listSessions.execute("filter", params, undefined, undefined, ctx)).structuredContent;
  const namedResult = [{ id: named.getSessionId(), title: "Renamed session", path: named.getSessionFile(), cwd: named.getCwd() }];
  const unnamedResult = [{ id: unnamed.getSessionId(), title: "Unnamed request", path: unnamed.getSessionFile(), cwd: unnamed.getCwd() }];
  expect(await list({ query: " RENAMED " })).toEqual(namedResult);
  expect(await list({ query: "request", currentDirectoryOnly: false })).toEqual(unnamedResult);
  expect(await list({ query: "Original" })).toEqual([]);
  expect(await list({})).toEqual(namedResult);
  expect(await list({ query: "   " })).toEqual(namedResult);
  expect(await list({ query: "request" })).toEqual([]);
  expect(await list({ currentDirectoryOnly: true })).toEqual(namedResult);
  expect(await list({ query: "session", currentDirectoryOnly: true })).toEqual(namedResult);
  expect(await list({ query: "request", currentDirectoryOnly: true })).toEqual([]);
  expect(await list({ currentDirectoryOnly: false, limit: 1 })).toHaveLength(1);
  const parentCtx = toolContext(root);
  expect((await listSessions.execute("parent-directory", { currentDirectoryOnly: true },
    undefined, undefined, parentCtx)).structuredContent).toEqual([]);
});

test("limits and compacts long session titles without changing query matching", async () => {
  root = await mkdtemp(join(tmpdir(), "pi-session-title-limit-"));
  vi.stubEnv("PI_CODING_AGENT_DIR", join(root, "agent"));
  const cwd = join(root, "project");
  const longTitle = `${"important ".repeat(40)}marker`;
  const manager = SessionManager.create(cwd);
  manager.appendMessage({ role: "user", content: longTitle, timestamp: Date.now() });

  const result = await listSessions.execute(
    "title-limit",
    { query: "marker", limit: 1 },
    undefined,
    undefined,
    toolContext(cwd),
  );
  const item = (result.structuredContent as any[])[0];
  expect(item.cwd).toBe(cwd);
  expect(item.title.length).toBeLessThanOrEqual(200);
  expect(item.title).toMatch(/…$/);
});

test("uses the active custom session directory for both scopes without falling back to default storage", async () => {
  root = await mkdtemp(join(tmpdir(), "pi-custom-session-dir-"));
  vi.stubEnv("PI_CODING_AGENT_DIR", join(root, "agent"));
  const cwd = join(root, "project-a");
  const dir = join(root, "shared");
  const makeSession = (sessionCwd: string, title: string, sessionDir?: string) => {
    const manager = SessionManager.create(sessionCwd, sessionDir);
    manager.appendMessage({ role: "user", content: title, timestamp: Date.now() });
    return { id: manager.getSessionId(), title, path: manager.getSessionFile(), cwd: manager.getCwd() };
  };
  makeSession(cwd, "Default project session");
  const current = makeSession(cwd, "Custom current project session", dir);
  const other = makeSession(join(root, "project-b"), "Custom other project session", dir);
  const nested = makeSession(join(cwd, "nested"), "Custom nested project session", dir);
  const list = async (sessionDir: string, currentDirectoryOnly?: boolean) => {
    const ctx = toolContext(cwd, SessionManager.create(cwd, sessionDir));
    return (await listSessions.execute("custom-dir", { currentDirectoryOnly }, undefined, undefined, ctx)).structuredContent;
  };

  expect(await list(dir)).toEqual([current]);
  const all = await list(dir, false);
  expect(all).toHaveLength(3);
  expect(all).toEqual(expect.arrayContaining([current, other, nested]));
  const emptyDir = join(root, "empty");
  expect(await list(emptyDir)).toEqual([]);
  expect(await list(emptyDir, false)).toEqual([]);
});

test("resolves parent IDs outside filtered results from headers, omitting unavailable parents", async () => {
  root = await mkdtemp(join(tmpdir(), "pi-session-ancestry-"));
  vi.stubEnv("PI_CODING_AGENT_DIR", join(root, "agent"));
  const parent = SessionManager.create(join(root, "parent-project"));
  parent.appendMessage({ role: "user", content: "Parent task", timestamp: Date.now() });
  const parentPath = join(root, "renamed-parent.jsonl");
  await rename(parent.getSessionFile()!, parentPath);
  const child = SessionManager.create(join(root, "child-project"), undefined, { parentSession: parentPath });
  child.appendMessage({ role: "user", content: "Child task", timestamp: Date.now() });
  const ctx = toolContext(child.getCwd(), child);
  const list = async () => (await listSessions.execute("ancestry", { query: "Child" }, undefined, undefined, ctx)).structuredContent;
  const metadata = { id: child.getSessionId(), title: "Child task", path: child.getSessionFile(), cwd: child.getCwd() };
  expect(await list()).toEqual([{ ...metadata, parentSessionId: parent.getSessionId() }]);
  await writeFile(parentPath, "invalid header\n");
  expect(await list()).toEqual([metadata]);
  await rm(parentPath);
  expect(await list()).toEqual([metadata]);
});
