# Iskra Sport — release gate checklist (28 December 2026)

This document is an operational checklist, not evidence that a gate has passed. Keep the public launch disabled until every applicable gate has an owner, evidence and an explicit sign-off.

## 1. Current verified state

- PR #12 is open, Draft and unmerged.
- Current branch head `8c6d7ad50d98470c4fb17cae290a40502f1e9c47` passed CI #1048.
- CI local database applied the full migration chain from an empty local database, ran all SQL regression scripts (including 094–096), and passed the disposable two-account local Auth/PostgREST integration.
- Hosted staging integration is skipped. It is not a hosted acceptance pass.
- The connected hosted Supabase project still has 104 migrations; latest `20261226211929`.
- Hosted report RPCs and four legacy RLS policies still trust the stale moderator JWT claim. The remediation is not applied to the connected project.
- Hosted `private.safety_staff_assignments` does not exist; `operator_verified=false`; `publishing_enabled=false`.
- The only deployed Edge Function observed is `delete-account` v8. `dispatch-moderation-alerts` is not deployed.
- Supabase Security Advisor: 17 RLS/no-policy tables (intentionally deny-by-default), 38 unused-index notices (informational), Leaked Password Protection disabled.
- Hosted Auth `disable_signup` and the Data API Exposed Schemas list are not yet verified.

## 2. Staging without a paid Supabase branch

The organization is on the Free plan and currently has one project. Supabase returned a base project cost quote of $0/month for a second project. No new project has been created; the project owner must explicitly choose the organization before creation. Keep all usage inside the Free plan limits and do not enable paid add-ons or upgrade.

Do not use the paid Supabase branch option: its quote was $0.01344/hour.

After a separate Free staging project is approved and created:

1. Keep its credentials separate from the connected shared project and from Production.
2. Apply the full repository migration chain to the new empty staging database using the pinned Supabase CLI workflow.
3. Configure disposable test accounts controlled by the responsible adult project owner. Do not reuse real user accounts.
4. Supply staging-only CI secrets: project URL/ref, publishable/anon key, and the two disposable test-account credentials. Do not put secrets in commits, issues, or chat messages.
5. Run the existing `staging-integration` job. It must prove the staging project is separate from the connected application project.
6. Repeat the stale-moderator denial checks and active appointed Safety Operator positive controls over hosted Auth/PostgREST.

## 3. Hosted Auth and Data API checks

### Auth signup gate

- Check the hosted Auth setting through `GET /auth/v1/settings`; require `disable_signup=true`.
- Perform a direct signup-rejection probe against staging using a disposable address controlled by the responsible adult.
- Verify that existing approved users can still sign in and that account provisioning remains restricted to the owner-controlled process.
- Keep public signup closed until the negative test is recorded.

### Data API exposed schemas

Dashboard path: **Project → Integrations → Data API → Exposed schemas**.

- Confirm `private` is absent from Exposed schemas.
- Keep automatic exposure of new tables disabled unless a reviewed object is explicitly intended to be public.
- Run a negative PostgREST schema probe with `Accept-Profile: private` as `anon` and as an authenticated disposable test user; expect schema-not-exposed rejection.
- Run direct private-helper RPC probes for both roles; expect denial.
- SQL `USAGE` grants and local `supabase/config.toml` do not prove the hosted Exposed Schemas setting.

## 4. Adult safety staffing

Two distinct adults must be appointed only after the project owner independently checks, outside this chat:

- identity and age 18+;
- ownership of the correct Supabase Auth account;
- informed consent to the role;
- ability to perform the stated duties and maintain the required coverage;
- escalation route, backup coverage, availability and conflict-of-interest separation.

Roles are distinct: Safety Operator and independent Appeal Reviewer. The teen founder must not hold either safety role and must not review or appoint themselves. Do not upload identity documents or private adult details to the repository or this chat.

The database owner performs the owner-only appointment using the actual Auth UUIDs and the verification notes. Appointment does not itself enable publication. Keep publication disabled until all release, venue, supervision and operational gates are separately approved.

## 5. Alerts and incident response

- Deploy `dispatch-moderation-alerts` only after staging validation.
- Configure a webhook endpoint controlled by the responsible adult/project operator, a strong signing secret stored only in Supabase secrets, allow-listed host, schedule, retry/deduplication and delivery logs.
- Test success, timeout, invalid signature, rejected host, duplicate delivery and retry exhaustion.
- Set an on-call rota with a named primary and backup adult, response expectations and escalation route.
- The client/queue must not auto-ban or auto-delete users. Human review remains mandatory.

## 6. Legal, guardian and privacy approval

An appropriately qualified adult/legal reviewer must approve the actual operating model and documents before public use. Confirm at minimum:

