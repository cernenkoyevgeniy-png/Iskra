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
- Replace the broad SELECT policy with an operation-aware policy that permits signed URL creation, signed downloads and authenticated reads, but excludes object listing. The allowlist follows Supabase Storage's current operation names.
- Permit reads only for the owner or profiles visible under the app's hidden-profile and block rules.
- Restrict object write/update/delete to exactly `{user_id}/avatar.jpg`, JPEG, maximum 2 MiB.
- Replace public URLs in profile records with path references plus a cache version marker; reject arbitrary external avatar URLs using a profile CHECK constraint.
- The frontend now resolves profile avatar references to short-lived signed URLs (5 minutes) and caches them briefly.

### Private RLS helpers exposed cross-user boolean details if the private schema were accidentally exposed

The DM insert policy had directly called helper functions that returned a target user's DM privacy mode and tested arbitrary user pairs for matches, prior DMs and block state.

Fix:
- Replace the DM insert policy's direct helper calls with one scoped `private.can_send_direct_message(recipient_id)` SECURITY DEFINER function that checks only the authenticated caller's ability to message that recipient and returns a boolean.
- Revoke authenticated execution of `private.get_dm_privacy`, `private.has_match` and `private.has_prior_dm`.
- Scope `private.has_block` so at least one endpoint must equal `auth.uid()`; arbitrary third-party pair probes return false.
- All changed helpers retain an empty `search_path`.

## Controls inspected

- RLS is enabled on application tables in `public` and internal tables in `private`.
- Authenticated profile reads are column-limited; school, grade and visibility controls are not directly selectable.
- Direct messages are participant-scoped and filtered for blocks. The update trigger protects sender/recipient metadata and read-state integrity.
- Group messages, direct messages and reports have database-side per-user rate limits.
- Group creation is limited to 5/hour, invitations to 20/hour, joins to 10/minute and Match swipes to 60/minute. These limits are enforced by database triggers and serialized with transaction advisory locks.
- Moderator RPCs check the role in `app_metadata`, not user-editable metadata.
- All 18 original authenticated application RPCs were inspected. Eight were safely converted from `SECURITY DEFINER` to `SECURITY INVOKER` with narrow grants and RLS policies: `list_conversations`, `list_my_groups`, `list_my_invitations`, `list_my_matches`, `create_group`, `create_group_invitation`, `decline_group_invitation`, and `join_group`, and `update_report_status`. The conversion preserves an empty `search_path`.
- The remaining 9 public RPCs retain `SECURITY DEFINER`: `accept_group_invitation`, `get_match_cards`, `get_profile_visible`, `list_recommended`, `list_reports`, `record_swipe`, `search_by_school`, `search_profiles`, and `search_public_groups`. Their current behavior relies on masked profile columns, cross-user match/swipe state, aggregate group membership, or moderator-only report data. They still require individual redesign/verification; their lint warning is not waived merely because a function has an authentication check.
- After the conversion, the Supabase security check reports 9 (down from 18) `authenticated_security_definer_function_executable` findings. The separate leaked-password-protection warning remains.

## Additional RLS-backed RPC conversion — 19 December 2026

Migration `20261219194251_scope_safe_app_rpcs_to_invoker` converts eight RPCs that can work safely under ordinary caller privileges. It adds narrow column grants and RLS policies for creator-owned group creation, self-only public-group joining, admin invitations, invitee-only declines, own conversations/groups/invitations/matches, and the relationship-scoped profile/group rows needed by those reads.

The invite-list RPC uses a left join for inviter display data so an invite remains visible to its intended recipient without bypassing profile visibility. Regression file `tests/sql/059-safe-rpcs-invoker-regression.sql` passed against the isolated test project. The test exercised existing conversations and memberships, pending invitation visibility for a private group, public-group self-join, creator-admin group creation, and invite decline; it rolled back all fixtures.

A follow-up migration, `20261219204155_convert_moderator_report_update_to_invoker`, converts `update_report_status` to `SECURITY INVOKER`. It grants only the required report status/audit columns and adds moderator-only UPDATE/INSERT RLS policies based on trusted `app_metadata`. Regression file `tests/sql/060-moderator-report-invoker-regression.sql` passed: a moderator could change status and write an audit log, while a non-moderator was denied. Test fixtures were rolled back.

The remaining 9 RPCs were not mechanically changed. Their current result sets or writes depend on restricted columns or cross-user state that ordinary table grants/RLS do not safely expose. A future conversion needs either narrower private helper APIs or a redesign of the relevant data model. Removing privileges now would either break functionality or disclose fields such as private school/grade settings, hidden-from-match preferences, incoming swipes, or moderator details.

## Remaining checks / decisions

1. Confirm in Supabase Dashboard that `private` is absent from Data API → Exposed schemas, then verify an authenticated REST request to a private helper is rejected. SQL grants alone do not prove the API schema allowlist.
2. Leaked-password protection remains disabled on the current Free plan. Enabling it requires a plan/cost decision.
3. Two-account browser/API integration tests and a disposable-account deletion E2E test remain unrun; no real user accounts or credentials were used in this audit.
4. The isolated test project is in Ireland. Confirm the production data region, privacy/consent documents, legal operator and applicable data-transfer obligations before public launch.

## Verification limits

The SQL regression checks function privileges, the empty search path, rejection of non-service-role calls and rejection of non-existent sessions. There were no sessions created in the preceding 10 minutes during this audit, so the positive fresh-session branch still needs the two-account E2E test.

The private avatar bucket has no uploaded objects in the isolated test project at the time of this change. The new policy and path checks are verified in SQL; authenticated upload, signed-URL creation, visibility denial and avatar rendering still need a browser/API test.

Database regression tests cover the new helper grants and caller-scoped block predicate. The DM privacy modes were exercised transactionally: all permits, matches requires a match, none requires an existing thread, and either-direction blocking overrides the mode. The 5/20/10/60 action limits were also exercised transactionally using disposable test users; the sixth group, 21st invitation, 11th join and 61st swipe were rejected, and fixtures were rolled back.

The `private` schema exposure list could not be read from the available database connection and must be confirmed in Supabase Dashboard. This audit does not claim that it is excluded from PostgREST.

The Edge Function deployment was verified on the isolated test project only. This branch is a protected preview, not production.

The isolated test project's rate-limit migration was applied twice through the migration tool. Both applications were idempotent and produced the same final triggers/function/constraint; the two matching timestamped migration files are retained in this branch to preserve remote migration-history parity. The new migration files now use the exact versions recorded by the isolated database. Reconcile this history during any later promotion review rather than manually deleting managed migration records.
