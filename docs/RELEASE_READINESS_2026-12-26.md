# ISKRA SPORT — release readiness snapshot
**Date:** 26 December 2026  
**Repository:** `cernenkoyevgeniy-png/Iskra`  
**Working branch:** `iskra/local-supabase-ci-2026-12-26`  
**Pull request:** [#11 — Add local Supabase migration and SQL regression CI](https://github.com/cernenkoyevgeniy-png/Iskra/pull/11)  
**Release decision:** **NO-GO for public users. Preview / engineering QA only.**

This is a current evidence snapshot, not a legal opinion, certification, or claim that all user journeys have passed.

## Verified technical work

- CI run [#51968221087](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/51968221087) passed on commit `02f68a3e70687137037dda9d92dec3dee88381b2`.
- `verify` passed: unit tests, TypeScript, lint with zero warnings, dependency advisory inventory, production dependency audit, and production build.
- `local-database` passed: a fresh local Supabase stack was started; all repository migrations were applied from an empty database; every `tests/sql/*.sql` regression suite passed; the two-account client-session API smoke test passed.
- The two-account smoke test exercised group membership/invitations, group messages, DMs/read receipts, message immutability, blocking and conversation filtering. Temporary Auth accounts were deleted by the test cleanup.
- The remote `staging-integration` job was **skipped**. It is not covered by the local smoke test.
- The repository contains **97 migration files**. The currently connected Supabase project has **58 migrations recorded**. The local CI reset proves the repository's full migration chain works locally; it does not prove that the connected cloud database has the same schema.
- The connected Supabase project is `ACTIVE_HEALTHY`, PostgreSQL 17.11, region `eu-west-1` (Ireland). No cloud migrations were applied as part of this readiness pass.
- The `delete-account` Edge Function is active (version 7) with JWT verification enabled. This does not substitute for the still-required disposable-account end-to-end deletion test.
- Supabase checks currently report no critical finding. They report the leaked-password protection warning, three informational deny-by-default private-table findings, and eight unused-index suggestions. The unused indexes have not been removed without workload evidence.
- Vercel deployment for commit `02f68a3e70687137037dda9d92dec3dee88381b2` reached `READY`. It is a Preview deployment, not Production, and Vercel SSO protection is enabled.
- Vercel has no Supabase environment variables scoped to the current working branch. Existing keys found in the project are tied to other historical branches; they were not copied. This branch must be connected only to a separately prepared staging database whose schema matches the code.
- The Auth provider now fails closed when Supabase environment variables are missing: it does not initialize a session against a guessed localhost host or placeholder key. This change is on the working branch and requires a fresh CI run before it can be considered verified.

## Functional release blockers

| Area | Evidence / current state | Required closure evidence |
|---|---|---|
| New user registration | The current Auth screen explicitly says registration is temporarily closed. | Approved operator/legal/age model, final consent texts, a controlled signup flow, and real disposable-account signup test. |
| Email delivery | Resend currently returns no registered sender domains. Password recovery and OTP delivery have not been proven. | An operator-owned sender domain, DNS verification, SMTP configuration, and successful signup/resend/password-recovery delivery tests. |
| Cloud schema parity | 58 migrations recorded in the connected project vs 97 migration files in the repository. | A dedicated staging environment with a reconciled migration history and successful remote reset/integration checks. Do not blindly apply the missing migrations to the current connected project. |
| PostgREST schema exposure | The actual Exposed Schemas allow-list has not been verified through the Supabase Dashboard. | Confirm `private` is absent from Data API → Exposed Schemas, then run authenticated and anonymous REST negative-access tests. |
| Account deletion | Edge Function is active with JWT verification. | Disposable-account E2E covering re-authentication, exact confirmation, avatar/object cleanup, session invalidation, cascades, retries, and moderation-evidence retention policy. |
| Browser acceptance | Visual browser QA and full user journeys have not been completed. The Preview is protected by SSO; the connected browser-QA service did not start. | Signed-out landing/auth review plus two-account UI acceptance against a dedicated staging Preview. Record browser, viewport, build commit, and outcomes. |
| Moderator operations | An in-app moderator counter is not a staffed duty rota. | Named and trained adult operators, at least two trained moderators plus a safeguarding lead, coverage hours, P0/P1 escalation, appeals, conflict-of-interest rules, and audit review. |
| In-person sports events | Server-side event publication safety gate is designed closed by default. | Verify an adult operator outside the app, formally assign the trusted role, verify venues/supervision, and only then have the database owner deliberately enable publication. Keep the gate closed meanwhile. |
| Privacy and retention | Privacy, personal-data consent, and retention documents remain drafts/placeholders. | Operator details, purposes/legal grounds, processors, regions, contacts, retention/deletion schedule, final approved documents, and a process for data-subject requests. |
| Data region / messaging obligations | The connected project is in Ireland, while the initial target market is Moscow. Data residency and messaging-service classification have not been legally resolved. | Written review by a qualified local privacy/technology lawyer before production processing or choosing the production data region. |

## Safety and privacy release rules

1. Do not use the current connected project as Production or treat its current schema as reconciled with the repository.
2. Do not enable public registration while the age/guardian, privacy, moderation, and data-region requirements remain unresolved.
3. Keep public in-person event publishing disabled until a real adult operator is independently verified and formally assigned.
4. Do not publish private locations, school information, phone numbers, or participant rosters. Keep only the minimum venue information required by the approved safety model.
5. Do not claim that a green CI run certifies the website, mobile behavior, accessibility, load handling, legal compliance, or real-world safeguarding.
6. Do not merge this draft PR into `main` or switch Production until all applicable gates above have evidence and the operator explicitly approves the release.

## Recommended release sequence

- [ ] Appoint the responsible operator and safeguarding/moderation team.
- [ ] Obtain written legal review for data residency, personal-data processing, age/guardian requirements, and messaging obligations.
- [ ] Choose and configure the approved Production/staging data region; reconcile the complete 97-migration chain on a dedicated staging environment.
- [ ] Verify PostgREST Exposed Schemas and negative REST access tests.
- [ ] Configure and verify operator-owned SMTP; run disposable-account email flows.
- [ ] Configure branch-scoped Preview environment variables from the dedicated staging project only.
- [ ] Run remote two-account API tests and browser acceptance for signup, sign-in, matches, comments, images, block/report, groups, DMs, moderation, and account deletion.
- [ ] Test responsive layouts at supported mobile and desktop viewports; separately run accessibility, performance, backup/restore, and incident-response checks.
- [ ] Obtain documented release approval; then merge through the reviewed PR and deploy to Production in a controlled rollout.

## Current code change in this release-preparation branch

The Supabase client no longer uses `http://localhost` and a placeholder key as a silent fallback. When its public environment variables are missing, automatic session persistence/refresh/URL detection are disabled and the provider shows the existing configuration warning instead of attempting authentication against an invented host. This change must pass the fresh CI run attached to the PR before it is treated as verified.
