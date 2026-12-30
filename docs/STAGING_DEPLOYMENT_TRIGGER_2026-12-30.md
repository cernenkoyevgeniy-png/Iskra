# Iskra staging migration deployment record — 30 December 2026

This commit explicitly requests the repository's guarded `deploy-stage:` workflow path.

Approved target: dedicated isolated Supabase project `gukdrvrqjcffgtyzaqpn` (Iskra-staging), region `eu-west-1`.

Scope:
- Apply the reviewed repository migration chain to the empty staging database using the pinned Supabase CLI workflow.
- Preserve the hosted signup lock and private-schema exclusion checks before migration.
- Do not deploy Edge Functions in this run.
- Do not create test accounts in this run.
- Do not modify the connected shared project `exvtakhkwvfqhdsuajzk`, Production, or GitHub `main`.
- Do not open public registration, event publishing, or offline-match publishing.

The workflow must fail closed if the staging-only database password or exact Session Pooler hostname is missing or invalid. Migration history is verified by the workflow after `supabase db push`.Staging deployment requeste ddeploy-stage: apply reviewed migrations to isolated Iskra-staging
