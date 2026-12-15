import { join } from "node:path";
import { describe, expect, test } from "vitest";
import type { ImageContent, SystemMessage, TextContent, ToolResultMessage, UserMessage } from "@earendil-works/pi-ai";
import {
  discoverAndLoadExtensions,
  ExtensionRunner,
  type ContextEvent,
  type ContextEventResult,
  type ExtensionAPI,
  type ExtensionContext,
  type ModelRegistry,
  type SessionManager,
} from "@earendil-works/pi-coding-agent";
import extension, { annotateToolDurations, formatDurationMs, formatDurationTag } from "./index.ts";

type ContextMessage = ContextEvent["messages"][number];

function makeToolResult(overrides: Partial<ToolResultMessage> = {}): ToolResultMessage {
  return {
    role: "toolResult",
    toolCallId: "call_1",
    toolName: "bash",
    content: [{ type: "text", text: "ok" }],
    isError: false,
    timestamp: 1_700_000_000_000,
    ...overrides,
  };
}

function makeUserMessage(text: string): UserMessage {
  return {
    role: "user",
    content: text,
    timestamp: 1_700_000_000_000,
  };
}

describe("formatDurationMs", () => {
  test.each([
    [0, "0ms"],
    [42.4, "42ms"],
    [999.4, "999ms"],
    [999.6, "1.0s"],
    [1_000, "1.0s"],
    [12_340, "12.3s"],
    [59_940, "59.9s"],
    [59_960, "1m 0s"],
    [60_000, "1m 0s"],
    [135_000, "2m 15s"],
    [3_599_600, "1h 0m 0s"],
    [3_661_000, "1h 1m 1s"],
  ])("formats %d ms as %s", (input, expected) => {
    expect(formatDurationMs(input)).toBe(expected);
  });

  test.each([-1, Number.NaN, Number.POSITIVE_INFINITY, Number.NEGATIVE_INFINITY])(
    "rejects invalid duration %s",
    (input) => {
      expect(() => formatDurationMs(input)).toThrow(RangeError);
    },
  );
});

describe("annotateToolDurations", () => {
  test("returns undefined when no toolResult carries a valid durationMs", () => {
    const messages: ContextMessage[] = [
      makeUserMessage("run tests"),
      makeToolResult(),
      makeToolResult({ toolCallId: "call_2", durationMs: Number.NaN }),
      makeToolResult({ toolCallId: "call_3", durationMs: -5 }),
    ];

    expect(annotateToolDurations(messages)).toBeUndefined();
  });

  test("appends a duration text block without mutating original messages", () => {
    const originalContent: TextContent[] = [{ type: "text", text: "PASS" }];
    const toolMessage = makeToolResult({ content: originalContent, durationMs: 42_300 });
    const userMessage = makeUserMessage("test");
    const messages: ContextMessage[] = [userMessage, toolMessage];

    const annotated = annotateToolDurations(messages);
    expect(annotated).toBeDefined();
    expect(annotated?.[0]).toBe(userMessage);
    expect(annotated?.[1]).not.toBe(toolMessage);
    expect((annotated?.[1] as ToolResultMessage).content).toEqual([
      { type: "text", text: "PASS" },
      { type: "text", text: "[tool duration: 42.3s]" },
    ]);
    expect(originalContent).toEqual([{ type: "text", text: "PASS" }]);
  });

  test("handles empty and image-only tool results", () => {
    const imageBlock: ImageContent = { type: "image", data: "AAAA", mimeType: "image/png" };
    const messages: ContextMessage[] = [
      makeToolResult({ toolCallId: "empty", content: [], durationMs: 120 }),
      makeToolResult({ toolCallId: "img", content: [imageBlock], durationMs: 1_500 }),
    ];

    const annotated = annotateToolDurations(messages);
    expect((annotated?.[0] as ToolResultMessage).content).toEqual([{ type: "text", text: "[tool duration: 120ms]" }]);
    expect((annotated?.[1] as ToolResultMessage).content).toEqual([
      imageBlock,
      { type: "text", text: "[tool duration: 1.5s]" },
    ]);
  });

  test("respects minDurationMs threshold", () => {
    const fast = makeToolResult({ toolCallId: "fast", durationMs: 250 });
    const slow = makeToolResult({ toolCallId: "slow", durationMs: 3_200 });

    const annotated = annotateToolDurations([fast, slow], { minDurationMs: 1_000 });
    expect(annotated?.[0]).toBe(fast);
    expect((annotated?.[1] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: "[tool duration: 3.2s]",
    });
  });

  test("summarizes nested call durations from codemode details.calls and falls back to nestedCalls", () => {
    const codemodeMsg = makeToolResult({
      toolName: "codemode",
      durationMs: 45_200,
      details: {
        calls: [
          { id: "c/1", name: "read", args: "{}", status: "ok", durationMs: 15 },
          { id: "c/2", name: "read", args: "{}", status: "ok", durationMs: 20 },
          { id: "c/3", name: "bash", args: "{}", status: "ok", durationMs: 42_100 },
          { id: "c/4", name: "bash", args: "{}", status: "ok", durationMs: 200 },
          { id: "c/5", name: "models.classify", args: "jev", status: "ok", durationMs: 2_800 },
          { id: "c/6", name: "bash", args: "{}", status: "cancelled" },
        ],
      },
      nestedCalls: {
        complete: true,
        calls: [{ id: "c/3", name: "bash", status: "ok", durationMs: 42_100 }],
      },
    });
    const genericNestedMsg = makeToolResult({
      toolName: "custom_batch",
      durationMs: 1_400,
      nestedCalls: {
        complete: true,
        calls: [
          { id: "g/1", name: "grep", status: "ok", durationMs: 400 },
          { id: "g/2", name: "find", status: "ok", durationMs: 400 },
        ],
      },
    });

    const annotated = annotateToolDurations([codemodeMsg, genericNestedMsg]);
    expect((annotated?.[0] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: "[tool duration: 45.2s; calls: bash x2 42.3s (max 42.1s), models.classify 2.8s, read x2 35ms]",
    });
    expect((annotated?.[1] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: "[tool duration: 1.4s; calls: find 400ms, grep 400ms]",
    });
  });

  test("caps nested call summary at 6 distinct tools and ignores malformed details.calls", () => {
    const manyTools = makeToolResult({
      toolName: "codemode",
      durationMs: 9_000,
      details: {
        calls: [
          { name: "t1", durationMs: 700 },
          { name: "t2", durationMs: 600 },
          { name: "t3", durationMs: 500 },
          { name: "t4", durationMs: 400 },
          { name: "t5", durationMs: 300 },
          { name: "t6", durationMs: 200 },
          { name: "t7", durationMs: 100 },
          { name: "t8", durationMs: 50 },
        ],
      },
    });
    const malformed = makeToolResult({
      toolName: "other",
      durationMs: 500,
      details: { calls: ["not-an-object", { name: "", durationMs: 10 }, { name: "x", durationMs: -1 }] },
    });

    const annotated = annotateToolDurations([manyTools, malformed]);
    expect((annotated?.[0] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: "[tool duration: 9.0s; calls: t1 700ms, t2 600ms, t3 500ms, t4 400ms, t5 300ms, t6 200ms, +2 more]",
    });
    expect((annotated?.[1] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: "[tool duration: 500ms]",
    });
  });

  test("is idempotent and keeps prefix stable as new turns append", () => {
    const firstBatch: ContextMessage[] = [
      makeUserMessage("first"),
      makeToolResult({ toolCallId: "c1", durationMs: 5_000 }),
    ];
    const annotatedOnce = annotateToolDurations(firstBatch)!;
    expect(annotateToolDurations(annotatedOnce)).toBeUndefined();

    const extended: ContextMessage[] = [
      ...firstBatch,
      makeToolResult({ toolCallId: "c2", durationMs: 12_000 }),
    ];
    const annotatedExtended = annotateToolDurations(extended)!;
    expect(annotatedExtended.slice(0, 2)).toEqual(annotatedOnce);
    expect((annotatedExtended[2] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: formatDurationTag(12_000),
    });
  });
});

