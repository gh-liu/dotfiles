import { afterEach, describe, expect, it, vi } from "vitest";
import type { AssistantMessage, Model, Usage } from "@earendil-works/pi-ai";
import type { ExtensionAPI, ExtensionContext, ExtensionToolContext, ToolDefinition } from "@earendil-works/pi-coding-agent";
import registerExtract from "./index.ts";

function makeUsage(totalTokens = 42): Usage {
  return {
    input: 30,
    output: totalTokens - 30,
    cacheRead: 0,
    cacheWrite: 0,
    totalTokens,
    cost: { input: 0.001, output: 0.002, cacheRead: 0, cacheWrite: 0, total: 0.003 },
  };
}

function makeModel(provider = "magpie", id = "group/scout"): Model<any> {
  return {
    id,
    name: `${provider}/${id}`,
    api: "openai-completions",
    provider,
    baseUrl: "http://127.0.0.1:3425/v1",
    reasoning: true,
    input: ["text"],
    cost: { input: 1, output: 2, cacheRead: 0, cacheWrite: 0 },
    contextWindow: 128_000,
    maxTokens: 16_384,
  } as Model<any>;
}

function makeResponse(overrides: Partial<AssistantMessage> = {}): AssistantMessage {
  return {
    role: "assistant",
    content: [{ type: "text", text: "ok" }],
    api: "openai-completions",
    provider: "magpie",
    model: "group/scout",
    usage: makeUsage(),
    stopReason: "stop",
    timestamp: Date.now(),
    ...overrides,
  };
}

interface Deferred<T> {
  promise: Promise<T>;
  resolve: (value: T) => void;
  reject: (error: unknown) => void;
}

