# Iskra-staging deployment and hosted acceptance — 28 December 2026

## Fixed target

The dedicated staging project was created on 28 December 2026:

- Name: `Iskra-staging`
- Project ref: `gukdrvrqjcffgtyzaqpn`
- Region: `eu-west-1`
- API URL: `https://gukdrvrqjcffgtyzaqpn.supabase.co`
- Initial status: `ACTIVE_HEALTHY`

The connected shared project `exvtakhkwvfqhdsuajzk` is forbidden as a test or deployment target. The integration guard accepts only the fixed Iskra-staging project ref and URL.

The new staging project was initially empty: no migrations, application tables or Edge Functions. No migration has yet been applied to it. Do not use the MCP `apply_migration` action for the repository's migration files: it generates server-side migration versions that do not match the repository timestamps. Use the pinned Supabase CLI workflow below.

## What CI now does

The `staging-integration` job in `.github/workflows/ci.yml` is opt-in. When repository variable `ISKRA_RUN_INTEGRATION_TESTS` is exactly `true`, and all required secrets exist, CI:

1. Validates the exact staging URL and project ref, and rejects the connected shared project or any other project.
2. Links the Supabase CLI v2 to the fixed staging project.
3. Runs `supabase db push --linked --yes` to apply the timestamped migration chain from the repository.
4. Prints `supabase migration list --linked` for the deployment record.
5. Deploys only the reviewed `delete-account` and `dispatch-moderation-alerts` Edge Functions to the same fixed staging ref, then lists deployed functions. JWT verification remains enabled; the workflow never uses `--prune`.
6. Runs the existing hosted two-account integration suite.

The hosted suite checks Auth `disable_signup=true`, verifies that a direct public signup attempt is rejected, and expects direct `private`-schema PostgREST relation/RPC requests to fail with `PGRST106` for anon and both authenticated test users. It also exercises the existing group, DM, privacy and block-filtering flows.

The CLI is deliberately pinned to `v2.stable`; do not silently upgrade it to v3 in this workflow. Supabase documents CLI v3 target and confirmation changes here: https://supabase.com/docs/guides/local-development/cli/migrating-to-v3.

## One-time adult-owner setup

A responsible adult who controls the Supabase and GitHub project accounts must complete these steps. Do not send passwords, access tokens, test-account credentials, or identity documents in this chat or commit them to the repository.

### 1. Configure staging-only security settings

In the Supabase Dashboard, select **Iskra-staging** (verify the project ref above):

- In Auth settings, disable public signups so `GET /auth/v1/settings` reports `disable_signup: true`.
- In **Project → Integrations → Data API → Exposed schemas**, ensure `private` is absent. Keep the exposed list limited to reviewed public schemas (currently `public` and `graphql_public`).
- Do not change the connected shared project or Production.

The integration suite is designed to fail if either setting is wrong; a closed registration button in the frontend is not sufficient.


### 2. Configure staging-only Edge Function settings

After the staging Preview origin is confirmed, set the Edge Function secret `APP_ALLOWED_ORIGINS` in **Iskra-staging only** to the exact HTTPS origin(s) that must call `delete-account`. Do not use wildcards. If this setting is empty, the function intentionally rejects browser-origin requests.

The moderation alert sender is deployed as code but remains inert until a responsible adult has approved and configured a dedicated staging receiver. Its required function secrets are `MODERATION_ALERT_WEBHOOK_URL`, `MODERATION_ALERT_WEBHOOK_SECRET` (at least 32 characters), and `MODERATION_ALERT_WEBHOOK_ALLOWED_HOSTS` (exact DNS hostnames only). Keep these secrets unset until the receiver, signature verification, idempotency handling and test route are ready; the function returns HTTP 503 rather than dispatching when configuration is incomplete. Do not point staging alerts at a real-user or production receiver.

### 3. Create two disposable staging test accounts

Create two separate accounts in the **Iskra-staging** Auth user administration interface. They must be disposable, controlled by the responsible adult, and contain no real personal data. Public signup must remain disabled. Do not reuse a founder, adult safety operator, reviewer, or real end-user account.

Record their sign-in email addresses and passwords privately for GitHub Actions secrets. The tests sign in as both accounts and exercise temporary groups/DM/privacy operations; do not use personal accounts.

### 4. Add GitHub Actions repository secrets

In GitHub: **Iskra → Settings → Secrets and variables → Actions → New repository secret**.