- minimum age and age-assurance model;
- guardian notice/consent model where applicable;
- roles of the operator/controller/processors and data-processing terms;
- lawful basis, collection minimization, user rights and deletion;
- retention schedule for accounts, messages, reports, media and audit evidence;
- hosting and data-transfer regions for every provider;
- incident handling and child-safety escalation procedures;
- rules for venue verification, adult supervision and offline sports activity.

Draft policies in the repository are not legal approval. Do not treat this checklist as legal advice.

## 7. Backup, restore and hosted acceptance

Before applying migrations to any shared hosted project:

1. Create an owner-controlled logical database export and separately export required Storage objects/metadata.
2. Store backup material in a private location outside the public repository and restrict access.
3. Restore the export to the separate staging project and record the result.
4. Verify profile, group, DM, match, report, media, consent and moderation-evidence invariants after restore.
5. Run hosted two-account tests for login, sign-out, private-schema denial, groups, DMs, privacy/block filtering, reporting, account restriction, appeal, account deletion and recovery email delivery.
6. Verify SMTP sender/domain, delivery and recovery links with disposable accounts.

The current Free plan quote does not create a verified backup/restore process. No restore test has been completed.

## 8. Launch decision

Public launch remains **NO-GO** until all P0 gates above are evidenced. Keep public signup and offline-match/event publishing closed. Keep PR #12 Draft/unmerged until the hosted staging run and independent safety/legal sign-offs are complete. Production migration and deployment require a separate release approval.


## Staging provisioned — corrective update, 28 December 2026

This section supersedes earlier statements in this checklist saying that no separate staging project had been created.

- A separate Supabase project **Iskra-staging** now exists in `eu-west-1`, project ref `gukdrvrqjcffgtyzaqpn`, status `ACTIVE_HEALTHY`.
- The new project was verified empty at creation: zero recorded migrations, zero application tables and zero Edge Functions. No migration has yet been deployed to it.
- Connected shared project `exvtakhkwvfqhdsuajzk` and Production remain untouched.
- CI #1049 on branch head `a71ba6a1235235e5677face0d51bd03cd36cdc97` completed **SUCCESS** for `verify` and `local-database`; `staging-integration` was **SKIPPED**.
- The CI staging job has now been wired to use the pinned Supabase CLI v2 and the fixed Iskra-staging ref. It deploys the complete repository migration chain with `supabase db push --linked --yes` before running hosted integration tests. It is intentionally opt-in via repository variable `ISKRA_RUN_INTEGRATION_TESTS=true`.
- The job requires the staging-only access token/database password plus two disposable Auth test accounts and their credentials, stored as GitHub Actions secrets. See [the staging deployment runbook](STAGING_DEPLOYMENT_2026-12-28.md).
- Auth `disable_signup=true` and hosted Data API Exposed Schemas must be configured on Iskra-staging before the hosted acceptance run; the tests fail closed if either check fails.

The staging migration deployment and hosted integration test are **not yet passed**. Keep the overall release decision **NO-GO** and PR #12 Draft/unmerged until those tests and independent adult-safety/legal approvals are complete.


## Latest CI evidence — 28 December 2026

CI [#1052](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52346054999) completed successfully for branch head `515e1d2b4a06a91ee759c50ed4b97c49a823b0f2`:

- `verify`: **SUCCESS** — 128 tests, 127 passed, 1 intentionally skipped, no failures; typecheck, lint, dependency checks and production build passed.
- `local-database`: **SUCCESS** — all 116 repository migrations applied from an empty isolated database, all 46 SQL regression suites passed, and the disposable two-account integration passed.
- `staging-integration`: **SKIPPED** — the one-time owner-controlled staging settings, test accounts, GitHub Actions secrets and opt-in variable are not yet configured.

The real staging project has been provisioned and the CI workflow is pinned to it. Its hosted DB remains empty until the owner completes the setup in [STAGING_DEPLOYMENT_2026-12-28.md](STAGING_DEPLOYMENT_2026-12-28.md). The settings `disable_signup=true` and exclusion of `private` from Exposed Schemas have not yet been verified.

Do not mark hosted staging, adult staffing, legal review, alerts/on-call, backup/restore or production acceptance as passed based on local CI. Overall release remains **NO-GO**.


## Added release gate: managed staging configuration audit

A new CI job runs read-only checks against the fixed staging project. It requires the managed Auth signup switch to be disabled and PostgREST to reject the private schema with `PGRST106`. It uses the `ISKRA_STAGING_PUBLISHABLE_KEY` repository variable (modern `sb_publishable_...` format), because a publishable key is public by design rather than a secret. The hosted two-account job maps this value to runtime variable `ISKRA_TEST_SUPABASE_ANON_KEY`. Until the existing staging-only secret is configured and both managed settings pass, CI reports this as an explicit failure rather than a silent skip. The hosted two-account suite remains separately opt-in.

Latest fully completed CI evidence before this job was added is #1052; the updated pipeline must pass again before marking implementation verified. Overall release remains **NO-GO**.
