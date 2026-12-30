# Iskra specialist agents

This repository includes GitHub Copilot custom-agent profiles in `.github/agents/`:

- **Iskra Coordinator** — task decomposition, coordination, and evidence-based completion.
- **Iskra Backend** — Supabase schema, migrations, RPCs, Edge Functions, and data access.
- **Iskra Security** — defensive review of RLS, Auth, Storage, RPC grants, privacy, and dependencies.
- **Iskra Frontend** — React/Vite UI, responsive behavior, accessibility, and client state.
- **Iskra QA** — automated checks, regression testing, and verification evidence.

## How to use

Open the repository in a GitHub Copilot-compatible environment and select the relevant custom agent from the agent picker. Use the Coordinator for cross-cutting tasks; it should delegate specialist reviews and reconcile their findings.

## Important limits

These profiles are instructions for GitHub Copilot custom agents. They do **not** create independent hosted workers, do not connect agents to this ChatGPT conversation automatically, and do not provide model/API access by themselves.

The profiles intentionally prohibit production mutations, secret disclosure, and direct pushes to `main`. Any paid API/runtime, deployment, or production operation requires explicit approval.
