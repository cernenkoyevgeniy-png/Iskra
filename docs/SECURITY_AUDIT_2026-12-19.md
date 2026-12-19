# Iskra security audit — 19 December 2026

## Scope

- Git branch: `iskra/fix-launch-hardening-2026-12-19`
- Supabase project: isolated test project `exvtakhkwvfqhdsuajzk` (eu-west-1)
- Production and `main`: not changed.

## Confirmed finding fixed

### Account deletion reauthentication was account-wide, not session-bound

The client re-entered the password, but the Edge Function only checked `user.last_sign_in_at`. That timestamp is shared by the account, so a recently authenticated session on another device could make an older still-valid bearer token appear fresh.

Fix:
- Verify the exact bearer token and read its `session_id` claim.
- Require the matching `auth.sessions` row to belong to the same user and have been created within the previous 10 minutes.
- The verifier is `SECURITY DEFINER`, uses an empty `search_path`, and can be executed only by `service_role`; its body also checks the request JWT role.
- The `delete-account` Edge Function still requires JWT verification and now rejects old or mismatched sessions before touching Storage or Auth.

## Controls inspected

- RLS is enabled on application tables in `public` and internal tables in `private`.
- Authenticated profile reads are column-limited; school, grade and visibility controls are not directly selectable.
- Direct messages are participant-scoped and filtered for blocks. The update trigger protects sender/recipient metadata and read-state integrity.
- Group messages, direct messages and reports have database-side per-user rate limits.
- Moderator RPCs check the role in `app_metadata`, not user-editable metadata.
- All 18 authenticated application `SECURITY DEFINER` RPCs inspected have an empty `search_path` and perform their own user/role checks. Their Supabase lint warning reflects the intentional authenticated RPC surface; revoking execution indiscriminately would break application features and is not a security fix.

## Remaining checks / decisions

1. Verify in Supabase Dashboard that `private` is absent from Data API → Exposed schemas, then verify an authenticated REST request to a private helper is rejected. SQL grants alone do not prove the API schema allowlist.
2. The `avatars` bucket is public. Uploads are constrained to the user's own path, JPEG and 2 MiB, but public URLs are readable without authentication. Confirm whether public avatar visibility is an intentional product decision before release.
3. Leaked-password protection remains disabled on the current Free plan. Enabling it requires a plan/cost decision.
4. Two-account browser/API integration tests and a disposable-account deletion E2E test remain unrun; no real user accounts or credentials were used in this audit.
5. The isolated test project is in Ireland. Confirm the production data region, privacy/consent documents, legal operator and applicable data-transfer obligations before public launch.

## Verification limits

The SQL regression checks function privileges, the empty search path, rejection of non-service-role calls and rejection of non-existent sessions. There were no sessions created in the preceding 10 minutes during this audit, so the positive fresh-session branch still needs the two-account E2E test. The Edge Function deployment was verified on the isolated test project only.
