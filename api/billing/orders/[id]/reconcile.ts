import type { IncomingMessage, ServerResponse } from "node:http";
import { loadConfig } from "../../../../src/config.js";
import { handleRequest } from "../../../../src/server.js";

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  await handleRequest(req, res, loadConfig());
}
