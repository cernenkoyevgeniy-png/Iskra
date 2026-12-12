# Iskra audit-fixes branch

This is an isolated working branch based on `main`. All code changes described here are confined to `iskra/audit-fixes`. Do not merge this branch, change the old/live app, or run database migrations against production without separate approval.

## Implemented in this branch

- Moderator report queue UI, gated by the authenticated user's trusted `app_metadata.role === 'moderator'`; server-side RPCs remain the authorization boundary.
- Direct and group message pagination: 50 newest messages initially, with stable cursor ordering using `created_at` and `id`.
- Client-side message validation and six Node built-in unit tests for trimming, empty input, input type, and ASCII/Unicode length boundaries.
- Database-side rate-limit migration 033: 12 direct messages/minute, 20 group messages/minute, 5 reports/hour; stores activity metadata only.
- Privacy migration 034: masks internal profile privacy toggles for other viewers; the SECURITY DEFINER lookup also enforces hidden-profile and block rules.
- Moderation migration 035: locks report rows during decisions, clears stale resolution timestamps when reopened, bounds notes, and hardens the SECURITY DEFINER RPC.
- CI workflow covers `npm test`, TypeScript typecheck, ESLint, production dependency audit, and production build; `workflow_dispatch` now enables manual runs from GitHub Actions.
- Vulnerable transitive `ws` dependency pinned to patched `8.23.1`.
- Profile-load failure screen includes retry and sign-out instead of an indefinite spinner.
- Auth state uses request sequencing to avoid stale session/profile results after account changes.
- Chat-list and initial-conversation load failures show recoverable errors.
- People search ignores stale responses when filters change quickly.
- Signup trims nicknames and fails closed if nickname availability cannot be confirmed.
- OTP registration flow: after a non-duplicate signup response, open the email-code screen immediately; the resend action is next to the code field.
- Signup handles Supabase's obfuscated duplicate-account response (`identities.length === 0`) without falsely claiming a new confirmation email was sent.
- Sign-in and password-reset emails are trimmed.
- Message length validation counts Unicode code points; regression coverage includes emoji at the 4,000-character boundary.
- Group realtime handling avoids fetching the member list for every incoming message.
- Blocked-user list now reads only the caller's own block rows instead of joining `profiles`, for which `authenticated` has no direct SELECT privilege; errors are surfaced instead of being silently displayed as an empty list. Entries currently use shortened IDs until a privacy-safe display-name RPC is added.

## Database verification — isolated test project only

Read-only checks on 2026-12-12 confirmed that Supabase project `exvtakhkwvfqhdsuajzk` is ACTIVE_HEALTHY, hosted in `eu-west-1` (Ireland), and has migration history m001–m036 recorded. This is the connected test project, not evidence that the production database has the same schema. No production database was modified by this task.

Checks performed:
- Private rate-limit table is RLS-enabled and direct SELECT privileges are revoked from `anon` and `authenticated`.
- Private helper functions are not executable by `anon`; authenticated execution is granted only for the helpers used by app policies.
- DM update policies split sender and recipient roles, column-level update grants are limited to `body`, `deleted_at`, and `read_at`, and a trigger prevents participant changes and recipient body/deletion changes.
- The private schema's PostgREST exposure setting was not conclusively confirmed from the available project metadata. Verify it in the Supabase Dashboard before any deployment that uses these helpers.

## Findings still requiring work

### P1 — sender can edit or restore an existing DM

The current `enforce_dm_update_rules` trigger prevents the recipient from changing message body/deletion state and prevents participant changes, but does not stop the sender from changing the body of an existing message or clearing `deleted_at`. The current UI does not expose editing, but a direct authenticated API request may be able to do so under the sender's UPDATE policy.

Fix added in migration `20261212170000_036_fix_blocked_rpc_and_dm_immutability_sql.sql`: sender updates are restricted to a one-time soft-delete transition (body becomes an empty string and `deleted_at` becomes non-null); existing deleted messages cannot be edited or restored; recipients can only move `read_at` from null to a timestamp; participants and `created_at` are immutable. The migration was applied to the isolated test project only. A two-account behavioral test is still required before release.

### P1 — SECURITY DEFINER list RPCs do not apply blocks consistently

Read-only review of the test project's function definitions found two additional privacy gaps:

- `public.list_conversations()` runs as SECURITY DEFINER and its final filter checks only blocks where the other user blocked the current user. It does not symmetrically filter rows where the current user blocked the other user. Because it returns the last message body and peer nickname, it can disclose a conversation preview after the current user has blocked that peer, even though table RLS hides the underlying messages.
- `public.list_my_matches()` runs as SECURITY DEFINER and returns match profile details without a block filter. A match can therefore continue exposing the other user's nickname, avatar, bio and interests after a block.

