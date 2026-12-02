import { describe, expect, test, vi } from "vitest";
import type { Usage } from "@earendil-works/pi-ai";
import type { ExtensionAPI, ExtensionContext, SessionEntry } from "@earendil-works/pi-coding-agent";
import {
  createSnapshotStore,
  isUsingSubscription,
  readAutoCompact,
  summarizeUsage,
} from "./snapshot.ts";

function makeUsage(input: number, output: number, cost: number, cacheRead = 0, cacheWrite = 0): Usage {
  return {
    input,
    output,
    cacheRead,
    cacheWrite,
    totalTokens: input + output + cacheRead + cacheWrite,
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: cost },
  };
}

function usageEntry(kind: string, value: Usage): SessionEntry {
  return {
    type: "usage",
    id: kind,
    parentId: null,
    timestamp: "2026-01-01T00:00:00.000Z",
    kind,
    provider: "other-provider",
    model: "other-model",
    usage: value,
  };
}

function assistantEntry(value: Usage): SessionEntry {
  return {
    type: "message",
    id: "assistant",
    parentId: null,
    timestamp: "2026-01-01T00:00:00.000Z",
    message: {
      role: "assistant",
      content: [],
      api: "anthropic-messages",
      provider: "example",
      model: "model",
      usage: value,
      stopReason: "stop",
      timestamp: 0,
    },
  };
}

describe("summarizeUsage", () => {
  test("counts standalone usage of any kind without inventing an assistant cache hit", () => {
    const summary = summarizeUsage([
      usageEntry("cache_warm", makeUsage(0, 0, 0.015, 50_000)),
      usageEntry("future-background-operation", { ...makeUsage(120, 30, 0.025), reasoning: 10 }),
    ]);
    expect(summary).toEqual({
      input: 120,
      output: 30,
      cacheHit: undefined,
      cost: 0.04,
      usageAvailable: true,
      costAvailable: true,
    });
  });

  test("sums all entry sources and tracks only the latest assistant cache hit", () => {
    const base = { id: "summary", parentId: null, timestamp: "2026-01-01T00:00:00.000Z" };
    const entries: SessionEntry[] = [
      assistantEntry(makeUsage(10, 1, 0.001, 90)),
      assistantEntry(makeUsage(20, 2, 0.002, 60, 20)), // Latest prompt is 60% cached.
      {
        ...base,
        type: "message",
        message: {
          role: "toolResult",
          toolCallId: "tool",
          toolName: "test",
          content: [],
          isError: false,
          timestamp: 0,
          usage: makeUsage(30, 3, 0.003),
        },
      },
      { ...base, type: "compaction", summary: "", firstKeptEntryId: "assistant", tokensBefore: 100, usage: makeUsage(40, 4, 0.004) },
      { ...base, type: "branch_summary", fromId: "assistant", summary: "", usage: makeUsage(50, 5, 0.005) },
      usageEntry("cache_warm", makeUsage(60, 6, 0.006, 900)),
    ];

    const summary = summarizeUsage(entries);
    expect(summary.input).toBe(210);
    expect(summary.output).toBe(21);
    expect(summary.cost).toBeCloseTo(0.021, 6);
    expect(summary.cacheHit).toBeCloseTo(60, 6);

    // Zero-prompt latest assistant clears cacheHit even if followed by standalone usage.
    const cleared = summarizeUsage([
      ...entries,
      assistantEntry(makeUsage(0, 0, 0)),
      usageEntry("cache_warm", makeUsage(0, 0, 0.015, 50_000)),
    ]);
    expect(cleared.cacheHit).toBeUndefined();
  });

  test("guards non-finite and missing cache fields", () => {
    const infiniteCache = {
      input: 100,
      output: 20,
      cacheRead: Number.POSITIVE_INFINITY,
      cacheWrite: 0,
      totalTokens: 120,
      cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0.01 },
    };
    expect(summarizeUsage([assistantEntry(infiniteCache)]).cacheHit).toBe(0);

    const missingCacheWrite = {
      input: 100,
      output: 20,
      cacheRead: 100,
      cacheWrite: undefined as unknown as number,
      totalTokens: 220,
      cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0.01 },
    };
    expect(summarizeUsage([assistantEntry(missingCacheWrite)]).cacheHit).toBe(50);
  });
});

