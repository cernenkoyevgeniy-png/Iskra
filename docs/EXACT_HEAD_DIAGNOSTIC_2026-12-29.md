# Iskra Sport — exact-head diagnostic snapshot

**Snapshot:** 29 December 2026, 12:24 Europe/Vilnius  
**Repository:** `cernenkoyevgeniy-png/Iskra`  
**PR:** [#12](https://github.com/cernenkoyevgeniy-png/Iskra/pull/12)  
**Branch:** `iskra/audit-remediation-2026-12-27`  
**Branch head at inspection:** `ee7080c6dde23a631e56b18f3f1a9c78a9f8cec3`  
**Release decision:** **NO-GO**

This is a read-only diagnostic record. No hosted database migration, Auth configuration, Edge Function, user account, Production resource, or `main` branch was changed during this inspection.

## 1. GitHub and CI

PR #12 is open, Draft, unmerged and mergeable. It contains 106 changed files, including 14 new timestamped SQL migrations for the current remediation set.

CI [#1117](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52488600207) completed on the exact branch head above:

| Job | Result | Meaning |
|---|---|---|
| `verify` | **SUCCESS** | Unit tests, TypeScript, lint, dependency advisory checks, production dependency audit and production build passed. |
| `local-database` | **SUCCESS** | Full migration chain applied to a fresh local Supabase database; SQL regression suite and local two-account Auth/PostgREST tests passed. |
| `staging-config-audit` | **FAIL** | Hosted staging Auth still reports `disable_signup !== true`. The independent private-schema probe passed. |
| `staging-integration` | **SKIPPED** | Owner-managed staging deployment credentials, two disposable Auth test accounts and opt-in variable are missing. |

The failed configuration job is not a code/build regression. Its log specifically records:

- `FAIL: staging Auth public signup is not disabled.`
- `PASS: private is not in the hosted Data API Exposed Schemas list.`

The successful private-schema probe is pre-deployment evidence against an empty staging project, not post-migration hosted acceptance.

## 2. Dedicated Supabase staging

Project: `Iskra-staging`  
Ref: `gukdrvrqjcffgtyzaqpn`  
Region: `eu-west-1`  
Status: `ACTIVE_HEALTHY`

Current inventory:

- Repository migrations applied: **0**
- Deployed Edge Functions: **0**
- Hosted application schema: not deployed
- Managed Auth public signup: **not disabled**
- Hosted Data API negative probe for `private`: **HTTP 406 / PGRST106**, before app migrations

Supabase Advisor returned no findings on this project and all Advisor check categories completed. This is not a clean application security assessment: the app schema is absent, so application tables, RLS policies and functions are not present to inspect.

The repository already contains a fixed-target CI workflow using pinned Supabase CLI v2. It deploys the migration chain only to this staging ref and deploys only the reviewed `delete-account` and `dispatch-moderation-alerts` functions. It must remain gated on the Auth setting and required owner-managed staging credentials. Do not bypass the failed configuration audit or use MCP `apply_migration` to recreate the repository's timestamped migration history.

## 3. Connected shared Supabase project — read-only findings

Project ref: `exvtakhkwvfqhdsuajzk`  
Region: `eu-west-1`  
Status: `ACTIVE_HEALTHY`

This is the connected shared project. It is **not** the dedicated Iskra-staging target and is not approved as a deployment substitute. No writes were performed.

Current inventory:

- Applied repository migrations: **104**
- Latest migration: `20261226211929 notification_unread_count_and_match_fk_indexes`
- Public application tables: **23**
- Deployed Edge Functions: **1** — `delete-account`, ACTIVE, version 8, JWT verification enabled
- Storage buckets: **2**, both private; image uploads restricted to JPEG with a 2 MiB limit

### Confirmed P1 authorization debt

The current hosted catalog still contains stale moderator-claim authorization in these internal report RPC implementations:

- `private.iskra_rpc_list_reports(text)`
- `private.iskra_rpc_update_report_status(uuid,text,text)`
- `private.iskra_rpc_count_new_reports()`

The report table policies also still include legacy `app_metadata.role = moderator` checks. The current branch contains replacement migrations and regression tests that require the active owner-controlled operator appointment. Those migrations pass local CI, but have **not** been deployed to a hosted database.

The private schema currently grants `USAGE` to `authenticated` (not to `anon`). Selected internal helper functions have `EXECUTE` grants for authenticated callers. SQL grants alone do not prove the managed PostgREST Exposed Schemas allow-list. The connected shared project's hosted `private` exposure state remains unverified.

### Advisor findings

| Finding | Count | Assessment |
|---|---:|---|
| Leaked Password Protection Disabled | 1 | Warning; Supabase docs state this feature is available on Pro and above. |
| RLS enabled, no policy | 17 | Informational. The inspected tables have no direct `anon` or `authenticated` table grants; preserve deny-by-default behavior. |
| Unused indexes | 38 | Informational. Do not drop indexes without workload evidence. |

The organization is intentionally staying on the Free plan. Leaked Password Protection therefore remains a documented plan limitation; do not upgrade or enable paid services as part of this work.

## 4. Vercel Preview

Project: `iskra-audit-preview`  
Latest deployment: [Preview](https://iskra-audit-preview-8pcid98a4-iskra15.vercel.app)  
Deployment ID: `dpl_GJLcx75EwXt7jGdVdM7zi3WvXVr7`  
State: **READY**  
Branch: `iskra/audit-remediation-2026-12-27`  
Commit: `ee7080c6dde23a631e56b18f3f1a9c78a9f8cec3`

Protection and environment checks:

- SSO protection is enabled for **all** deployments.
- Password protection is disabled; SSO remains enabled.
- Branch-scoped Preview variables are present for `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`.
- Both variables are specific to the Iskra-staging target; values were not decrypted or copied into this report.
- Runtime log query returned no error, fatal or warning entries for this deployment in the last 50 minutes.

The SSO-protected Preview is suitable for restricted review, not public launch.

## 5. Release blockers

1. An adult project owner must disable public signup in the managed **Iskra-staging Auth** settings. The acceptance check must show `GET /auth/v1/settings` returning `disable_signup: true`, while existing-user sign-in remains available.
2. The owner must configure staging-only CI secrets: Supabase access token, staging database password, and credentials for two disposable staging Auth users. Credentials must remain in the provider secret manager, never in chat or source control.
3. Run the fixed-target staging workflow: apply timestamped migrations, deploy only the two reviewed functions, then pass the hosted two-account tests. This must include direct signup rejection and private relation/helper-RPC denial after the migration chain is deployed.
4. Only the adult project owner can appoint the two distinct safety roles after independently verifying both adults' age, identity, account ownership, informed consent, duties and availability.
5. Finish the alert receiver/signature/idempotency/retry/on-call checks, legal and guardian review, SMTP recovery, backup/restore, mobile/accessibility and account-deletion acceptance.
6. Only after hosted staging and all independent safety/legal/operational gates pass may a separate release decision be considered.

## 6. Access and safety boundaries

The available connected Supabase actions support project/database inspection, SQL and function deployment, but do not expose a managed Auth configuration-write action. The GitHub connection does not expose repository Secrets/Variables management. No staging access token, database password or disposable user credentials were available to this run.

Do not simulate the managed Auth signup switch using SQL. Do not deploy the migration set to the connected shared project or Production. Do not merge PR #12, alter `main`, open public signup, enable public/offline event publishing, spend money or upgrade a plan without the required owner approval.

**Final status: code/local verification passes; hosted staging is not accepted; public release remains NO-GO.**
