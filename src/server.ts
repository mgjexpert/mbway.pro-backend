import { createServer, type IncomingMessage, type ServerResponse } from "node:http";

const PORT = Number(process.env.PORT ?? 4000);

function sendJson(response: ServerResponse, status: number, body: unknown): void {
  response.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
    "x-frame-options": "DENY",
    "referrer-policy": "no-referrer",
  });
  response.end(JSON.stringify(body));
}

export function handleRequest(_request: IncomingMessage, response: ServerResponse): void {
  if (_request.method === "GET" && _request.url === "/health/live") {
    sendJson(response, 200, {
      status: "ok",
      service: "mbway-pro-api",
      timestamp: new Date().toISOString(),
    });
    return;
  }

  sendJson(response, 404, {
    error: {
      code: "NOT_FOUND",
      message: "The requested resource was not found.",
    },
  });
}

export function startServer(): void {
  const server = createServer(handleRequest);
  server.listen(PORT, "0.0.0.0", () => {
    process.stdout.write(`MBWAY.PRO API listening on port ${PORT}\n`);
  });
}

if (process.env.NODE_ENV !== "test") {
  startServer();
}