describe("timing extension registration", () => {
  test("subscribes to context and returns annotated messages only when needed", () => {
    let contextHandler: ((event: ContextEvent, ctx: ExtensionContext) => ContextEventResult | undefined) | undefined;
    const api = {
      on(event: string, handler: typeof contextHandler) {
        if (event === "context") contextHandler = handler;
        return () => {};
      },
    } as unknown as ExtensionAPI;

    extension(api);
    expect(contextHandler).toBeDefined();

    const ctx = {} as ExtensionContext;
    const untouched = contextHandler!({ type: "context", messages: [makeUserMessage("hi")] }, ctx);
    expect(untouched).toBeUndefined();

    const withTiming = contextHandler!(
      { type: "context", messages: [makeToolResult({ durationMs: 18_400 })] },
      ctx,
    );
    expect((withTiming?.messages?.[0] as ToolResultMessage).content.at(-1)).toEqual({
      type: "text",
      text: "[tool duration: 18.4s]",
    });
  });

  test("loads via Pi ExtensionRunner and annotates toolResult without disturbing system messages or originals", async () => {
    const loaded = await discoverAndLoadExtensions(
      [import.meta.dirname],
      import.meta.dirname,
      join(import.meta.dirname, ".isolated-agent-dir"),
    );
    expect(loaded.errors).toEqual([]);
    expect(loaded.extensions).toHaveLength(1);

    const runner = new ExtensionRunner(
      loaded.extensions,
      loaded.runtime,
      import.meta.dirname,
      {} as SessionManager,
      {} as ModelRegistry,
    );

    const systemMessage: SystemMessage = {
      role: "system",
      content: "You are helpful.",
      timestamp: 1_700_000_000_000,
    };
    const originalTool = makeToolResult({
      content: [{ type: "text", text: "14 passed" }],
      durationMs: 65_000,
    });
    const inputMessages: ContextMessage[] = [systemMessage, makeUserMessage("test"), originalTool];

    const output = await runner.emitContext(inputMessages);
    expect(output).toHaveLength(3);
    expect(output[0]).toEqual(systemMessage);
    expect((output[2] as ToolResultMessage).content).toEqual([
      { type: "text", text: "14 passed" },
      { type: "text", text: "[tool duration: 1m 5s]" },
    ]);
    expect(originalTool.content).toEqual([{ type: "text", text: "14 passed" }]);
  });
});