describe("isUsingSubscription and readAutoCompact", () => {
  test("identifies only known subscription-backed providers", () => {
    const makeCtx = (opts: { provider?: string; oauth?: boolean; subscriptionAuth?: boolean }) =>
      ({
        model: opts.provider ? { provider: opts.provider, id: "m", contextWindow: 100_000 } : undefined,
        modelRegistry: {
          isUsingOAuth: () => opts.oauth ?? false,
          getProvider: () => ({
            auth: { oauth: opts.subscriptionAuth ? { isSubscription: true } : undefined },
          }),
        },
      }) as unknown as ExtensionContext;

    expect(isUsingSubscription(makeCtx({}))).toBe(false);
    expect(isUsingSubscription(makeCtx({ provider: "example", oauth: true }))).toBe(false);
    expect(isUsingSubscription(makeCtx({ provider: "example", oauth: true, subscriptionAuth: true }))).toBe(true);
    expect(isUsingSubscription(makeCtx({ provider: "kimi-coding" }))).toBe(true);
  });

  test("reads compaction.enabled from pi.getSettings() with safe fallback when runtime throws", () => {
    const makePi = (compaction?: { enabled?: boolean }) =>
      ({ getSettings: () => ({ compaction }) }) as unknown as ExtensionAPI;

    expect(readAutoCompact(makePi(undefined))).toBe(true);
    expect(readAutoCompact(makePi({}))).toBe(true);
    expect(readAutoCompact(makePi({ enabled: true }))).toBe(true);
    expect(readAutoCompact(makePi({ enabled: false }))).toBe(false);

    const throwingPi = {
      getSettings: () => { throw new Error("Extension runtime invalidated"); },
    } as unknown as ExtensionAPI;
    expect(readAutoCompact(throwingPi, false)).toBe(false);
    expect(readAutoCompact(throwingPi, true)).toBe(true);
  });
});

describe("createSnapshotStore", () => {
  test("refreshes usage on every refresh even when leafId repeats, and keeps peek() side-effect free", () => {
    let entries: SessionEntry[] = [assistantEntry(makeUsage(10, 2, 0.001, 90))];
    let autoCompact = true;
    let invalidated = false;
    const getEntries = vi.fn(() => entries);
    const getSettings = vi.fn(() => {
      if (invalidated) throw new Error("Extension runtime invalidated");
      return { compaction: { enabled: autoCompact } };
    });

    const ctx = {
      model: { provider: "example", id: "model-a", contextWindow: 100_000 },
      sessionManager: {
        getSessionId: () => "session-1",
        getLeafId: () => "leaf-1",
        getEntries,
      },
      modelRegistry: {
        isUsingOAuth: () => false,
        getProvider: () => undefined,
      },
      getContextUsage: () => ({ percent: 15, contextWindow: 100_000, tokens: 15_000 }),
    } as unknown as ExtensionContext;

    const pi = {
      getSessionName: () => "demo",
      getThinkingLevel: () => "medium",
      getSettings,
    } as unknown as ExtensionAPI;

    const store = createSnapshotStore();
    expect(store.peek()).toBeUndefined();

    const first = store.refresh(pi, ctx);
    expect(first.input).toBe(10);
    expect(first.autoCompact).toBe(true);
    expect(getEntries).toHaveBeenCalledTimes(1);
    expect(getSettings).toHaveBeenCalledTimes(1);

    // peek() returns the cached snapshot without touching getEntries() or getSettings().
    expect(store.peek()).toBe(first);
    expect(getEntries).toHaveBeenCalledTimes(1);
    expect(getSettings).toHaveBeenCalledTimes(1);

    // resolve() updates live autoCompact without re-scanning session entries.
    autoCompact = false;
    expect(store.resolve(pi, ctx).autoCompact).toBe(false);
    expect(getEntries).toHaveBeenCalledTimes(1);
    expect(getSettings).toHaveBeenCalledTimes(2);

    // If the extension runtime becomes invalidated, resolve() preserves last known autoCompact.
    invalidated = true;
    expect(store.resolve(pi, ctx).autoCompact).toBe(false);

    // Background usage followed by navigating back to the same leafId is still picked up on refresh().
    invalidated = false;
    entries = [...entries, usageEntry("cache_warm", makeUsage(25, 5, 0.005))];
    const refreshed = store.refresh(pi, ctx);
    expect(refreshed.input).toBe(35);
    expect(refreshed.output).toBe(7);
    expect(getEntries).toHaveBeenCalledTimes(2);

    store.clear();
    expect(store.peek()).toBeUndefined();
  });
});
