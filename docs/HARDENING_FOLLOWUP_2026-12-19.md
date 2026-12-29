# Iskra — technical hardening follow-up

**Date:** 19 December 2026  
**Scope:** isolated Supabase test project `exvtakhkwvfqhdsuajzk`, Git branch `iskra/fix-launch-hardening-2026-12-19`, protected Vercel Preview.  
**Production / main:** unchanged.

## Changes applied

- Migration 053 pins all 18 authenticated application `SECURITY DEFINER` RPCs to an empty `search_path`. This reduces name-resolution risk while preserving the explicit app RPCs and their authenticated authorization checks.
- Migration 053 updates the conversation preview and unread-count logic so a soft-deleted latest DM is shown as `Сообщение удалено`, and soft-deleted unread messages do not contribute to unread totals.
- Migration 054 fixes peer resolution for incoming messages. Previously the lateral lookup used the current row's recipient ID as the peer in both message directions; when the current user was the recipient, that could look up a conversation with themselves and omit the incoming chat.
- The client-side unread badge query now also filters `deleted_at IS NULL`.
- Added rollback regression SQL for both conversation directions, deleted-message placeholders, and unread counts.

## Verification

- Migrations 053 and 054 applied successfully to the isolated test database.
- SQL catalog check confirms all 18 public application SECURITY DEFINER RPCs have `search_path = ''`.
- Regression 054 passed: incoming and outgoing conversation rows are returned, deleted-message placeholder is visible to both participants, deleted unread rows are excluded, and a remaining non-deleted unread row is counted. Test fixtures are rolled back.
- Existing SQL regression 048 passed: group RLS, invitations, group and direct messages, read receipts, Match, report privacy, moderation authorization/audit, block enforcement, admin succession and empty-group cleanup.
- Existing SQL regression 049 passed: new public tables/functions do not inherit client-role access; service_role defaults remain available.
- GitHub Actions CI run #253 passed: unit tests, TypeScript, lint, dependency advisory inventory, production dependency audit and production build.
- The two-account integration job was skipped because disposable test account secrets and the opt-in variable are not configured.
- Vercel Preview for this branch reached READY. It is an SSO-protected preview and is not production.

## Still open — owner or external action required

1. Confirm in Supabase Dashboard that `private` is absent from the PostgREST exposed-schema allowlist, then make a real authenticated Data API request that must be rejected. SQL role grants alone do not prove the API allowlist.
2. Provide an owned sender domain and DNS access; configure custom SMTP and verify signup OTP, resend and password-reset delivery.
3. Configure two disposable Auth test users through secure GitHub Actions secrets and run the opt-in two-account integration job; complete the browser acceptance checks.
4. Run account-deletion E2E only against a disposable account.
5. Decide whether public avatar reads are intended. The current `avatars` bucket is public; uploads are limited to JPEG and 2 MiB.
6. Leaked-password protection remains disabled on the current Free plan; enabling it requires a plan/cost decision and explicit owner approval.
7. Complete the privacy/consent texts, operator identity, legal bases, retention and deletion schedule, age/guardian model, data-region and cross-border transfer review with a qualified adult/legal owner. The test project is in Ireland; it must not automatically become the production region.
8. Define incident escalation and adult safeguarding coverage before opening registration to a broad school-age audience. The project owner can be the day-to-day moderator, but should not be the only safety escalation point.

## Release decision

**Technical Preview: READY for continued testing. Public global launch: NO-GO until the external, legal, email, integration and safeguarding gates above are closed.**

Do not merge this branch to `main`, change production resources, or expose the isolated test project to real users as part of this follow-up.
