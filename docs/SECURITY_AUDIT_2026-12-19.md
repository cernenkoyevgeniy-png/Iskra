# Iskra security audit — 19 December 2026

## Scope

- Git branch: `iskra/fix-launch-hardening-2026-12-19`
- Supabase project: isolated test project `exvtakhkwvfqhdsuajzk` (eu-west-1)
- Production and `main`: not changed.

## Confirmed findings fixed

### Account deletion reauthentication was account-wide, not session-bound

The client re-entered the password, but the Edge Function only checked `user.last_sign_in_at`. That timestamp is shared by the account, so a recently authenticated session on another device could make an older still-valid bearer token appear fresh.

Fix:
- Verify the exact bearer token and read its `session_id` claim.
- Require the matching `auth.sessions` row to belong to the same user and have been created within the previous 10 minutes.
- The verifier is `SECURITY DEFINER`, uses an empty `search_path`, and can be executed only by `service_role`; its body also checks the request JWT role.
- The `delete-account` Edge Function still requires JWT verification and now rejects old or mismatched sessions before touching Storage or Auth.

### Public avatar bucket exposed images outside application authorization

The `avatars` bucket was public. Supabase serves public bucket URLs without evaluating object download RLS policies, so the former authenticated-only SELECT policy did not protect public URLs.

Fix:
- Switch `avatars` to a private bucket.
- Replace the broad SELECT policy with an operation-aware policy that permits signing/authenticated reads but excludes object listing.
- Permit reads only for the owner or profiles visible under the app's hidden-profile and block rules.
- Restrict object write/update/delete to exactly `{user_id}/avatar.jpg`, JPEG, maximum 2 MiB.
- Replace public URLs in profile records with path references plus a cache version marker; reject arbitrary external avatar URLs using a profile CHECK constraint.
- The frontend now resolves profile avatar references to short-lived signed URLs (5 minutes) and caches them briefly.

## Controls inspected

- RLS is enabled on application tables in `public` and internal tables in `private`.
- Authenticated profile reads are column-limited; school, grade and visibility controls are not directly selectable.
- Direct messages are participant-scoped and filtered for blocks. The update trigger protects sender/recipient metadata and read-state integrity.
- Group messages, direct messages and reports have database-side per-user rate limits.
- Group creation is limited to 5/hour, invitations to 20/hour, joins to 10/minute and match swipes to 60/minute. These limits are enforced by database triggers and serialized with transaction advisory locks.
- Moderator RPCs check the role in `app_metadata`, not user-editable metadata.
- All 18 authenticated application `SECURITY DEFINER` RPCs inspected have an empty `search_path` and perform their own user/role checks. Their Supabase lint warning reflects the intentional authenticated RPC surface; revoking execution indiscriminately would break application features and is not a security fix.

## Remaining checks / decisions

1. Confirm in Supabase Dashboard that `private` is absent from Data API → Exposed schemas, then verify an authenticated REST request to a private helper is rejected. SQL grants alone do not prove the API schema allowlist.
2. Leaked-password protection remains disabled on the current Free plan. Enabling it requires a plan/cost decision.
3. Two-account browser/API integration tests and a disposable-account deletion E2E test remain unrun; no real user accounts or credentials were used in this audit.
4. The isolated test project is in Ireland. Confirm the production data region, privacy/consent documents, legal operator and applicable data-transfer obligations before public launch.

## Verification limits

The SQL regression checks function privileges, the empty search path, rejection of non-service-role calls and rejection of non-existent sessions. There were no sessions created in the preceding 10 minutes during this audit, so the positive fresh-session branch still needs the two-account E2E test.

The private avatar bucket has no uploaded objects in the isolated test project at the time of this change. The new policy and path checks are verified in SQL; authenticated upload, signed-URL creation, visibility denial and avatar rendering still need a browser/API test.

The Edge Function deployment was verified on the isolated test project only. This branch is a protected preview, not production.