function deferred<T>(): Deferred<T> {
  let resolve!: (value: T) => void;
  let reject!: (error: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

interface StreamCall {
  model: Model<any>;
  context: any;
  options: any;
}

function setupHarness(options: {
  settings?: unknown;
  models?: Record<string, Model<any>>;
  sessionModel?: Model<any>;
  thinkingLevel?: ExtensionContext["thinkingLevel"];
  onStream?: (call: StreamCall) => { result: () => Promise<AssistantMessage> };
} = {}) {
  let registeredTool: ToolDefinition | undefined;
  const api = {
    registerTool(tool: ToolDefinition) {
      registeredTool = tool;
    },
    getSettings() {
      return options.settings;
    },
  } as unknown as ExtensionAPI;

  registerExtract(api);
  if (!registeredTool) throw new Error("extract tool was not registered");

  const defaultModel = makeModel();
  const models = options.models ?? { "magpie/group/scout": defaultModel };
  const calls: StreamCall[] = [];

  const ctx = {
    model: options.sessionModel,
    thinkingLevel: options.thinkingLevel ?? "off",
    modelRegistry: {
      find(provider: string, id: string) {
        return models[`${provider}/${id}`];
      },
      streamSimple(model: Model<any>, context: any, opts: any) {
        const call: StreamCall = { model, context, options: opts };
        calls.push(call);
        if (options.onStream) return options.onStream(call);
        return { result: () => Promise.resolve(makeResponse()) };
      },
    },
  } as unknown as ExtensionToolContext;

  const tool = registeredTool;
  const execute = (params: Record<string, unknown>, signal?: AbortSignal) =>
    tool.execute("call-1", params as any, signal, undefined, ctx);

  return { tool, ctx, calls, execute };
}

afterEach(() => {
  vi.useRealTimers();
});

describe("extract registration and config", () => {
  it("registers as a codemode tool with outputSchema", () => {
    const { tool } = setupHarness();
    expect(tool.name).toBe("extract");
    expect(tool.exposure).toBe("codemode");
    expect(tool.outputSchema).toBeDefined();
  });

  it("resolves model precedence: explicit > settings > session > error, preserving multi-slash IDs", async () => {
    const explicitModel = makeModel("custom", "a/b/c");
    const configuredModel = makeModel("magpie", "group/scout");
    const sessionModel = makeModel("anthropic", "claude-sonnet");
    const models = {
      "custom/a/b/c": explicitModel,
      "magpie/group/scout": configuredModel,
      "anthropic/claude-sonnet": sessionModel,
    };

    const h1 = setupHarness({
      settings: { extract: { model: "magpie/group/scout" } },
      models,
      sessionModel,
    });
    const r1 = await h1.execute({ prompt: "p", input: "i", model: "custom/a/b/c" });
    expect(r1.isError).toBeFalsy();
    expect(h1.calls[0].model).toBe(explicitModel);

    const r2 = await h1.execute({ prompt: "p", input: "i" });
    expect(r2.isError).toBeFalsy();
    expect(h1.calls[1].model).toBe(configuredModel);

    const h2 = setupHarness({ settings: {}, models, sessionModel });
    const r3 = await h2.execute({ prompt: "p", input: "i" });
    expect(r3.isError).toBeFalsy();
    expect(h2.calls[0].model).toBe(sessionModel);

    const h3 = setupHarness({ settings: {}, models: {}, sessionModel: undefined });
    const r4 = await h3.execute({ prompt: "p", input: "i" });
    expect(r4.isError).toBe(true);
    expect((r4.content[0] as any).text).toContain("no model specified");
  });

  it("rejects empty explicit model without falling back to configured or session model", async () => {
    const h = setupHarness({
      settings: { extract: { model: "magpie/group/scout" } },
      sessionModel: makeModel("anthropic", "claude"),
    });
    const res = await h.execute({ prompt: "p", input: "i", model: "" });
    expect(res.isError).toBe(true);
    expect((res.content[0] as any).text).toContain('model must be "provider/model"');
    expect(h.calls).toHaveLength(0);
  });

  it("validates extract settings at runtime and applies thinkingLevel", async () => {
    const badSettings = [
      { extract: "invalid" },
      { extract: { model: "" } },
      { extract: { model: 123 } },
      { extract: { thinkingLevel: "turbo" } },
    ];
    for (const settings of badSettings) {
      const h = setupHarness({ settings, sessionModel: makeModel() });
      const res = await h.execute({ prompt: "p", input: "i" });
      expect(res.isError).toBe(true);
      expect((res.content[0] as any).text).toContain("invalid extract settings");
      expect(h.calls).toHaveLength(0);
    }

    const hLow = setupHarness({
      settings: { extract: { model: "magpie/group/scout", thinkingLevel: "low" } },
      thinkingLevel: "high",
    });
    await hLow.execute({ prompt: "p", input: "i" });
    expect(hLow.calls[0].options.reasoning).toBe("low");

    const hOff = setupHarness({
      settings: { extract: { model: "magpie/group/scout", thinkingLevel: "off" } },
      thinkingLevel: "high",
    });
    await hOff.execute({ prompt: "p", input: "i" });
    expect(hOff.calls[0].options.reasoning).toBeUndefined();
  });
});

describe("extract concurrency, FIFO queue, and bounds", () => {
  it("caps concurrency at 4 and dispatches queued calls in FIFO order", async () => {
    const gates: Deferred<AssistantMessage>[] = [];
    const started: string[] = [];
    let active = 0;
    let peakActive = 0;

    const h = setupHarness({
      sessionModel: makeModel(),
      onStream(call) {
        active += 1;
        peakActive = Math.max(peakActive, active);
        const tag = call.context.messages[0].content.split("\n")[0];
        started.push(tag);
        const d = deferred<AssistantMessage>();
        gates.push(d);
        return {
          result: async () => {
            try {
              return await d.promise;
            } finally {
              active -= 1;
            }
          },
        };
      },
    });

    const promises = Array.from({ length: 6 }, (_, i) => h.execute({ prompt: `job-${i}`, input: "x" }));
    await Promise.resolve();
    expect(started).toEqual(["job-0", "job-1", "job-2", "job-3"]);
    expect(peakActive).toBe(4);

    gates[0].resolve(makeResponse({ content: [{ type: "text", text: "r0" }] }));
    await promises[0];
    await Promise.resolve();
    expect(started).toEqual(["job-0", "job-1", "job-2", "job-3", "job-4"]);

    gates[1].resolve(makeResponse({ content: [{ type: "text", text: "r1" }] }));
    await promises[1];
    await Promise.resolve();
    expect(started).toEqual(["job-0", "job-1", "job-2", "job-3", "job-4", "job-5"]);

    for (let i = 2; i < gates.length; i += 1) {
      gates[i].resolve(makeResponse({ content: [{ type: "text", text: `r${i}` }] }));
    }
    const results = await Promise.all(promises);
    expect(results.every((r) => !r.isError)).toBe(true);
    expect(peakActive).toBe(4);
  });

  it("enforces queue call cap and queued byte budget, restoring budget on abort", async () => {
    const gates: Deferred<AssistantMessage>[] = [];
    const h = setupHarness({
      sessionModel: makeModel(),
      onStream() {
        const d = deferred<AssistantMessage>();
        gates.push(d);
        return { result: () => d.promise };
      },
    });

    // Occupy 4 active slots
    const activePromises = Array.from({ length: 4 }, () => h.execute({ prompt: "p", input: "x" }));
    await Promise.resolve();
    expect(gates).toHaveLength(4);

    // Queue 4 calls of 4 MiB each (= 16 MiB queued budget)
    const bigInput = "a".repeat(4 * 1024 * 1024 - 16);
    const acs = Array.from({ length: 4 }, () => new AbortController());
    const queuedBig = acs.map((ac) => h.execute({ prompt: "p", input: bigInput }, ac.signal));

    // 5th large queued call exceeds 16 MiB queued byte budget
    const overflow = await h.execute({ prompt: "p", input: bigInput });
    expect(overflow.isError).toBe(true);
    expect((overflow.content[0] as any).text).toContain("queue memory budget exceeded");

    // Abort the 4 queued calls -> frees queuedBytes
    for (const ac of acs) ac.abort();
    const abortedResults = await Promise.all(queuedBig);
    expect(abortedResults.every((r) => r.isError && (r.content[0] as any).text.includes("extract cancelled"))).toBe(true);

    // Now test 32 queued call cap
    const smallAcs = Array.from({ length: 32 }, () => new AbortController());
    const queuedSmall = smallAcs.map((ac) => h.execute({ prompt: "p", input: "x" }, ac.signal));
    const overCount = await h.execute({ prompt: "p", input: "x" });
    expect(overCount.isError).toBe(true);
    expect((overCount.content[0] as any).text).toContain("queue capacity exceeded");

    for (const ac of smallAcs) ac.abort();
    await Promise.all(queuedSmall);

    for (const g of gates) g.resolve(makeResponse());
    await Promise.all(activePromises);
  });
});

describe("extract cancellation, timeout, and hung-provider recovery (H1)", () => {
  it("does not start model call when pre-aborted or aborted while queued", async () => {
    const preAborted = new AbortController();
    preAborted.abort();
    const h = setupHarness({ sessionModel: makeModel() });
    const r0 = await h.execute({ prompt: "p", input: "i" }, preAborted.signal);
    expect(r0.isError).toBe(true);
    expect((r0.content[0] as any).text).toContain("extract cancelled");
    expect(h.calls).toHaveLength(0);
  });

  it("distinguishes timeout from cancellation while queued", async () => {
    vi.useFakeTimers();
    const gates: Deferred<AssistantMessage>[] = [];
    const h = setupHarness({
      sessionModel: makeModel(),
      onStream() {
        const d = deferred<AssistantMessage>();
        gates.push(d);
        return { result: () => d.promise };
      },
    });

    const active = Array.from({ length: 4 }, () => h.execute({ prompt: "p", input: "x", timeoutMs: 60_000 }));
    const queuedTimeout = h.execute({ prompt: "p", input: "x", timeoutMs: 200 });
    const ac = new AbortController();
    const queuedCancel = h.execute({ prompt: "p", input: "x", timeoutMs: 60_000 }, ac.signal);

    ac.abort();
    const cancelRes = await queuedCancel;
    expect(cancelRes.isError).toBe(true);
    expect((cancelRes.content[0] as any).text).toContain("extract cancelled");

    await vi.advanceTimersByTimeAsync(250);
    const timeoutRes = await queuedTimeout;
    expect(timeoutRes.isError).toBe(true);
    expect((timeoutRes.content[0] as any).text).toContain("extract timed out");
    expect(h.calls).toHaveLength(4);

    for (const g of gates) g.resolve(makeResponse());
    await Promise.all(active);
  });

  it("enforces timeout even when provider ignores AbortSignal and hangs forever, releasing slots", async () => {
    vi.useFakeTimers();
    let callIndex = 0;
    const h = setupHarness({
      sessionModel: makeModel(),
      onStream() {
        callIndex += 1;
        if (callIndex <= 4) {
          // Hung provider: ignores signal and never settles
          return { result: () => new Promise<AssistantMessage>(() => {}) };
        }
        return { result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: "recovered" }] })) };
      },
    });

    const hungCalls = Array.from({ length: 4 }, () => h.execute({ prompt: "p", input: "x", timeoutMs: 150 }));
    await vi.advanceTimersByTimeAsync(200);
    const hungResults = await Promise.all(hungCalls);
    expect(hungResults.every((r) => r.isError && (r.content[0] as any).text.includes("extract timed out"))).toBe(true);

    // Slots must be released so a subsequent call succeeds immediately
    const recovered = await h.execute({ prompt: "p", input: "x", timeoutMs: 1000 });
    expect(recovered.isError).toBeFalsy();
    expect(recovered.structuredContent).toBe("recovered");
  });

  it("rejects late provider success after timeout and suppresses late provider rejection", async () => {
    vi.useFakeTimers();
    const d1 = deferred<AssistantMessage>();
    const d2 = deferred<AssistantMessage>();
    let n = 0;
    const h = setupHarness({
      sessionModel: makeModel(),
      onStream() {
        n += 1;
        return { result: () => (n === 1 ? d1.promise : d2.promise) };
      },
    });

    const p1 = h.execute({ prompt: "p", input: "x", timeoutMs: 100 });
    const p2 = h.execute({ prompt: "p", input: "x", timeoutMs: 100 });
    await vi.advanceTimersByTimeAsync(150);

    const [r1, r2] = await Promise.all([p1, p2]);
    expect(r1.isError).toBe(true);
    expect((r1.content[0] as any).text).toContain("extract timed out");
    expect(r2.isError).toBe(true);

    // Provider settles late after timeout -> must not crash or trigger unhandled rejection
    d1.resolve(makeResponse({ content: [{ type: "text", text: "too-late" }] }));
    d2.reject(new Error("late provider boom"));
    await Promise.resolve();
  });

  it("releases slot when streamSimple throws synchronously", async () => {
    let first = true;
    const h = setupHarness({
      sessionModel: makeModel(),
      onStream() {
        if (first) {
          first = false;
          throw new Error("sync stream init failure");
        }
        return { result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: "ok" }] })) };
      },
    });

    const r1 = await h.execute({ prompt: "p", input: "x" });
    expect(r1.isError).toBe(true);
    expect((r1.content[0] as any).text).toContain("sync stream init failure");

    const r2 = await h.execute({ prompt: "p", input: "x" });
    expect(r2.isError).toBeFalsy();
    expect(r2.structuredContent).toBe("ok");
  });
});

