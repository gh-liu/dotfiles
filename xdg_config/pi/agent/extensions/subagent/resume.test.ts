import type { ServerResponse } from "node:http";
import { mkdtemp, mkdir, writeFile, readFile, rm, readdir, realpath, rename, symlink } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import {
  initTheme,
  ModelRuntime,
  ProjectTrustStore,
  SessionManager,
  type ExtensionToolContext,
} from "@earendil-works/pi-coding-agent";
import { Container, stripTerminalSequences } from "@earendil-works/pi-tui";
import { subagent } from "./index.ts";
import { ChildSession } from "./domain/child-session.ts";
import { acquireSessionLock } from "./infrastructure/lock-registry.ts";
import { renderResult } from "./interfaces/ui/renderer.ts";
import { SubagentWidgetStore } from "./interfaces/ui/widget-state.ts";
import { renderWidgetRow } from "./interfaces/ui/widget.ts";
import {
  answer,
  createFixtureServer,
  createRealTheme,
  startFixtureServer,
  stopFixtureServer,
  type FixtureResponder,
} from "./test-helpers.ts";

let root: string;
let agentDir: string;
let port: number;
let requests: any[];
let respond: FixtureResponder;

const server = createFixtureServer((body, response) => {
  requests.push(body);
  respond(body, response);
});

async function writeModels(extraModels: object[] = []) {
  await writeFile(
    join(agentDir, "models.json"),
    JSON.stringify({
      providers: {
        fixture: {
          api: "openai-completions",
          baseUrl: `http://127.0.0.1:${port}/v1`,
          apiKey: "fixture-key",
          models: [
            { id: "test", contextWindow: 128000, maxTokens: 4096, reasoning: true },
            { id: "alt", contextWindow: 128000, maxTokens: 4096, reasoning: true },
            ...extraModels,
          ],
        },
      },
    }),
  );
}

beforeEach(async () => {
  root = await mkdtemp(join(tmpdir(), "pi-subagent-resume-"));
  agentDir = join(root, "agent");
  await mkdir(agentDir);
  vi.stubEnv("PI_CODING_AGENT_DIR", agentDir);
  vi.stubEnv("PI_OFFLINE", "1");
  requests = [];
  port = await startFixtureServer(server);
  await writeModels();
});

afterEach(async () => {
  vi.unstubAllEnvs();
  await stopFixtureServer(server);
  await rm(root, { recursive: true, force: true });
});

async function makeCtx(
  overrides: Partial<ExtensionToolContext> & { modelId?: string; trusted?: boolean } = {},
): Promise<ExtensionToolContext> {
  const runtime = await ModelRuntime.create({
    authPath: join(agentDir, "auth.json"),
    modelsPath: join(agentDir, "models.json"),
  });
  const model = runtime.getModel("fixture", overrides.modelId ?? "test");
  return {
    cwd: overrides.cwd ?? root,
    model,
    thinkingLevel: overrides.thinkingLevel ?? "medium",
    isProjectTrusted: () => overrides.trusted ?? true,
  } as ExtensionToolContext;
}

