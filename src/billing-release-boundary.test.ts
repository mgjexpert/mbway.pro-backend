import { test } from "node:test";
import assert from "node:assert/strict";
import type { IncomingMessage, ServerResponse } from "node:http";
import type { AppConfig } from "./config.js";
import { handleBillingRequest } from "./billing.js";

const cases = [
  ["POST", "/api/providers/stripe/connect", 410, "PROVIDER_SETUP_RETIRED"],
  ["GET", "/api/providers", 410, "PROVIDER_SETUP_RETIRED"],
  ["POST", "/api/merchant/api-keys", 503, "LICENSE_KEY_PROVISIONING_PENDING"],
  ["POST", "/api/payments", 503, "PROCESSING_NOT_AVAILABLE"],
] as const;

for (const [method, path, status, code] of cases) {
  test(`licenses-only release rejects ${method} ${path}`, async () => {
    let observedStatus: number | undefined;
    let responseBody = "";
    const req = { method, headers: {} } as IncomingMessage;
    const res = {
      writeHead(value: number) { observedStatus = value; return this; },
      end(value: string) { responseBody = value; return this; },
    } as unknown as ServerResponse;
    // No database or payment credentials: the boundary must return before any external call.
    const handled = await handleBillingRequest(req, res, {} as AppConfig, new URL(path, "https://example.invalid"));
    assert.equal(handled, true);
    assert.equal(observedStatus, status);
    assert.equal(JSON.parse(responseBody).error.code, code);
  });
}