Add these exact names:

| Secret name | Value |
|---|---|
| `SUPABASE_ACCESS_TOKEN` | A project-scoped Supabase access token with only the permissions needed to link and deploy migrations to Iskra-staging. Do not use an unrestricted organization-wide token. |
| `ISKRA_STAGING_DB_PASSWORD` | The database password for Iskra-staging. Reset it in the staging project's Dashboard first if the original value is unavailable. |
| `ISKRA_TEST_USER_A_EMAIL` | Email for disposable staging test account A. |
| `ISKRA_TEST_USER_A_PASSWORD` | Password for disposable staging test account A. |
| `ISKRA_TEST_USER_B_EMAIL` | Email for disposable staging test account B. |
| `ISKRA_TEST_USER_B_PASSWORD` | Password for disposable staging test account B. |

Never add a `service_role` key to client code or expose it in logs. The workflow does not require the service-role key.

### 5. Add the public staging key as a repository variable

In GitHub: **Iskra → Settings → Secrets and variables → Actions → Variables → New repository variable**.

Add:

| Variable name | Value |
|---|---|
| `ISKRA_STAGING_PUBLISHABLE_KEY` | The modern Iskra-staging public publishable key (`sb_publishable_...`) from API settings. |

This key is intentionally public and is not a service-role or secret key. Store it as a repository **variable**, not as a secret. CI maps it to the runtime variable `ISKRA_TEST_SUPABASE_ANON_KEY` for the Supabase client integration tests. Never use a key from the connected shared project or Production.

### 6. Enable the hosted job

In **Settings → Secrets and variables → Actions → Variables**, add repository variable:

- Name: `ISKRA_RUN_INTEGRATION_TESTS`
- Value: `true`

After those settings and secrets are in place, the next update to PR #12's branch triggers CI. The staging job first deploys migrations and then runs hosted tests. Review the complete job log and verify that both deployment and integration steps pass.

## Current status at creation time

- CI #1049 completed successfully for `verify` and `local-database`.
- CI #1049's `staging-integration` job was **SKIPPED** because the opt-in hosted integration configuration was not enabled.
- The staging project is created and healthy, but its database is still empty.
- Hosted Auth and Exposed Schemas have not yet been independently verified.
- PR #12 remains Draft/unmerged. Do not merge it until the hosted staging job passes and the independent adult-safety and legal gates are approved.
- Public signup, event/match publication and production deployment remain closed.

## Safe operating rules

- This workflow is restricted by code to the one staging project ref. Do not weaken that target check.
- Never point it at `exvtakhkwvfqhdsuajzk` or any Production project.
- Do not set public signup or match/event publishing to enabled as part of staging setup.
- A successful hosted integration job is technical staging evidence only; it is not legal approval, adult safeguarding approval, or production release approval.


## Latest verification — 28 December 2026