Fix added in migration `20261212170000_036_fix_blocked_rpc_and_dm_immutability_sql.sql`: both `list_conversations()` and `list_my_matches()` now exclude a peer if either side has blocked the other, and reject unauthenticated calls. The migration was applied to the isolated test project only. Direct two-account RPC tests remain outstanding.

### P1 — account deletion missing

No complete secure account-deletion flow is present in the profile UI or current server functions. Do not launch to real users until deletion can revoke sessions, remove/anonymize owned records according to the retention policy, and clean up Storage objects safely.

### P1 — auth email delivery not production-ready

The app's OTP verification UI and Supabase client calls are implemented, but actual delivery depends on the project's Auth SMTP configuration and sender-domain verification. A successful API response from `resend` does not prove that a message was delivered. Test delivery end to end using a disposable account after SMTP setup. Keep email confirmation enabled.

### P1 — security configuration

- Supabase Security Advisor reports leaked-password protection disabled. Enable it in the Auth project settings after checking the project-level effect.
- `public.check_nickname_available(text)` is a SECURITY DEFINER RPC executable by `anon` and `authenticated`. It returns only a boolean but enables nickname availability probing. Consider rate limiting and abuse controls; do not simply revoke anon because signup currently calls it before authentication.
- SECURITY DEFINER RPC warnings need function-by-function review; these are not automatically vulnerabilities, but each must enforce authorization internally, use a constrained search path, and return only necessary data.
- The private schema must be confirmed absent from exposed PostgREST schemas in the dashboard.
- The private rate-limit table's RLS-enabled/no-policy INFO finding is intentional deny-all, with direct role privileges revoked.

### P2 — performance

Supabase Performance Advisor reports 32 RLS init-plan warnings where `auth.uid()` is evaluated row-by-row, 15 unused indexes, and two multiple-permissive-policy warnings. The database is a low-activity test project, so do not drop unused indexes based on that signal alone. Review/optimize hot-path policies with benchmarks and regression tests.

## Verification status

- Full CI passed on latest branch commit `214a756` (run 131): unit tests, TypeScript typecheck, ESLint, production dependency audit, and production build all completed successfully. The Vercel preview for this commit is READY and its root URL returned HTTP 200.
- Migration `036_fix_blocked_rpc_and_dm_immutability` is recorded in the isolated test project's migration history. Read-only privilege verification confirms `list_conversations()` and `list_my_matches()` are executable by `authenticated` but not `anon`; the trigger function is not directly executable by either `anon` or `authenticated`.
- The isolated test project currently has only one Auth user, so two-account behavior tests for block filtering and DM update rejection could not be run. The fixes are applied but not yet fully behaviorally verified.
- Vercel preview deployment for latest branch commit `214a756` is READY: `https://iskra-audit-preview-git-iskra-audit-fixes-iskra15.vercel.app/`; an HTTP GET returned 200 and the page served the Iskra HTML shell. GitHub Pages runs 22 and 24 still fail in the deploy job after successful build/artifact upload; GitHub exposes no deploy-job steps/log URL, so the cause remains unconfirmed. GitHub Pages is not the active preview host; use the verified Vercel preview for manual acceptance.
- The six existing automated tests cover only message normalization. They do not prove signup, chat, group, RLS, or moderation flows.
- No full browser end-to-end session was completed in this task.
- No production database changes or merges were performed.

## Required before release

1. CI and Vercel Preview are currently verified for `f52548b` (run 128 success; Vercel READY and HTTP 200). Recheck after any further code changes.
2. Run the manual acceptance checklist in `docs/RELEASE_TEST_PLAN.md` with at least two disposable test accounts.
3. Run two-account behavioral tests for the new migration 036: symmetric block filtering in both RPCs, sender content-edit rejection, one-time soft-delete acceptance, and undelete rejection.
4. Verify the private schema is not exposed through PostgREST and review all SECURITY DEFINER functions.
5. Enable leaked-password protection and set up verified custom SMTP; test real email delivery.
6. Implement secure account deletion and storage cleanup.
7. Confirm a real moderation rota and incident/escalation process.
8. Obtain qualified review of Russian personal-data localization and messaging-service obligations before any public release to Russian students.

## Preservation rule

`main`, the old live app, and the production database were not modified. No merge or production migration is authorized by this document.
