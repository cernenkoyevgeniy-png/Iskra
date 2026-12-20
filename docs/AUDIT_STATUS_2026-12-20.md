# Iskra — audit status

**Date:** 2026-12-20  
**Scope:** GitHub branch `iskra/remediation-2026-12-20` and isolated Supabase project `exvtakhkwvfqhdsuajzk`. The `main` branch and production were not changed.

## Completed technical work

- Migration ledger: 65 SQL migration files in the branch and 65 recorded remote migrations in the test project.
- Nine client-facing RPCs now use public SECURITY INVOKER wrappers with private SECURITY DEFINER implementations, all with empty search paths.
- Consolidated duplicate permissive policies for profiles, groups and group_members, preserving the previous OR-authorization branches.
- Hardened eight legacy service-role-only public SECURITY DEFINER helpers to use an empty search_path; their bodies, grants and Auth trigger wiring remain intact.
- Wrapped moderator JWT role checks in scalar subqueries to eliminate RLS initplan warnings.
- Supabase Advisor: zero reported RLS performance warnings after the latest migration.
- RLS is enabled on all 14 public tables. The anon role has no direct SELECT privilege on them.
- Three internal private tables have RLS enabled and no direct table privileges for anon/authenticated.
- Storage bucket `avatars` is private, with a 2 MiB file limit and JPEG-only uploads.
- Account-deletion Edge Function is active (version 5), JWT-protected, verifies a recent session, recursively removes user avatar files and then deletes the Auth user. CORS allowlist includes the current remediation branch preview alias.
- SQL regression tests 061, 062 and 063 passed on the isolated test database. Earlier SQL preflights 045, 048, 049 and 054 were also recorded as passing.

## Latest CI

Workflow run #309 for code commit `f2f0450d6bd2fa449ea2ede879ce37a7b5cca66d` succeeded for:

- dependency installation;
- unit tests;
- TypeScript typecheck;
- ESLint;
- dependency advisory inventory;
- production dependency audit;
- production build.

The `staging-integration` job was skipped because the opt-in repository variable and test-account secrets are not configured. This is not a successful E2E result.

## Remaining automated/database findings

- **Warning:** `auth_leaked_password_protection` remains disabled. Supabase documents leaked-password protection as available on Pro and above; it cannot be enabled on the current Free plan.
- **INFO:** Three `rls_enabled_no_policy` findings concern private tables whose direct privileges are revoked. This is intentional; adding permissive policies would weaken isolation.
- **INFO:** Eight indexes are currently unused according to database statistics. They are retained because a small test workload is insufficient evidence to delete them.
- **Manual check:** confirm in Supabase Dashboard → API → Exposed schemas that `private` is not exposed through the Data API. SQL role configuration alone did not establish the dashboard setting.

## Remaining launch blockers

1. Configure and test SMTP delivery for signup confirmation, OTP resend and password recovery. A code-level review cannot prove external email delivery.
2. Run the two-account integration suite using two disposable test accounts in this test project; then separately verify account deletion with a disposable user.
3. Complete browser testing of registration/login, profiles, discovery, Match, DMs, group membership/invitations, block/report, avatars and recovery.
4. Finalize and legally review the privacy policy, community terms and separate personal-data consent. Current UI documents explicitly state that operator identity, contact, lawful basis, retention and minors' consent process are not yet finalized.
5. Assign an adult responsible operator and moderation coverage, including response times, escalation for threats/abuse and an account/data request process.
6. Verify real deployment origins and mail/domain settings in the owner dashboards.

These tasks require external configuration, test identities and human legal/operational decisions. The codebase must not be described as ready for public use by school-age users until these blockers are cleared.

## Related documents

- `docs/INTEGRATION_TESTS.md`
- `docs/SECURITY_DEFINER_RPC_ISOLATION.md`
