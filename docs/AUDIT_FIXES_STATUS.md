# Iskra audit-fixes branch

This branch is an isolated working copy based on `main`. All work here is additive or targeted edits. Do not merge into `main`, deploy, or apply SQL migrations to the production Supabase project without separate approval.

## Implemented in this branch

- Moderator report queue UI, visible only when the authenticated user's trusted `app_metadata.role` is `moderator`. The server-side `list_reports` and `update_report_status` RPCs remain the authorization boundary.
- Direct and group message pagination: 50 newest messages initially, with an explicit control to load older messages. Cursor ordering uses `created_at` and `id`.
- Consistent client-side message validation and five Node built-in unit tests for trimming, empty input, input type, and length boundaries.
- Database-side rate-limit migration 033: 12 direct messages/minute, 20 group messages/minute, 5 reports/hour. It stores only activity metadata.
- Privacy migration 034: `hidden_from_search`, `hidden_from_match`, `show_school`, and `dm_privacy` are masked for other viewers; the SECURITY DEFINER profile lookup explicitly refuses hidden profiles and respects blocks in both directions.
- Moderation migration 035: locks report rows during decisions, clears stale resolution timestamps when reopened, bounds notes, and hardens the SECURITY DEFINER RPC.
- CI workflow: `npm test`, TypeScript typecheck, ESLint, production dependency audit, and production build.
- Dependency security: pinned the vulnerable transitive `ws` dependency to patched `8.23.1`; `npm audit --omit=dev --audit-level=high` now passes.
- Profile-load failure UI: retry and sign-out replace the previous indefinite spinner.
- Group realtime handling no longer fetches the member list for every incoming message.

## SQL migrations staged, not applied

- `032_security_and_block_enforcement`
- `033_server_side_rate_limits`
- `034_mask_profile_privacy_preferences`
- `035_harden_moderation_status_rpc`

These files are committed only to this branch. They have not been run against any Supabase database. The live project remains inaccessible through the current Supabase connection.

## Verification status

- Latest full CI on branch head `73f4293` passed: unit tests (5/5), TypeScript typecheck, ESLint, production dependency audit, and production build. An earlier lint failure (`prefer-const` in `src/lib/messages.ts`) and a high-severity production `ws` advisory were fixed.
- Static review found and fixed an additional privacy regression in migration 034: its SECURITY DEFINER profile lookup bypassed RLS and needed to enforce `hidden_from_search` itself; the profile JSON also needed to return `dm_privacy` to the owner for the settings screen.
- No live-database integration tests have been run.
- Pagination, moderation RPC access, and rate-limit triggers still require staging-database verification.

## Required before release

1. Obtain access to the actual Supabase project and create a staging environment. The currently connected Supabase project named Iskra is empty (zero public tables/functions and no migration history) and does not match the live project reference previously supplied; no database was modified.
2. Apply migrations 032–034 to staging only, then test RLS, RPC permissions, trigger behavior, and rollback.
3. Confirm the `private` schema is not included in Supabase's exposed API schemas. It must remain outside PostgREST exposure.
4. Configure moderator roles only through trusted server-side Supabase Auth Admin tooling; never from client-editable user metadata.
5. Add integration tests for signup/profile loading, direct/group pagination, blocks in both directions, report submission/moderation, and per-user rate limits.
6. Obtain a successful CI run, review the complete diff, and only then consider a separately approved release plan.

## Preservation rule

The `main` branch and production database are not modified by this work. No merge or production migration is authorized by this document.
