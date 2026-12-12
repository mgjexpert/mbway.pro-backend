import assert from "node:assert/strict";
import { createServer } from "node:http";
import { once } from "node:events";
import { test } from "node:test";
import { createVercelHandler } from "./vercel-handler.js";

test("Vercel maps a health rewrite and keeps request query parameters", async (context) => {
  const handler = createVercelHandler("/health/live");
  const server = createServer((request, response) => {
    response.once("finish", () => {
      assert.equal(request.url, "/health/live?probe=release");
    });
    void handler(request, response);
  });
  server.listen(0, "127.0.0.1");
  context.after(() => server.close());
  await once(server, "listening");
  const address = server.address();
  assert.ok(address && typeof address === "object");
  const response = await fetch(`http://127.0.0.1:${address.port}/api/health/live?probe=release`);
  assert.equal(response.status, 200);
  assert.equal((await response.json()).service, "mbway-pro-api");
});
