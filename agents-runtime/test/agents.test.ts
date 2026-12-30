import assert from "node:assert/strict";
import test from "node:test";
import { resolveOllamaBaseUrl, runIskraReview } from "../src/agents.ts";

const input = {
  task: "Review the current Iskra security release candidate.",
  repositoryRef: "iskra/main-reconciled-2026-12-30",
  context: "Only non-secret test context.",
};

async function withMockedFetch(
  handler: (call: number, input: RequestInfo | URL, init?: RequestInit) => Response | Promise<Response>,
  run: () => Promise<void>,
): Promise<void> {
  const originalFetch = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = (request: RequestInfo | URL, init?: RequestInit) => {
    calls += 1;
    return Promise.resolve(handler(calls, request, init));
  };

  try {
    await run();
  } finally {
    globalThis.fetch = originalFetch;
  }
}

function successfulModelResponse(call: number): Response {
  return Response.json({
    message: { content: `Synthetic local-model answer ${call}.` },
  });
}

test("Ollama endpoint is restricted to local loopback HTTP", () => {
  assert.equal(resolveOllamaBaseUrl(undefined), "http://127.0.0.1:11434");
  assert.equal(resolveOllamaBaseUrl("http://localhost:11434"), "http://localhost:11434");
  assert.equal(resolveOllamaBaseUrl("http://[::1]:11434"), "http://[::1]:11434");
  assert.throws(() => resolveOllamaBaseUrl("https://127.0.0.1:11434"), /loopback HTTP URL|plain HTTP/);
  assert.throws(() => resolveOllamaBaseUrl("http://example.com:11434"), /plain HTTP on/);
  assert.throws(() => resolveOllamaBaseUrl("http://127.0.0.1:11434/path"), /plain HTTP on/);
});

test("overall run is partial when coordinator synthesis fails", async () => {
  await withMockedFetch(
    (call) => call === 5
      ? new Response("Unavailable", { status: 503 })
      : successfulModelResponse(call),
    async () => {
      const result = await runIskraReview(input);
      assert.equal(result.specialists.length, 4);
      assert.ok(result.specialists.every((item) => item.status === "completed"));
      assert.equal(result.synthesisStatus, "failed");
      assert.equal(result.status, "partial");
      assert.match(result.synthesis, /Coordinator synthesis failed/);
    },
  );
});

test("overall run is partial when any specialist fails", async () => {
  await withMockedFetch(
    (call) => call === 1
      ? new Response("Unavailable", { status: 503 })
      : successfulModelResponse(call),
    async () => {
      const result = await runIskraReview(input);
      assert.equal(result.specialists.length, 4);
      assert.equal(result.specialists.filter((item) => item.status === "failed").length, 1);
      assert.equal(result.synthesisStatus, "completed");
      assert.equal(result.status, "partial");
    },
  );
});

test("overall run is completed only when specialists and coordinator all succeed", async () => {
  await withMockedFetch(
    (call) => successfulModelResponse(call),
    async () => {
      const result = await runIskraReview(input);
      assert.ok(result.specialists.every((item) => item.status === "completed"));
      assert.equal(result.synthesisStatus, "completed");
      assert.equal(result.status, "completed");
    },
  );
});