CI [#1052](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52346054999) completed for branch head `515e1d2b4a06a91ee759c50ed4b97c49a823b0f2`:

- `verify`: **SUCCESS** — 128 tests, 127 passed, 1 intentionally skipped (hosted two-account test is opt-in); TypeScript, lint, dependency advisory checks, production dependency audit and production build passed.
- `local-database`: **SUCCESS** — the complete 116-file migration chain applied from an empty local database, all 46 SQL regression files ran, and the isolated two-account Auth/PostgREST test passed. Disposable local accounts were deleted.
- `staging-integration`: **SKIPPED** — required owner-managed repository variable and secrets are not yet configured. This is not a hosted staging pass.

Staging inventory still reports zero applied repository migrations, zero application tables and zero Edge Functions. Its system schemas (Auth, Storage, Realtime and Vault) are Supabase-managed and are not application tables.

The unit-test fixture with a placeholder staging ref was corrected to the actual dedicated project ref. The exact-target guard now accepts only `gukdrvrqjcffgtyzaqpn` and rejects the connected shared project and all other refs.

## Remaining owner-controlled blockers

A project owner must complete the one-time setup in section 3 before hosted CI can run: set staging Auth `disable_signup=true`, exclude `private` from managed Exposed Schemas, create two disposable test accounts, add the staging-only GitHub Actions secrets, and enable the opt-in repository variable. No passwords, access tokens or account credentials should be sent in chat.

The shared project and Production remain untouched. Keep PR #12 Draft/unmerged and public launch **NO-GO** until hosted staging checks, adult safeguarding and legal gates are independently completed.


## Public staging key in CI

Supabase publishable keys beginning with `sb_publishable_` are public by design; they are not service-role or secret keys.

To keep the read-only `staging-config-audit` independent from owner-managed GitHub settings, its workflow pins the publishable key belonging only to **Iskra-staging**. The job uses it only for GET requests to verify Auth signup settings and PostgREST schema isolation. Never replace it with a key from the connected shared project or Production.

The hosted two-account `staging-integration` job still reads `ISKRA_STAGING_PUBLISHABLE_KEY` from GitHub repository Variables, because it maps that value to the test client. Add the same Iskra-staging public key there together with the staging-only access/database credentials and disposable test-account secrets. Keep all credentials separate and staging-only.

Pinning the public key removes one unnecessary read-only audit dependency; it does not bypass or prove the managed Auth and Exposed Schemas settings, and it does not remove any credentials required for migration deployment or two-account tests.


## Hosted staging audit — 29 December 2026

CI [#1115](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52483665999) completed on branch head `6c156331521301c78cd3c719e76b48dc046a8c8e`:

- `verify`: **SUCCESS** — unit tests, typecheck, lint, dependency advisory checks, production dependency audit and production build.
- `local-database`: **SUCCESS** — fresh local Supabase stack, full migration chain from empty DB and SQL regression/two-account tests.
- `staging-config-audit`: **FAIL** due only to Auth `disable_signup` not being `true`.
- Hosted Data API negative probe: **PASS** — request selecting `private` returned HTTP 406 / `PGRST106`, confirming `private` is not exposed through the hosted PostgREST API at the time of this check.
- `staging-integration`: **SKIPPED** — owner-managed deploy credentials and two disposable test accounts are not configured.

The staging project still has no repository migrations or Edge Functions. No hosted database migration, Auth setting, function deployment, Production data or Production configuration was changed.

### Remaining owner action

In [Iskra-staging Auth providers](https://supabase.com/dashboard/project/gukdrvrqjcffgtyzaqpn/auth/providers), disable **Allow new users to sign up** / public signups and save. This must cause `GET /auth/v1/settings` to return `disable_signup: true`. Do not disable existing-user sign-in. The read-only CI audit is the acceptance test.

No free connected Supabase action currently exposes the managed Auth configuration update endpoint, and the browser automation path is unavailable without a paid wallet top-up. Do not attempt to simulate this platform setting with SQL or mark it complete without the hosted Auth response.

Once Auth is fixed, add staging-only deployment credentials and two disposable users as described above; then rerun the opt-in hosted integration. Keep PR #12 Draft/unmerged and release **NO-GO**.


## Exact-head verification — 29 December 2026

CI [#1116](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52486197842) ran on current PR head `17e7dbb7dc87db7b2b074eed0f14f152d93ebdf0`.

- `verify`: **SUCCESS** — tests, typecheck, lint, dependency checks and production build completed. The build reports a non-blocking large HEIC-conversion chunk; HEIC conversion is loaded on demand, not in the initial application entry.
- `local-database`: **SUCCESS** — the repository migration chain applied to a fresh local Supabase database; SQL regressions including group invitation lifecycle passed; isolated local two-account Auth/PostgREST integration passed and deleted its disposable users.
- `staging-config-audit`: **FAIL / intentional release blocker** — hosted Auth returned `disable_signup !== true`. The same read-only run's `private` schema probe returned HTTP 406 / `PGRST106`.
- `staging-integration`: **SKIPPED** — owner-managed deployment credentials, disposable staging accounts and the explicit opt-in variable are not configured.

The hosted staging project remains `ACTIVE_HEALTHY`, with **zero repository migrations and zero deployed Edge Functions**. No repository database migration, Edge Function, managed Auth setting, Production resource or `main` branch was changed.

The hosted Data API probe above is a pre-deployment check against the currently empty staging project. After migrations are deployed, the hosted two-account suite must repeat the direct `private` relation and helper-RPC denial checks for `anon` and both disposable authenticated accounts. That post-migration hosted evidence does not exist yet.

The frontend continues to display registration as closed, but this is not equivalent to disabling Supabase Auth signup. Because `disable_signup` is not `true`, **direct Auth API signup is not yet certified as blocked**. Do not weaken or skip this gate.

Current release decision: **NO-GO**. Keep PR #12 Draft/unmerged and do not deploy to Production.
