# ISKRA — security review follow-up

**Review date:** 27 December 2026  
**Repository:** `cernenkoyevgeniy-png/Iskra`  
**Branch:** `iskra/audit-remediation-2026-12-27`  
**Baseline reviewed:** `b3c25197bfaed88bab592bb4daa368af90f4ca98`  
**Pull request:** [#12](https://github.com/cernenkoyevgeniy-png/Iskra/pull/12)  
**Decision:** Engineering QA only. Public launch remains **NO-GO**.

## Scope

Read-only review of the current branch's account-enforcement flow, active-session checks, safety-staff appointment/revocation model, public RPC wrappers and grants, chat triage/outbox, moderation UI access gates, integration tests, and operational documentation. No production or hosted-test writes, migrations, function deployments, Auth changes, or account actions were performed.

The review also checked the connected test project's current migration head and Security Advisor warning. Its hosted migration head remains `20261226211929`; the PR migration chain has not been applied to that project.

## Finding and correction

### F-01 — stale safety runbook incorrectly described moderator immunity

**Severity:** P1 documentation / operator-safety risk  
**File:** `docs/SAFETY_OPERATIONS_RUNBOOK.md`

The runbook stated that any other account with `app_metadata.role = moderator` could not be sanctioned. That no longer matched the current implementation. Migration `20261227200000_safety_staff_assignment_and_role_scoping.sql` makes the active `private.safety_staff_assignments` ledger the source of truth for sanction exemptions. A stale moderator JWT/app_metadata claim without an active appointment is not exempt.

**Correction:** the runbook now states the complete server-side operator checks and accurately describes sanction exemptions as applying only to currently appointed staff. The existing SQL regression `tests/sql/088-account-enforcement-appeal-flow.sql` tests both sides: appointed staff remain protected if the secondary reviewer allow-list drifts, while stale moderator metadata without an active appointment does not bypass enforcement.

**Change commit:** `24a98b4a877d1c3e6f01bbfff97571e7dc44ae59`.

## Technical review outcome

Within the inspected paths, no additional confirmed exploitable defect was established. Specifically:

- Normal account access fails closed until the current Auth session's restriction state is verified in the client; database RLS and protected RPCs independently enforce active-account checks.
- Staff UI visibility is not the security boundary. Server RPCs require a current session and the corresponding verified, active staff assignment.
- Owner-only staff appointment and revocation functions are not executable by `anon`, `authenticated`, or `service_role`; the private assignment ledger has no application-role table grants.
- Public RPC wrappers for alert dispatch and delivery state changes are granted to `service_role` only; their private implementations also check the caller's JWT role.
- Chat triage stores signal metadata rather than copying the message body; it does not automatically delete content or sanction an account.
- The alert worker uses a bounded claim batch, retry cap, HTTPS exact-host allow-list, rejects redirects, signs the metadata payload, and supplies a stable idempotency key. Delivery remains at-least-once and depends on a relay that verifies signatures and deduplicates events.

This is a scoped static review plus existing automated coverage, not a penetration test, hosted acceptance, legal assessment, or proof that no other defects exist.

## Remaining work — required before public launch

| Priority | Work item | Evidence required to close |
|---|---|---|
| P0 | Confirm public Auth signup is disabled in the connected project | Read Auth `disable_signup=true` in Dashboard or `/auth/v1/settings`, then prove direct Auth API signup is rejected |
| P0 | Confirm `private` is not in PostgREST/Data API Exposed Schemas | Dashboard configuration plus negative REST relation and RPC probes as both `anon` and `authenticated` |
| P0 | Independently verify the adult safeguarding team | Verify identity, age 18+, account ownership, informed role consent, responsibilities, availability, incident coverage and independent appeal review; only then use owner-only appointment |
| P0 | Approve age/guardian and privacy/legal model | Written local legal/safeguarding review, approved consent/policy texts, data-processing roles and jurisdiction |
| P1 | Establish data-retention periods and deletion workflow | Approve retention periods for enforcement history, appeals, chat flags/audit, alert outbox and error telemetry; implement and test owner-controlled retention jobs |
| P1 | Validate Auth session lifetime semantics | Confirm inactivity and maximum session settings; extend server validation if configured Auth rules require checks beyond `session_id` and `not_after` |
| P1 | Prove operational email and recovery | Operator-owned verified sender domain, SMTP setup, disposable-account OTP, recovery and resend tests |
| P1 | Activate external safety alerting only after controls are ready | Deploy function to separate staging, configure secrets and approved relay, verify HMAC/timestamp/idempotency, schedule, retries, failure alarm and staffed on-call response |
| P1 | Run hosted acceptance and restore tests | Separate hosted staging project, two disposable accounts, API/browser/device acceptance, delete-account partial-failure E2E, backup restore rehearsal |
| P1 | Resolve leaked-password protection warning | Decide on a supported plan/configuration and approve any cost; then enable and verify the Auth control |
| P1 | Obtain separate Vercel Preview build evidence | Rebuild current HEAD when provider build-rate limit permits; verify SSO remains enabled |

The connected test project is on the Free plan and still reports `auth_leaked_password_protection` disabled. No upgrade or payment was made. The current CI has no separate hosted staging credentials, so hosted integration remains skipped.

## Verification baseline

GitHub Actions [CI run #1006](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52114486310) on baseline `b3c25197bfaed88bab592bb4daa368af90f4ca98`:

- `verify`: **SUCCESS** — tests, type checking, lint, dependency audits and production build.
- `local-database`: **SUCCESS** — fresh local Supabase stack, full migration chain and all SQL regressions, including two-account local integration.
- `staging-integration`: **SKIPPED** — no separate hosted staging project and disposable credentials.
- The Vercel provider reported a build-rate-limit failure for the subsequent commit. It is not a failing application test and does not constitute a fresh Preview build.

PR #12 remains **DRAFT / UNMERGED**. No production database, `main`, hosted migrations, or production deployment were changed. Keep public signup, offline match publishing and public launch disabled until the P0/P1 gates above have independently documented evidence and explicit release approval.


## P0 remediation iteration — 27 December 2026

**Implementation branch:** `iskra/audit-remediation-2026-12-27`  
**Code head before this documentation update:** `1fc3abd54e1187330974031e420ab3a79abea576`

### Closed in local development / CI configuration

- Added a tracked `supabase/config.toml` with PostgREST schemas limited to `public` and `graphql_public`. The internal `private` schema is not included in the local Data API exposure list.
- Disabled general public signup in the local Supabase configuration while preserving email/password sign-in for existing users; anonymous sign-ins are also disabled.
- Extended the two-account integration preflight to require `GET /auth/v1/settings` to return `disable_signup=true` for both local CI and a separately declared hosted staging target.
- The same preflight makes a real unauthenticated `POST /auth/v1/signup` probe and requires a 4xx rejection with no access token. Existing relation and RPC probes require PostgREST `PGRST106` for `private` under anon and authenticated tokens.
- The local two-account runner creates disposable users through the Auth admin endpoint using the local service-role key; it does not depend on public signup being enabled. The script refuses non-loopback targets and cleans up created users.

These controls are **local/CI only**. A committed CLI config file does not change settings in the managed Supabase project. CI must pass before these new checks are considered verified.

### P0 items that remain external and open

- Managed Supabase Auth `disable_signup=true` plus a negative direct signup probe against the connected hosted project: **NOT VERIFIED; no hosted configuration was changed**.
- Managed Supabase Data API Exposed Schemas excluding `private`, plus negative REST relation/RPC requests as `anon` and `authenticated`: **NOT VERIFIED; no hosted configuration was changed**.
- Identity, age 18+, account ownership, informed consent, role readiness, availability and coverage of both proposed adult safety staff: **NOT INDEPENDENTLY VERIFIED; no appointments made**.
- Age/guardian policy, consent texts, privacy documents, legal bases, retention and jurisdiction: **NO WRITTEN LEGAL/SAFEGUARDING APPROVAL**.

The database remains fail-closed: safety publishing is initialized and reset to `false`; appointment alone does not enable public event or match publishing. Do not assign adults or enable publication based on this code change. Keep PR #12 Draft/unmerged and public launch **NO-GO** until external evidence and written approvals exist.

No connected hosted DB migrations, production DB, `main`, hosted Auth settings, managed Data API settings, or production deployments were changed.
