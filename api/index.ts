import type { IncomingMessage, ServerResponse } from "node:http";
import { loadConfig } from "../src/config.js";
import { handleRequest } from "../src/server.js";

export default async function handler(request: IncomingMessage, response: ServerResponse): Promise<void> {
  await handleRequest(request, response, loadConfig());
}
