import { createServer, type Server, type ServerResponse } from "node:http";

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
