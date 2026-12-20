# Migration history reconciliation — 2026-12-20

## Scope and method

Compared the 62 SQL files in `supabase/migrations` on this branch with the 62 rows returned by Supabase `supabase_migrations.schema_migrations` for the Iskra project.

Files and remote rows were matched one-to-one by normalized migration name. The two entries named `extend_server_side_rate_limits_for_groups_and_matching` were disambiguated by their already-recorded version prefixes.

## Findings

- Local SQL files: 62.
- Remote migration records: 62.
- One-to-one logical-name matches: 62.
- File version prefixes already matching remote versions before reconciliation: 11.
- File names updated to use the already-recorded remote version prefix: 51.
- Missing remote records or unmatched local SQL files: 0.
- Database schema and migration ledger were not modified.

The mismatch was in filename version prefixes, not a missing migration count. The renamed files retain their original SQL blob contents; only Git paths/version prefixes were changed so Supabase CLI can compare local migration versions with the recorded remote versions.

## Duplicate migration

The two files below have the same Git blob SHA and identical SQL body:

- `20261219182332_extend_server_side_rate_limits_for_groups_and_matching.sql`
- `20261219182405_extend_server_side_rate_limits_for_groups_and_matching.sql`

Supabase records both versions under the same migration name. The SQL uses repeatable operations (`DROP ... IF EXISTS`, `CREATE OR REPLACE FUNCTION`, and drop/recreate named triggers). A read-only database check confirmed the expected check constraint and all four named rate-limit triggers currently exist. Both migration entries and both files are retained to preserve the existing history; no ledger row was deleted.

## Safety and verification

- No SQL migration was applied.
- No Supabase migration-history row was changed.
- No database tables, policies, functions, or user data were modified.
- `main` was not changed.
- Next verification on a local checkout: run `supabase migration list` and confirm all 62 local and remote versions align before considering any `db push`.
- Do not use `db push` to repair the old state until the list output is checked.
