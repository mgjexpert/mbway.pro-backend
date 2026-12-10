import assert from "node:assert/strict";
import { once } from "node:events";
import { createServer } from "node:http";
import test from "node:test";
import { handleRequest } from "./server.js";

test("GET /health/live returns service liveness without secrets", async () => {
  const server = createServer(handleRequest);
  server.listen(0, "127.0.0.1");
  await once(server, "listening");

  try {
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    const response = await fetch(`http://127.0.0.1:${address.port}/health/live`);
    const body = await response.json() as Record<string, unknown>;

    assert.equal(response.status, 200);
    assert.equal(body.status, "ok");
    assert.equal(body.service, "mbway-pro-api");
    assert.equal("SUPABASE_SERVICE_ROLE_KEY" in body, false);
  } finally {
    server.close();
    await once(server, "close");
  }
});

test("unknown routes return a generic 404", async () => {
  const server = createServer(handleRequest);
  server.listen(0, "127.0.0.1");
  await once(server, "listening");

  try {
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    const response = await fetch(`http://127.0.0.1:${address.port}/unknown`);
    const body = await response.json() as { error?: { code?: string } };

    assert.equal(response.status, 404);
    assert.equal(body.error?.code, "NOT_FOUND");
  } finally {
    server.close();
    await once(server, "close");
  }
});
