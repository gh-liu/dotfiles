import { createServer, type Server, type ServerResponse } from "node:http";
import { Theme, type ThemeBg, type ThemeColor } from "@earendil-works/pi-coding-agent";
import type { TerminalColorMode } from "@earendil-works/pi-tui";

export function createRealTheme(
  appearance: "dark" | "light" = "dark",
  mode: TerminalColorMode = "truecolor",
): Theme {
  const palette = appearance === "dark"
    ? {
        text: "okhsl(234 3% 89%)",
        muted: "okhsl(229 6% 67%)",
        dim: "okhsl(229 8% 56%)",
        blue: "okhsl(232 54% 67%)",
        violet: "okhsl(295 50% 67%)",
        green: "okhsl(159 59% 67%)",
        red: "okhsl(20 72% 67%)",
        yellow: "okhsl(83 88% 67%)",
        bg: "okhsl(229 5% 24%)",
      }
    : {
        text: "okhsl(225 5% 27%)",
        muted: "okhsl(229 8% 47%)",
        dim: "okhsl(229 7% 59%)",
        blue: "okhsl(231 68% 47%)",
        violet: "okhsl(295 60% 46%)",
        green: "okhsl(159 75% 46%)",
        red: "okhsl(20 91% 47%)",
        yellow: "okhsl(83 99% 47%)",
        bg: "okhsl(248 3% 91%)",
      };
  const fg: Record<ThemeColor, string> = {
    accent: palette.violet,
    border: palette.blue,
    borderAccent: palette.violet,
    borderMuted: palette.muted,
    success: palette.green,
    error: palette.red,
    warning: palette.yellow,
    muted: palette.muted,
    dim: palette.dim,
    text: palette.text,
    thinkingText: palette.muted,
    scrollbarTrack: palette.muted,
    scrollbarThumb: palette.text,
    searchMatchText: palette.text,
    userMessageText: palette.text,
    customMessageText: palette.muted,
    customMessageLabel: palette.violet,
    toolTitle: palette.text,
    toolOutput: palette.muted,
    mdHeading: palette.yellow,
    mdLink: palette.blue,
    mdLinkUrl: palette.muted,
    mdCode: palette.violet,
    mdCodeBlock: palette.green,
    mdCodeBlockBorder: palette.muted,
    mdQuote: palette.muted,
    mdQuoteBorder: palette.muted,
    mdHr: palette.muted,
    mdListBullet: palette.violet,
    toolDiffAdded: palette.green,
    toolDiffRemoved: palette.red,
    toolDiffContext: palette.muted,
    syntaxComment: palette.muted,
    syntaxKeyword: palette.blue,
    syntaxFunction: palette.yellow,
    syntaxVariable: palette.blue,
    syntaxString: palette.yellow,
    syntaxNumber: palette.green,
    syntaxType: palette.violet,
    syntaxOperator: palette.muted,
    syntaxPunctuation: palette.muted,
    thinkingOff: palette.dim,
    thinkingMinimal: palette.dim,
    thinkingLow: palette.blue,
    thinkingMedium: palette.violet,
    thinkingHigh: palette.violet,
    thinkingXhigh: palette.red,
    thinkingMax: palette.red,
    bashMode: palette.green,
  };
  const bg: Record<ThemeBg, string> = {
    selectedBg: palette.bg,
    searchMatchBg: palette.bg,
    userMessageBg: palette.bg,
    customMessageBg: palette.bg,
    toolPendingBg: palette.bg,
    toolSuccessBg: palette.bg,
    toolErrorBg: palette.bg,
  };
  return new Theme(fg, bg, mode, { name: appearance, appearance });
}

export type FixtureResponder = (body: any, response: ServerResponse) => void;

export function answer(response: ServerResponse, delta: object | object[], finish = "stop", usage?: object) {
  response.writeHead(200, { "content-type": "text/event-stream" });
  for (const chunk of [
    ...(Array.isArray(delta) ? delta : [delta]).map((part) => ({
      choices: [{ index: 0, delta: { role: "assistant", ...part }, finish_reason: null }],
    })),
    { choices: [{ index: 0, delta: {}, finish_reason: finish }] },
  ]) {
    response.write(`data: ${JSON.stringify({ id: "test", object: "chat.completion.chunk", model: "test", ...chunk })}\n\n`);
  }
  if (usage) {
    response.write(`data: ${JSON.stringify({ id: "test", object: "chat.completion.chunk", model: "test", choices: [], usage })}\n\n`);
  }
  response.end("data: [DONE]\n\n");
}

export function tool(response: ServerResponse, name: string, args: object, usage?: object) {
  answer(
    response,
    { tool_calls: [{ index: 0, id: "child-tool", type: "function", function: { name, arguments: JSON.stringify(args) } }] },
    "tool_calls",
    usage,
  );
}

export function createFixtureServer(onRequest: (body: any, response: ServerResponse) => void): Server {
  return createServer(async (request, response) => {
    let raw = "";
    for await (const chunk of request) raw += chunk;
    const body = JSON.parse(raw);
    onRequest(body, response);
  });
}

export async function startFixtureServer(server: Server): Promise<number> {
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  return (server.address() as { port: number }).port;
}

export async function stopFixtureServer(server: Server): Promise<void> {
  server.closeAllConnections();
  await new Promise<void>((resolve) => server.close(() => resolve()));
}