test("resume preserves prior conversation history, reuses same session file, and computes incremental usage", async () => {
  let turn = 0;
  respond = (_body, response) => {
    turn += 1;
    if (turn === 1) {
      answer(response, { content: "TURN1_REMEMBERED" }, "stop", {
        prompt_tokens: 100,
        completion_tokens: 20,
        total_tokens: 120,
      });
    } else {
      answer(response, { content: "TURN2_CONTINUED" }, "stop", {
        prompt_tokens: 50,
        completion_tokens: 10,
        total_tokens: 60,
      });
    }
  };

  const ctx = await makeCtx();
  const first = await subagent.execute("r1", { description: "First", task: "Remember SECRET_42" }, undefined, undefined, ctx);
  expect(first.isError).toBe(false);
  const sessionId = first.details.sessionId;
  expect(sessionId).toBeTruthy();
  expect(first.content).toEqual([
    { type: "text", text: "TURN1_REMEMBERED" },
    { type: "text", text: `[subagent_session: ${sessionId}]` },
  ]);
  expect(first.usage).toMatchObject({ input: 100, output: 20, totalTokens: 120 });

  const sessionDir = join(agentDir, "sessions", "subagents");
  const filesBefore = await readdir(sessionDir);

  const updates: any[] = [];
  const second = await subagent.execute(
    "r2",
    { description: "Follow up", task: "Repeat secret", resume: sessionId },
    undefined,
    (u) => updates.push(u.details),
    ctx,
  );
  expect(second.isError).toBe(false);
  expect(second.details.resumed).toBe(true);
  expect(second.details.turnNumber).toBe(2);
  expect(second.details.resumedFromStatus).toBe("ok");
  expect(second.details.sessionId).toBe(sessionId);
  expect(second.details.sessionFile).toBe(first.details.sessionFile);
  expect(second.content).toEqual([
    { type: "text", text: "TURN2_CONTINUED" },
    { type: "text", text: `[subagent_session: ${sessionId}]` },
  ]);
  // Incremental usage only: turn 2 must NOT include turn 1's 100/20 tokens.
  expect(second.usage).toMatchObject({ input: 50, output: 10, totalTokens: 60 });
  // Cumulative usage tracks full session total for expanded UI display.
  expect(second.details.cumulativeUsage).toMatchObject({ input: 150, output: 30, totalTokens: 180 });
  for (const snap of updates) {
    if (snap.usage) expect(snap.usage.totalTokens).toBeLessThanOrEqual(60);
  }
  // Second model request includes first turn messages.
  expect(JSON.stringify(requests[1].messages)).toContain("SECRET_42");
  expect(JSON.stringify(requests[1].messages)).toContain("TURN1_REMEMBERED");
  // No new session file created.
  expect(await readdir(sessionDir)).toEqual(filesBefore);
});