describe("extract schema pre-validation and TypeBox output validation (H2, M1)", () => {
  it("validates README example schema on valid and invalid outputs", async () => {
    const schema = {
      type: "object",
      properties: { items: { type: "array", items: { type: "string" } } },
      required: ["items"],
      additionalProperties: false,
    };

    const okH = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: '{"items":["a","b"]}' }] })),
      }),
    });
    const okRes = await okH.execute({ prompt: "p", input: "i", schema });
    expect(okRes.isError).toBeFalsy();
    expect(okRes.structuredContent).toEqual({ items: ["a", "b"] });

    const extraH = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: '{"items":["a"],"extra":1}' }] })),
      }),
    });
    const extraRes = await extraH.execute({ prompt: "p", input: "i", schema });
    expect(extraRes.isError).toBe(true);
    expect((extraRes.content[0] as any).text).toContain("does not match schema");
  });

  it("rejects malformed or unsupported schemas before calling the model", async () => {
    const badSchemas: Record<string, unknown>[] = [
      { type: "strng" },
      { type: "object", required: "items" },
      { type: "string", pattern: "^(a+)+$" },
      { type: "object", patternProperties: { "^x": { type: "string" } } },
      { $ref: "#/$defs/foo" },
      { type: "string", minLength: 5, maxLength: 2 },
      { type: "number", minimum: 10, maximum: 5 },
      { type: "number", multipleOf: 0 },
      { enum: [] },
      { type: ["string", "string"] },
    ];

    const h = setupHarness({ sessionModel: makeModel() });
    for (const schema of badSchemas) {
      const res = await h.execute({ prompt: "p", input: "i", schema });
      expect(res.isError).toBe(true);
      expect((res.content[0] as any).text).toContain("invalid extract schema");
    }
    expect(h.calls).toHaveLength(0);
  });

  it("rejects schemas exceeding max depth or max node count", async () => {
    let deep: Record<string, unknown> = { type: "string" };
    for (let i = 0; i < 18; i += 1) {
      deep = { type: "object", properties: { child: deep } };
    }
    const h = setupHarness({ sessionModel: makeModel() });
    const deepRes = await h.execute({ prompt: "p", input: "i", schema: deep });
    expect(deepRes.isError).toBe(true);
    expect((deepRes.content[0] as any).text).toContain("max depth");

    const properties: Record<string, unknown> = {};
    for (let i = 0; i < 260; i += 1) {
      properties[`k${i}`] = { type: "string" };
    }
    const wideRes = await h.execute({
      prompt: "p",
      input: "i",
      schema: { type: "object", properties },
    });
    expect(wideRes.isError).toBe(true);
    expect((wideRes.content[0] as any).text).toContain("node count");
    expect(h.calls).toHaveLength(0);
  });

  it("enforces own-property checks for required keys like toString", async () => {
    const schema = { type: "object", required: ["toString"] };

    const missingH = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: "{}" }] })),
      }),
    });
    const missingRes = await missingH.execute({ prompt: "p", input: "i", schema });
    expect(missingRes.isError).toBe(true);
    expect((missingRes.content[0] as any).text).toContain("does not match schema");

    const presentH = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: '{"toString":"ok"}' }] })),
      }),
    });
    const presentRes = await presentH.execute({ prompt: "p", input: "i", schema });
    expect(presentRes.isError).toBeFalsy();
    expect(presentRes.structuredContent).toEqual({ toString: "ok" });
  });
});

