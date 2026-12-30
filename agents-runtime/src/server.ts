import { timingSafeEqual } from "node:crypto";
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { z } from "zod";
import { runIskraReview } from "./agents.js";

const port = Number.parseInt(process.env.PORT ?? "8787", 10);
const token = process.env.ISKRA_RUNTIME_TOKEN ?? "";
const maxBodyBytes = 32 * 1024;

const requestSchema = z.object({
  task: z.string().trim().min(5).max(5_000),
  repositoryRef: z.string().trim().min(1).max(200).regex(/^[A-Za-z0-9._/-]+$/),
  context: z.string().max(20_000).default(""),
}).strict();

function sendJson(response: ServerResponse, status: number, body: unknown) {
  response.writeHead(status, {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
  });
  response.end(JSON.stringify(body));
}

function authorized(request: IncomingMessage): boolean {
  if (!token) return false;
  const header = request.headers.authorization ?? "";
  const supplied = header.startsWith("Bearer ") ? header.slice(7) : "";
  const expectedBuffer = Buffer.from(token);
  const suppliedBuffer = Buffer.from(supplied);
  return suppliedBuffer.length === expectedBuffer.length &&
    timingSafeEqual(suppliedBuffer, expectedBuffer);
}

async function readJson(request: IncomingMessage): Promise<unknown> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += buffer.length;
    if (size > maxBodyBytes) throw new Error("REQUEST_TOO_LARGE");
    chunks.push(buffer);
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8"));
}

const server = createServer(async (request, response) => {
  if (request.method === "GET" && request.url === "/health") {
    return sendJson(response, 200, {
      status: "ok",
      mode: "read-only-analysis",
      configured: Boolean(process.env.OPENAI_API_KEY && token),
    });
  }

  if (request.method !== "POST" || request.url !== "/api/review") {
    return sendJson(response, 404, { error: "Not found" });
  }

  if (!authorized(request)) {
    return sendJson(response, 401, { error: "Unauthorized" });
  }

  if (!process.env.OPENAI_API_KEY) {
    return sendJson(response, 503, { error: "OPENAI_API_KEY is not configured" });
  }

  if (!request.headers["content-type"]?.includes("application/json")) {
    return sendJson(response, 415, { error: "Expected application/json" });
  }

  try {
    const payload = await readJson(request);
    const parsed = requestSchema.safeParse(payload);
    if (!parsed.success) {
      return sendJson(response, 400, {
        error: "Invalid request",
        issues: parsed.error.issues.map(({ path, message }) => ({ path, message })),
      });
    }
    const result = await runIskraReview(parsed.data);
    return sendJson(response, 200, result);
  } catch (error) {
    if (error instanceof Error && error.message === "REQUEST_TOO_LARGE") {
      return sendJson(response, 413, { error: "Request body too large" });
    }
    if (error instanceof SyntaxError) {
      return sendJson(response, 400, { error: "Malformed JSON" });
    }
    // Avoid returning stack traces, provider payloads, or secrets to callers.
    console.error("Iskra runtime request failed");
    return sendJson(response, 500, { error: "Internal runtime error" });
  }
});

if (!token) {
  console.error("ISKRA_RUNTIME_TOKEN is required; refusing to start.");
  process.exit(1);
}

server.listen(port, "127.0.0.1", () => {
  console.log(`Iskra agent runtime listening on 127.0.0.1:${port}`);
});