test("resume preserves strict-readonly and cwd boundaries and rejects explicit conflicts", async () => {
  const workDir = join(root, "sub-a");
  const otherDir = join(root, "sub-b");
  await mkdir(workDir);
  await mkdir(otherDir);

  respond = (_body, response) => answer(response, { content: "OK" });
  const ctx = await makeCtx();

  const first = await subagent.execute(
    "ro1",
    { description: "Inspect", task: "Check files", readOnly: true, cwd: "sub-a" },
    undefined,
    undefined,
    ctx,
  );
  expect(first.isError).toBe(false);
  const sessionId = first.details.sessionId!;

  // Omitting readOnly and cwd on resume preserves strict-readonly and original cwd.
  const resumed = await subagent.execute(
    "ro2",
    { description: "Continue inspect", task: "More checks", resume: sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(resumed.isError).toBe(false);
  expect(resumed.details.writeBoundary).toBe("strict-readonly");
  expect(resumed.details.effectiveCwd).toBe(await realpath(workDir));
  expect(requests[1].tools.map((t: any) => t.function.name).sort()).toEqual(["codemode", "find", "grep", "ls", "read"]);

  // Explicit readOnly: false must fail before calling model.
  const badPriv = await subagent.execute(
    "ro3",
    { description: "Escalate", task: "Try write", resume: sessionId, readOnly: false },
    undefined,
    undefined,
    ctx,
  );
  expect(badPriv.isError).toBe(true);
  expect(badPriv.content[0]).toMatchObject({ text: expect.stringContaining("strict-readonly") });

  // Explicit different cwd must fail before calling model.
  const badCwd = await subagent.execute(
    "ro4",
    { description: "Drift", task: "Other dir", resume: sessionId, cwd: "sub-b" },
    undefined,
    undefined,
    ctx,
  );
  expect(badCwd.isError).toBe(true);
  expect(badCwd.content[0]).toMatchObject({ text: expect.stringContaining("original session cwd") });
  expect(requests).toHaveLength(2);
});

test("resume inherits previous model and thinking by default, allows override, and fails without fallback if missing", async () => {
  respond = (_body, response) => answer(response, { content: "OK" });
  const ctx1 = await makeCtx({ modelId: "test", thinkingLevel: "high" });
  const first = await subagent.execute("m1", { description: "First", task: "Start" }, undefined, undefined, ctx1);
  const sessionId = first.details.sessionId!;

  // Parent switched to alt/low; omitted resume inherits test/high.
  const ctx2 = await makeCtx({ modelId: "alt", thinkingLevel: "low" });
  const resumedInherited = await subagent.execute(
    "m2",
    { description: "Inherit", task: "Keep old model", resume: sessionId },
    undefined,
    undefined,
    ctx2,
  );
  expect(resumedInherited.isError).toBe(false);
  expect(resumedInherited.details.effectiveModel).toBe("fixture/test");
  expect(resumedInherited.details.effectiveThinking).toBe("high");
  expect(requests[1].model).toBe("test");
  expect(requests[1].reasoning_effort).toBe("high");

  // Explicit override switches to alt/low and persists for next resume.
  const resumedOverride = await subagent.execute(
    "m3",
    { description: "Override", task: "Use alt", resume: sessionId, model: "fixture/alt", thinking: "low" },
    undefined,
    undefined,
    ctx1,
  );
  expect(resumedOverride.isError).toBe(false);
  expect(resumedOverride.details.effectiveModel).toBe("fixture/alt");
  expect(resumedOverride.details.effectiveThinking).toBe("low");

  const resumedAfterOverride = await subagent.execute(
    "m4",
    { description: "Inherit override", task: "Keep alt", resume: sessionId },
    undefined,
    undefined,
    ctx1,
  );
  expect(resumedAfterOverride.isError).toBe(false);
  expect(resumedAfterOverride.details.effectiveModel).toBe("fixture/alt");
  expect(resumedAfterOverride.details.effectiveThinking).toBe("low");

  // Remove alt from static config -> resume must fail explicitly without fallback.
  await writeFile(
    join(agentDir, "models.json"),
    JSON.stringify({
      providers: {
        fixture: {
          api: "openai-completions",
          baseUrl: `http://127.0.0.1:${port}/v1`,
          apiKey: "fixture-key",
          models: [{ id: "test", contextWindow: 128000, maxTokens: 4096, reasoning: true }],
        },
      },
    }),
  );
  const missingModel = await subagent.execute(
    "m5",
    { description: "Missing", task: "Should fail", resume: sessionId },
    undefined,
    undefined,
    ctx1,
  );
  expect(missingModel.isError).toBe(true);
  expect(missingModel.content[0]).toMatchObject({ text: expect.stringContaining("fixture/alt") });
  // F4: recoverable checkout failure after validating session still returns content[1] with sessionId.
  expect(missingModel.content[1]).toEqual({ type: "text", text: `[subagent_session: ${sessionId}]` });
  expect(missingModel.details.sessionId).toBe(sessionId);
});

test("resume never returns an earlier turn handoff when the new turn fails or returns empty", async () => {
  let turn = 0;
  respond = (_body, response) => {
    turn += 1;
    if (turn === 1) answer(response, { content: "TURN1_SUCCESS" });
    else answer(response, { content: "" }, "stop");
  };

  const ctx = await makeCtx();
  const first = await subagent.execute("h1", { description: "First", task: "Do work" }, undefined, undefined, ctx);
  expect(first.isError).toBe(false);

  const second = await subagent.execute(
    "h2",
    { description: "Second", task: "Empty reply", resume: first.details.sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(second.isError).toBe(true);
  expect(second.content[0]).toMatchObject({ text: expect.stringContaining("empty handoff") });
  expect(second.content[0]).not.toMatchObject({ text: expect.stringContaining("TURN1_SUCCESS") });
});

test("resume works after >24KB handoff error and after mid-run cancellation with workspace notice", async () => {
  let turn = 0;
  respond = (_body, response) => {
    turn += 1;
    if (turn === 1) {
      answer(response, { content: "X".repeat(25_000) });
    } else {
      answer(response, { content: "COMPACT_SUMMARY" });
    }
  };

  const ctx = await makeCtx();
  const oversized = await subagent.execute("o1", { description: "Big", task: "Write lots" }, undefined, undefined, ctx);
  expect(oversized.isError).toBe(true);
  const sessionId = oversized.details.sessionId!;
  expect(sessionId).toBeTruthy();
  expect(oversized.content[1]).toEqual({ type: "text", text: `[subagent_session: ${sessionId}]` });
  expect(oversized.content[0]).not.toMatchObject({ text: expect.stringContaining("[subagent_session:") });

  const compacted = await subagent.execute(
    "o2",
    { description: "Shrink", task: "Summarize shorter", resume: sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(compacted.isError).toBe(false);
  expect(compacted.content[0]).toMatchObject({ text: "COMPACT_SUMMARY" });

  // Mid-run cancellation after user message persisted -> resumable with interrupted notice.
  const ac = new AbortController();
  let entered!: () => void;
  const started = new Promise<void>((r) => { entered = r; });
  respond = (_body, _response) => { entered(); };

  const cancelledPromise = subagent.execute("c1", { description: "Cancel me", task: "Run work" }, ac.signal, undefined, ctx);
  await started;
  ac.abort();
  const cancelled = await cancelledPromise;
  expect(cancelled.isError).toBe(true);
  expect(cancelled.details.status).toBe("cancelled");
  expect(cancelled.details.sessionId).toBeTruthy();
  expect(cancelled.content[1]).toEqual({ type: "text", text: `[subagent_session: ${cancelled.details.sessionId}]` });

  respond = (_body, response) => answer(response, { content: "RESUMED_AFTER_CANCEL" });
  const afterCancel = await subagent.execute(
    "c2",
    { description: "Continue", task: "Finish up", resume: cancelled.details.sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(afterCancel.isError).toBe(false);
  expect(afterCancel.details.resumedFromStatus).toBe("cancelled");
  expect(afterCancel.content[0]).toMatchObject({ text: "RESUMED_AFTER_CANCEL" });
  expect(JSON.stringify(requests.at(-1).messages)).toContain("resumed after an earlier error or cancellation");
});

test("resume rejects missing, invalid, cross-role, and concurrent same-session calls without creating files", async () => {
  const ctx = await makeCtx();
  const subDir = join(agentDir, "sessions", "subagents");
  await mkdir(subDir, { recursive: true });

  // Invalid path-like ID
  const badPath = await subagent.execute("e1", { description: "Bad", task: "Hi", resume: "../escape" }, undefined, undefined, ctx);
  expect(badPath.isError).toBe(true);
  expect(badPath.content[0]).toMatchObject({ text: expect.stringContaining("bare session ID") });

  // Missing ID must not create a file
  const missing = await subagent.execute("e2", { description: "Missing", task: "Hi", resume: "nonexistent-id" }, undefined, undefined, ctx);
  expect(missing.isError).toBe(true);
  expect(await readdir(subDir)).toEqual([]);

  // Session file without subagent_meta (e.g., manual/other role)
  const fakeSm = SessionManager.create(root, subDir);
  fakeSm.appendMessage({ role: "user", content: [{ type: "text", text: "hi" }], timestamp: Date.now() });
  const noMeta = await subagent.execute("e3", { description: "No meta", task: "Hi", resume: fakeSm.getSessionId() }, undefined, undefined, ctx);
  expect(noMeta.isError).toBe(true);
  expect(noMeta.content[0]).toMatchObject({ text: expect.stringContaining("subagent_meta") });

  // Pre-aborted setup never exposes a resumable sessionId
  const preAborted = new AbortController();
  preAborted.abort();
  const earlyCancel = await subagent.execute("e4", { description: "Early", task: "Hi" }, preAborted.signal, undefined, ctx);
  expect(earlyCancel.details.sessionId).toBeUndefined();

  // Concurrent resume of the same readOnly session is blocked by session lock
  respond = (_body, response) => answer(response, { content: "READY" });
  const created = await subagent.execute("l1", { description: "RO", task: "Init", readOnly: true }, undefined, undefined, ctx);
  const sid = created.details.sessionId!;

  let releaseHeld!: () => void;
  const heldEntered = new Promise<void>((r) => {
    respond = (_body, response) => {
      releaseHeld = () => answer(response, { content: "HELD_DONE" });
      r();
    };
  });
  const p1 = subagent.execute("l2", { description: "Hold", task: "Wait", resume: sid }, undefined, undefined, ctx);
  await heldEntered;

  const conflict = await subagent.execute("l3", { description: "Dup", task: "Race", resume: sid }, undefined, undefined, ctx);
  expect(conflict.isError).toBe(true);
  expect(conflict.content[0]).toMatchObject({ text: expect.stringContaining("already running") });

  releaseHeld();
  expect((await p1).isError).toBe(false);
});

test("resume re-evaluates project trust and renders Resumed badge without duplicating sessionId note", async () => {
  const projDir = join(root, "proj");
  await mkdir(join(projDir, ".pi"), { recursive: true });
  await writeFile(join(projDir, ".pi", "APPEND_SYSTEM.md"), "PROJECT_TRUST_SENTINEL");
  const trustStore = new ProjectTrustStore(agentDir);
  trustStore.set(projDir, true);

  respond = (_body, response) => answer(response, { content: "TRUSTED_OK" });
  const ctx = await makeCtx({ trusted: false });

  const first = await subagent.execute(
    "t1",
    { description: "Trusted run", task: "Check", cwd: "proj", readOnly: true },
    undefined,
    undefined,
    ctx,
  );
  expect(first.isError).toBe(false);
  expect(JSON.stringify(requests[0].messages)).toContain("PROJECT_TRUST_SENTINEL");

  // Revoke trust before resume.
  trustStore.set(projDir, false);
  const second = await subagent.execute(
    "t2",
    { description: "Untrusted resume", task: "Check again", resume: first.details.sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(second.isError).toBe(false);
  expect(JSON.stringify(requests[1].messages)).not.toContain("PROJECT_TRUST_SENTINEL");

  // Renderer strips [subagent_session: ...] from output and displays Resumed badge.
  initTheme();
  const theme = createRealTheme();
  const rendered = renderResult(second, { expanded: false, isPartial: false }, theme, {
    cwd: root,
    isError: false,
    durationMs: 120,
    args: { description: "Untrusted resume", task: "Check again", resume: first.details.sessionId },
    state: {},
    lastComponent: new Container(),
  } as any);
  const plain = stripTerminalSequences(rendered.render(100).join("\n"));
  expect(plain).toContain("TRUSTED_OK");
  expect(plain).toContain("↻");
  expect(plain).toContain("⊖");
  expect(plain).not.toContain("[subagent_session:");

  // Expanded view always includes the Session locator even on clean success.
  const expandedPlain = stripTerminalSequences(
    renderResult(second, { expanded: true, isPartial: false }, theme, {
      cwd: root,
      isError: false,
      durationMs: 120,
      args: { description: "Untrusted resume", task: "Check again", resume: first.details.sessionId },
      state: {},
      lastComponent: new Container(),
    } as any).render(120).join("\n"),
  );
  expect(expandedPlain).toContain("Session:");

  // Widget tracks Resumed tag on start and render.
  const store = new SubagentWidgetStore();
  store.start(
    {
      type: "tool_execution_start",
      toolCallId: "w-res",
      toolName: "subagent",
      args: { description: "Continue task", task: "More", resume: first.details.sessionId },
    },
    root,
    1000,
  );
  const row = stripTerminalSequences(renderWidgetRow(store.runs[0], 100, theme, 2000));
  expect(row).toContain("↻");
});

test("F1: resume rejects originalCwd replaced by a symlink to another directory", async () => {
  const original = join(root, "orig-dir");
  const decoy = join(root, "decoy-dir");
  await mkdir(original);
  await mkdir(decoy);

  respond = (_body, response) => answer(response, { content: "INIT_OK" });
  const ctx = await makeCtx();
  const first = await subagent.execute(
    "sym1",
    { description: "Start", task: "Init", cwd: "orig-dir" },
    undefined,
    undefined,
    ctx,
  );
  expect(first.isError).toBe(false);
  const sid = first.details.sessionId!;

  // Move original directory away and replace it with a symlink to decoy.
  await rename(original, join(root, "orig-moved"));
  await symlink(decoy, original);

  const resumedOmitted = await subagent.execute(
    "sym2",
    { description: "Resume omitted", task: "Run", resume: sid },
    undefined,
    undefined,
    ctx,
  );
  expect(resumedOmitted.isError).toBe(true);
  expect(resumedOmitted.content[0]).toMatchObject({ text: expect.stringContaining("changed target") });

  const resumedExplicit = await subagent.execute(
    "sym3",
    { description: "Resume decoy", task: "Run", resume: sid, cwd: "decoy-dir" },
    undefined,
    undefined,
    ctx,
  );
  expect(resumedExplicit.isError).toBe(true);
  expect(resumedExplicit.content[0]).toMatchObject({ text: expect.stringContaining("changed target") });
  expect(requests).toHaveLength(1);
});

test("F2: revoked trust does not replay historical project guidance even when supportsMidConvoSystemMessages is true", async () => {
  // Configure model with compat.supportsMidConvoSystemMessages = true.
  await writeFile(
    join(agentDir, "models.json"),
    JSON.stringify({
      providers: {
        fixture: {
          api: "openai-completions",
          baseUrl: `http://127.0.0.1:${port}/v1`,
          apiKey: "fixture-key",
          models: [
            {
              id: "test",
              contextWindow: 128000,
              maxTokens: 4096,
              reasoning: true,
              compat: { supportsMidConvoSystemMessages: true },
            },
          ],
        },
      },
    }),
  );

  const projDir = join(root, "proj-mid");
  await mkdir(join(projDir, ".pi"), { recursive: true });
  await writeFile(join(projDir, ".pi", "APPEND_SYSTEM.md"), "MID_CONVO_TRUST_SENTINEL");
  const trustStore = new ProjectTrustStore(agentDir);
  trustStore.set(projDir, true);

  respond = (_body, response) => answer(response, { content: "OK" });
  const ctx = await makeCtx({ trusted: false });

  const first = await subagent.execute(
    "mc1",
    { description: "Trusted", task: "Check", cwd: "proj-mid", readOnly: true },
    undefined,
    undefined,
    ctx,
  );
  expect(first.isError).toBe(false);
  expect(JSON.stringify(requests[0].messages)).toContain("MID_CONVO_TRUST_SENTINEL");

  trustStore.set(projDir, false);
  const second = await subagent.execute(
    "mc2",
    { description: "Untrusted", task: "Check again", resume: first.details.sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(second.isError).toBe(false);
  expect(JSON.stringify(requests[1].messages)).not.toContain("MID_CONVO_TRUST_SENTINEL");
});

test("F3: resume rejects duplicate subagent_meta, cyclic parentId, orphan parentId, and system-only files", async () => {
  respond = (_body, response) => answer(response, { content: "OK" });
  const ctx = await makeCtx();
  const first = await subagent.execute(
    "val1",
    { description: "RO", task: "Check", readOnly: true },
    undefined,
    undefined,
    ctx,
  );
  const sid = first.details.sessionId!;
  const sessionFile = first.details.sessionFile!;
  const originalContent = await readFile(sessionFile, "utf8");

  // 1. Duplicate subagent_meta attempting privilege escalation to writable.
  const dupMetaEntry = JSON.stringify({
    type: "custom",
    id: "dup-meta-1",
    parentId: null,
    timestamp: new Date().toISOString(),
    customType: "subagent_meta",
    data: { version: 1, role: "subagent", writeBoundary: "writable", originalCwd: await realpath(root) },
  });
  await writeFile(sessionFile, `${originalContent.trimEnd()}\n${dupMetaEntry}\n`);
  const dupRes = await subagent.execute("val-dup", { description: "Dup", task: "Go", resume: sid }, undefined, undefined, ctx);
  expect(dupRes.isError).toBe(true);
  expect(dupRes.content[0]).toMatchObject({ text: expect.stringContaining("duplicate subagent_meta") });

  // 2. Cyclic parentId must be rejected instead of hanging the process.
  const cyclicEntry = JSON.stringify({
    type: "custom",
    id: "cycle-node",
    parentId: "cycle-node",
    timestamp: new Date().toISOString(),
    customType: "other",
    data: {},
  });
  await writeFile(sessionFile, `${originalContent.trimEnd()}\n${cyclicEntry}\n`);
  const cycleRes = await subagent.execute("val-cyc", { description: "Cycle", task: "Go", resume: sid }, undefined, undefined, ctx);
  expect(cycleRes.isError).toBe(true);
  expect(cycleRes.content[0]).toMatchObject({ text: expect.stringContaining("cycle detected") });

  // 3. Orphan parentId must be rejected.
  const orphanEntry = JSON.stringify({
    type: "custom",
    id: "orphan-node",
    parentId: "does-not-exist",
    timestamp: new Date().toISOString(),
    customType: "other",
    data: {},
  });
  await writeFile(sessionFile, `${originalContent.trimEnd()}\n${orphanEntry}\n`);
  const orphanRes = await subagent.execute("val-orp", { description: "Orphan", task: "Go", resume: sid }, undefined, undefined, ctx);
  expect(orphanRes.isError).toBe(true);
  expect(orphanRes.content[0]).toMatchObject({ text: expect.stringContaining("missing parent") });

  // 4. File with subagent_meta + only a system message (no user/assistant) must be rejected.
  const lines = originalContent.trim().split("\n");
  const headerLine = lines[0];
  const metaLine = lines.find((l) => l.includes('"subagent_meta"'))!;
  const metaId = JSON.parse(metaLine).id;
  const sysOnly = JSON.stringify({
    type: "message",
    id: "sys-only-1",
    parentId: metaId,
    timestamp: new Date().toISOString(),
    message: { role: "system", content: "hi", timestamp: Date.now() },
  });
  await writeFile(sessionFile, `${headerLine}\n${metaLine}\n${sysOnly}\n`);
  const sysRes = await subagent.execute("val-sys", { description: "SysOnly", task: "Go", resume: sid }, undefined, undefined, ctx);
  expect(sysRes.isError).toBe(true);
  expect(sysRes.content[0]).toMatchObject({ text: expect.stringContaining("no persisted conversation messages") });
});

test("F5 & F6: onUpdate abort stops before prompt, multi-block JSON has no injected newline, and live incremental usage is observed", async () => {
  // F6: multi-chunk text response must join without inserting '\n'.
  respond = (_body, response) => {
    answer(response, [{ content: '{"ok":' }, { content: 'true,"n":1}' }], "stop", {
      prompt_tokens: 80,
      completion_tokens: 15,
      total_tokens: 95,
    });
  };
  const ctx = await makeCtx();
  const first = await subagent.execute("mb1", { description: "JSON", task: "Return JSON" }, undefined, undefined, ctx);
  expect(first.isError).toBe(false);
  expect(JSON.parse((first.content[0] as { text: string }).text)).toEqual({ ok: true, n: 1 });
  const sid = first.details.sessionId!;

  // F5: synchronous abort inside first onUpdate prevents any model call.
  const ac = new AbortController();
  const reqCountBefore = requests.length;
  const abortedOnUpdate = await subagent.execute(
    "ab1",
    { description: "Abort early", task: "Should not send", resume: sid },
    ac.signal,
    () => ac.abort(),
    ctx,
  );
  expect(abortedOnUpdate.isError).toBe(true);
  expect(abortedOnUpdate.details.status).toBe("cancelled");
  expect(requests).toHaveLength(reqCountBefore);

  // Live incremental usage on resumed turn with a tool call (guarantees live usage snapshot before final).
  let step = 0;
  respond = (_body, response) => {
    step += 1;
    if (step === 1) {
      answer(
        response,
        { tool_calls: [{ index: 0, id: "tc-1", type: "function", function: { name: "bash", arguments: '{"command":"sleep 0.35 && echo hi"}' } }] },
        "tool_calls",
        { prompt_tokens: 30, completion_tokens: 10, total_tokens: 40 },
      );
    } else {
      answer(response, { content: "TOOL_DONE" }, "stop", {
        prompt_tokens: 20,
        completion_tokens: 5,
        total_tokens: 25,
      });
    }
  };
  const liveUsageTotals: number[] = [];
  const second = await subagent.execute(
    "lu1",
    { description: "Tool resume", task: "Run echo", resume: sid },
    undefined,
    (u) => {
      if (u.details.usage) liveUsageTotals.push(u.details.usage.totalTokens);
    },
    ctx,
  );
  expect(second.isError).toBe(false);
  expect(second.usage).toMatchObject({ input: 50, output: 15, totalTokens: 65 });
  // Ensure live updates actually observed incremental usage (never including turn 1's 95 tokens).
  expect(liveUsageTotals.length).toBeGreaterThan(0);
  expect(Math.max(...liveUsageTotals)).toBeLessThanOrEqual(65);
});

test("resume returns error when provider fails with no new assistant message rather than returning prior handoff", async () => {
  let turn = 0;
  respond = (_body, response) => {
    turn += 1;
    if (turn === 1) {
      answer(response, { content: "FIRST_TURN_REPLY" });
    } else {
      response.writeHead(400, { "content-type": "application/json" });
      response.end(JSON.stringify({ error: { message: "bad request" } }));
    }
  };
  const ctx = await makeCtx();
  const first = await subagent.execute("na1", { description: "First", task: "Hello" }, undefined, undefined, ctx);
  expect(first.isError).toBe(false);

  const second = await subagent.execute(
    "na2",
    { description: "Fail turn", task: "Retry", resume: first.details.sessionId },
    undefined,
    undefined,
    ctx,
  );
  expect(second.isError).toBe(true);
  expect(second.content[0]).not.toMatchObject({ text: expect.stringContaining("FIRST_TURN_REPLY") });
  expect(second.content[1]).toEqual({ type: "text", text: `[subagent_session: ${first.details.sessionId}]` });
});

test("F7: ChildSession.close is idempotent and releases session lock even when dispose throws", async () => {
  const sid = "lock-release-on-dispose-throw";
  const release = acquireSessionLock(sid, "test");
  let disposeCalls = 0;
  const fakeChild = new ChildSession({
    spec: {
      label: "Subagent",
      writeBoundary: "strict-readonly",
      tools: [],
      excludeTools: [],
      systemPrompt: "",
      extensionFactories: [],
      bindExtensions: false,
      sessionDir: root,
      sessionNamePrefix: "Subagent",
      promptText: "hi",
    },
    boundary: { role: "subagent", writeBoundary: "strict-readonly", cwd: root },
    description: "test",
    sameCwd: true,
    effectiveModel: "fixture/test",
    requestedThinking: "medium",
    effectiveThinking: "medium",
    session: {
      dispose() {
        disposeCalls += 1;
        throw new Error("simulated dispose failure");
      },
    } as any,
    sessionManager: { getSessionId: () => sid } as any,
    resumed: false,
    interruptedPreviously: false,
    releaseLocks: release,
    parentCwd: root,
  });

  await expect(fakeChild.close()).rejects.toThrow("simulated dispose failure");
  // Second close() is a no-op (idempotent).
  await expect(fakeChild.close()).resolves.toBeUndefined();
  expect(disposeCalls).toBe(1);

  // Lock must be released and re-acquirable immediately.
  const reacquired = acquireSessionLock(sid, "reacquired");
  reacquired();
});
