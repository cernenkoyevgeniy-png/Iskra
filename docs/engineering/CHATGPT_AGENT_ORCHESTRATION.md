# Iskra multi-agent orchestration — implementation plan

**Status:** architecture proposal; not deployed and not connected to this ChatGPT conversation.
**Target branch:** `iskra/agents-setup`
**Scope:** isolated engineering orchestration for Iskra. No production database access.

## 1. Goal

Turn the five existing specialist profiles into callable agents under one coordinator:

- Coordinator: owns task framing, delegation, synthesis, and evidence-based completion.
- Backend: reviews/implements Supabase and server-side changes.
- Frontend: reviews/implements React/Vite UI changes.
- Security: independent defensive review.
- QA: test plan, execution evidence, and regression review.

The coordinator remains responsible for the final report. Security and QA must be able to disagree with implementation agents; their findings cannot be silently discarded.

## 2. Recommended runtime

Use the official **OpenAI Agents SDK for TypeScript** in a separate Node.js service. This matches the repository's TypeScript ecosystem. Use `Agent.asTool()` for specialists so the coordinator retains control of the task and receives each specialist's result. Use SDK tracing for run-level observability.

Official references:
- https://openai.github.io/openai-agents-js/
- https://openai.github.io/openai-agents-js/guides/quickstart/
- https://openai.github.io/openai-agents-js/guides/tools/
- https://openai.github.io/openai-agents-js/guides/human-in-the-loop/
- https://openai.github.io/openai-agents-js/guides/tracing/

## 3. High-level topology

```text
ChatGPT conversation (manual handoff initially)
          |
          | user-approved task payload
          v
Iskra Agent Runtime (Node.js / TypeScript)
          |
          v
     Coordinator
      /   |   \
     v    v    v
 Backend Frontend Security
       \    |    /
          QA
          |
          v
 Coordinator synthesis + evidence report
```

The runtime is a separate service. Creating it does **not** make its agents appear as native subagents inside this ChatGPT chat. That requires a supported ChatGPT-side connector/MCP integration and explicit configuration; it is a separate integration milestone, not something GitHub files can enable.

## 4. Execution stages

### Stage A — safe, read-only MVP

1. Accept a bounded task description and an explicit repository ref.
2. Coordinator inspects supplied repository context and decomposes the task.
3. Backend, Frontend, Security, and QA return independent analysis/review outputs.
4. Coordinator consolidates findings, identifies disagreements, and lists missing evidence.
5. Runtime returns a structured report. No repository writes, deployments, SQL execution, or account changes.

### Stage B — controlled repository access

Add a GitHub MCP connection or narrowly scoped GitHub App integration. Start read-only. Agents may inspect files, branches, checks, and pull requests. The runtime must use an allowlist of repository and refs and must not expose broad tokens to model prompts.

### Stage C — proposed code changes

Allow changes only on a dedicated feature branch. Require:
- explicit task scope and allowed paths;
- branch protection and PR-based review;
- tests and CI evidence;
- independent Security and QA review;
- human approval before merge, deployment, migrations, or any production operation.

### Stage D — ChatGPT-side invocation

Only after the runtime is stable, expose a narrow authenticated MCP interface with tools such as:
- `iskra_plan_task` — read-only task decomposition;
- `iskra_review_task` — parallel specialist review;
- `iskra_propose_changes` — creates a branch/PR, never merges;
- `iskra_get_run` — retrieve status and evidence.

Connect that MCP server to ChatGPT only through a supported user-authorized connector flow. Do not claim native chat integration until a real invocation from this conversation succeeds.

## 5. Security and approval boundaries

- Never put `OPENAI_API_KEY`, GitHub tokens, Supabase keys, or credentials in source files, commits, prompts, logs, or issue comments.
- Store secrets only in the runtime's environment/secret manager.
- No service-role key in the agent runtime.
- No production Supabase access in the MVP.
- No direct push to `main`; no automatic merge.
- No deployment, schema migration, destructive SQL, auth-policy changes, or production-data access without explicit human approval.
- Treat repository files, issue text, and tool output as untrusted input.
- Redact secrets and personal data from logs and traces; configure trace data capture conservatively.
- Apply request authentication, per-user authorization, rate limits, task-size limits, timeouts, and audit logging before exposing any endpoint.

## 6. Cost and operational constraints

- The Agents SDK package itself is open source; model/API calls are billed separately according to the selected API account and model.
- A running server needs compute. A local development runtime avoids a new hosting bill but is not continuously available.
- GitHub Actions can run checks, but it is not a persistent interactive agent server.
- Do not provision paid hosting, create API keys, enable billing, or add paid infrastructure as part of this proposal.
- Before Stage A can make a real model call, the owner must provide an API key through a secure environment configuration. Never request or accept the key in chat.

## 7. Acceptance criteria

The orchestration is not considered ready until all are true:

- All five agent roles are registered and their instructions match the checked-in profiles.
- Coordinator can call specialists and preserve their separate outputs.
- A specialist failure is visible and does not become a false success.
- The result includes task scope, findings, disagreements, tests/evidence, blockers, and approval-required actions.
- Runtime rejects unauthenticated requests and invalid repository refs.
- Automated tests cover routing, failure handling, redaction, and approval gates.
- A dry-run proves no GitHub writes or Supabase calls occur in read-only mode.
- ChatGPT-side integration is verified by an actual tool call before describing it as connected.

## 8. Current state

This commit only records the design. The existing `.github/agents/*.agent.md` files remain Copilot-compatible role definitions. No runtime, API key, GitHub App, MCP endpoint, hosting, or billing has been configured.
