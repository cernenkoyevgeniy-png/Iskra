# Iskra Agents Runtime

A local, read-only multi-agent review prototype using the official OpenAI Agents SDK for TypeScript.

## What it does

- Loads the five checked-in role profiles from `.github/agents/`.
- Runs Backend, Frontend, Security, and QA specialist analyses concurrently.
- Runs Coordinator synthesis after specialist results are available.
- Preserves specialist failures and labels the result as partial.
- Exposes a small authenticated HTTP endpoint for local invocation.

## What it deliberately does not do

- It does not connect to GitHub, Supabase, a shell, or deployment systems.
- It cannot edit repository files or create pull requests.
- It does not verify CI, staging, or production.
- It is not yet connected to this ChatGPT conversation.
- It does not persist tasks or agent transcripts.

## Requirements

- Node.js 22+
- An OpenAI API key with API billing configured by the account owner.
- A locally generated runtime bearer token.

The SDK package is open source, but model/API calls are billed separately. One review currently makes five model calls: four specialist analyses in parallel plus one Coordinator synthesis. The total cost depends on the selected model and input/output length. Do not create an API key or enable billing solely for this prototype without the project owner's explicit decision. Never paste API keys or runtime tokens into chat, GitHub, or source files.

## Local setup

From this directory:

```bash
npm install
cp .env.example .env
```

Set `OPENAI_API_KEY` and a long random `ISKRA_RUNTIME_TOKEN` in the local `.env` file. Keep `.env` untracked.

Then:

```bash
npm run typecheck
npm test
npm run build
npm run dev
```

The service binds to `127.0.0.1` only. Health check:

```bash
curl http://127.0.0.1:8787/health
```

Run a review:

```bash
curl -X POST http://127.0.0.1:8787/api/review \
  -H "Authorization: Bearer $ISKRA_RUNTIME_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "task": "Review the proposed change for correctness and risks.",
    "repositoryRef": "iskra/agents-setup",
    "context": "Paste only the relevant, non-secret source snippets here."
  }'
```

## Security notes

- The HTTP endpoint requires a bearer token and rejects oversized or invalid requests.
- The server binds to loopback; do not expose it publicly as-is.
- No secrets are read from task context intentionally; callers must not send them.
- Agent outputs are advisory analysis, not proof of execution.
- Before any network exposure, add TLS termination, authenticated user identity, authorization, rate limiting, audit controls, and a reviewed MCP transport.
- Before adding GitHub tools, scope them to a dedicated branch and read-only access first.
- Production Supabase access, migrations, deployment, merges, and destructive actions remain outside this runtime and require explicit approval.

## Verification

The runtime CI runs TypeScript typechecking, automated profile-loading tests, and a production TypeScript build. Passing these checks verifies code-level behavior covered by those checks only; it does not prove a live model call, authentication behavior under load, or ChatGPT connectivity.

## Next milestone

Add request/authentication tests around the HTTP handler and a reviewed MCP server transport for ChatGPT connectivity. A remote MCP endpoint also needs secure hosting and an authentication flow supported by the ChatGPT connector. That integration must be tested with a real invocation before claiming that agents are callable from the ChatGPT conversation.