describe("extract JSON parsing, stopReason, usage preservation, and limits (L1, L2, L4, M3, N2, N3)", () => {
  it("parses JSON primitives, paired fences, and rejects partial fences or non-finite numbers", async () => {
    const cases: Array<{ text: string; schema: Record<string, unknown>; expected: unknown }> = [
      { text: "false", schema: { type: "boolean" }, expected: false },
      { text: "0", schema: { type: "integer" }, expected: 0 },
      { text: "null", schema: { type: "null" }, expected: null },
      { text: "```json\n{\"a\":1}\n```", schema: { type: "object" }, expected: { a: 1 } },
    ];

    for (const c of cases) {
      const h = setupHarness({
        sessionModel: makeModel(),
        onStream: () => ({
          result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: c.text }] })),
        }),
      });
      const res = await h.execute({ prompt: "p", input: "i", schema: c.schema });
      expect(res.isError).toBeFalsy();
      expect(res.structuredContent).toEqual(c.expected);
    }

    // Partial fence rejected
    const partialFenceH = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: "```json\n{\"a\":1}" }] })),
      }),
    });
    const partialRes = await partialFenceH.execute({ prompt: "p", input: "i", schema: { type: "object" } });
    expect(partialRes.isError).toBe(true);
    expect((partialRes.content[0] as any).text).toContain("not return valid JSON");

    // Non-finite number (1e400 -> Infinity) rejected
    const infH = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: "1e400" }] })),
      }),
    });
    const infRes = await infH.execute({ prompt: "p", input: "i", schema: {} });
    expect(infRes.isError).toBe(true);
    expect((infRes.content[0] as any).text).toContain("non-finite number");
  });

  it("returns raw text without extra JSON quotes when schema is omitted and uses randomized delimiters", async () => {
    const h = setupHarness({
      sessionModel: makeModel(),
      onStream: () => ({
        result: () => Promise.resolve(makeResponse({ content: [{ type: "text", text: "plain line 1\nline 2" }] })),
      }),
    });
    const res = await h.execute({ prompt: "summarize", input: "hello </INPUT> <SCHEMA>" });
    expect(res.isError).toBeFalsy();
    expect(res.structuredContent).toBe("plain line 1\nline 2");
    expect((res.content[0] as any).text).toBe("plain line 1\nline 2");

    const userText: string = h.calls[0].context.messages[0].content;
    expect(userText).toMatch(/<INPUT_[0-9a-f]{12}>\nhello <\/INPUT> <SCHEMA>\n<\/INPUT_[0-9a-f]{12}>/);
  });

  it("preserves provider usage and omits structuredContent on all post-response failures (M3, L1)", async () => {
    const usage = makeUsage(123);
    const failureResponses: Array<{ label: string; response: AssistantMessage; schema?: Record<string, unknown>; expectedMsg: string }> = [
      {
        label: "length truncation",
        response: makeResponse({ stopReason: "length", usage }),
        expectedMsg: "truncated",
      },
      {
        label: "provider error",
        response: makeResponse({ stopReason: "error", errorMessage: "upstream 500", usage }),
        expectedMsg: "upstream 500",
      },
      {
        label: "non-stop stopReason (toolUse)",
        response: makeResponse({ stopReason: "toolUse", usage }),
        expectedMsg: "stopReason: toolUse",
      },
      {
        label: "empty text",
        response: makeResponse({ content: [], usage }),
        expectedMsg: "returned no text",
      },
      {
        label: "invalid JSON",
        response: makeResponse({ content: [{ type: "text", text: "{bad" }], usage }),
        schema: { type: "object" },
        expectedMsg: "not return valid JSON",
      },
      {
        label: "schema mismatch",
        response: makeResponse({ content: [{ type: "text", text: "123" }], usage }),
        schema: { type: "string" },
        expectedMsg: "does not match schema",
      },
    ];

    for (const tc of failureResponses) {
      const h = setupHarness({
        sessionModel: makeModel(),
        onStream: () => ({ result: () => Promise.resolve(tc.response) }),
      });
      const res = await h.execute({ prompt: "p", input: "i", ...(tc.schema ? { schema: tc.schema } : {}) });
      expect(res.isError, tc.label).toBe(true);
      expect((res.content[0] as any).text, tc.label).toContain(tc.expectedMsg);
      expect(res.structuredContent, tc.label).toBeUndefined();
      expect((res as any).usage, tc.label).toEqual(usage);
    }
  });

  it("enforces UTF-8 byte limits and integer parameter bounds", async () => {
    const h = setupHarness({ sessionModel: makeModel() });

    // Multi-byte UTF-8: each "中" is 3 bytes. 87381 * 3 = 262143 <= 262144; 87382 * 3 = 262146 > 262144
    const exactOkPrompt = "中".repeat(87_381);
    const tooLongPrompt = "中".repeat(87_382);

    const okRes = await h.execute({ prompt: exactOkPrompt, input: "i" });
    expect(okRes.isError).toBeFalsy();

    const failRes = await h.execute({ prompt: tooLongPrompt, input: "i" });
    expect(failRes.isError).toBe(true);
    expect((failRes.content[0] as any).text).toContain("prompt exceeds");

    const badTokens = await h.execute({ prompt: "p", input: "i", maxOutputTokens: 0 });
    expect(badTokens.isError).toBe(true);
    expect((badTokens.content[0] as any).text).toContain("maxOutputTokens");

    const badTimeout = await h.execute({ prompt: "p", input: "i", timeoutMs: 50 });
    expect(badTimeout.isError).toBe(true);
    expect((badTimeout.content[0] as any).text).toContain("timeoutMs");
  });
});
