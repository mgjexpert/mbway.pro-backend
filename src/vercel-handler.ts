import type { IncomingMessage, ServerResponse } from "node:http";
import { loadConfig } from "./config.js";
import { handleRequest } from "./server.js";

export function createVercelHandler(path: string) {
  return async (request: IncomingMessage, response: ServerResponse): Promise<void> => {
    request.url = path;
    await handleRequest(request, response, loadConfig());
  };
}
