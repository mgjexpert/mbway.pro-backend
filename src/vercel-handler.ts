import type { IncomingMessage, ServerResponse } from "node:http";
import { loadConfig } from "./config.js";
import { handleRequest } from "./server.js";

export function createVercelHandler(path: string) {
  return async (request: IncomingMessage, response: ServerResponse): Promise<void> => {
    // Rewrites use an internal route, but its query remains part of the request contract.
    const original = new URL(request.url ?? "/", "http://localhost");
    request.url = path + original.search;
    await handleRequest(request, response, loadConfig());
  };
}
