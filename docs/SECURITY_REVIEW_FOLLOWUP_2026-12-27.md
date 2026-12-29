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
**Current verified branch head:** `2cbb61412157ccc41ee771257bf553b026217fa5`

### Closed in local development / CI configuration

- Added a tracked `supabase/config.toml` with PostgREST schemas limited to `public` and `graphql_public`. The internal `private` schema is not included in the local Data API exposure list.
- Disabled general public signup in the local Supabase configuration while preserving email/password sign-in for existing users; anonymous sign-ins are also disabled.
- Extended the two-account integration preflight to require `GET /auth/v1/settings` to return `disable_signup=true` for both local CI and a separately declared hosted staging target.
- The same preflight makes a real unauthenticated `POST /auth/v1/signup` probe and requires a 4xx rejection with no access token. Existing relation and RPC probes require PostgREST `PGRST106` for `private` under anon and authenticated tokens.
- The local two-account runner creates disposable users through the Auth admin endpoint using the local service-role key; it does not depend on public signup being enabled. The script refuses non-loopback targets and cleans up created users.

These controls are **local/CI only**. A committed CLI config file does not change settings in the managed Supabase project. They were verified on the current branch head by CI #1012: `verify` and `local-database` passed; the hosted `staging-integration` job was skipped because no separate staging project/secrets are configured. The local two-account integration confirmed that public signup is rejected, existing email/password users can still sign in, and private-schema relation/RPC requests are rejected for anon and both authenticated test accounts.

### P0 items that remain external and open

- Managed Supabase Auth `disable_signup=true` plus a negative direct signup probe against the connected hosted project: **NOT VERIFIED; no hosted configuration was changed**.
- Managed Supabase Data API Exposed Schemas excluding `private`, plus negative REST relation/RPC requests as `anon` and `authenticated`: **NOT VERIFIED; no hosted configuration was changed**.
- Identity, age 18+, account ownership, informed consent, role readiness, availability and coverage of both proposed adult safety staff: **NOT INDEPENDENTLY VERIFIED; no appointments made**.
- Age/guardian policy, consent texts, privacy documents, legal bases, retention and jurisdiction: **NO WRITTEN LEGAL/SAFEGUARDING APPROVAL**.

The database remains fail-closed: safety publishing is initialized and reset to `false`; appointment alone does not enable public event or match publishing. Do not assign adults or enable publication based on this code change. Keep PR #12 Draft/unmerged and public launch **NO-GO** until external evidence and written approvals exist.

No connected hosted DB migrations, production DB, `main`, hosted Auth settings, managed Data API settings, or production deployments were changed.


## Final local P0 validation — 27 December 2026

- Current PR head: `2cbb61412157ccc41ee771257bf553b026217fa5`.
- [GitHub Actions CI #1012](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52119624844): `verify` **SUCCESS**, `local-database` **SUCCESS**, `staging-integration` **SKIPPED**.
- The local Auth preflight read `GET /auth/v1/settings` and required `disable_signup=true`; a real unauthenticated `POST /auth/v1/signup` returned a client error and no access token.
- Existing email/password logins remained enabled. Two disposable Auth users were created only through the local Auth admin endpoint, signed in successfully, exercised the integration scenarios and were deleted in cleanup.
- Direct requests to the `private` relation and private helper RPC were rejected with `PGRST106` for `anon`, Account A and Account B.
- The initial CI #1011 exposed a configuration mistake: provider-level flags disabled email sign-in. Those provider-level flags were removed; only the global signup and anonymous-sign-in restrictions remain. The corrected configuration passed CI #1012.

### Still open — managed project and safeguarding approvals

The hosted Supabase project `exvtakhkwvfqhdsuajzk` has **not** been changed or accepted by these local tests. Its Auth `disable_signup` setting and Data API Exposed Schemas allow-list must still be checked in the hosted Dashboard and tested directly against that project. The two proposed adults' identity, age 18+, account ownership, informed consent, responsibilities and availability remain unverified; neither has been appointed. The age/guardian model, privacy/consent documents, legal bases, retention and jurisdiction still require written local legal/safeguarding approval.

No production DB, connected hosted DB, hosted Auth settings, managed Data API settings, `main`, production environment variables, or production deployment were changed. PR #12 remains **Draft / Unmerged**; public signup, offline-match/event publishing and public launch remain **NO-GO**.


## Publication-pause RPC regression — 27 December 2026

- Added `tests/sql/092-publication-pause-rpc-gates.sql` at commit `017a92827094f4d89b8fa82649c6f1778fa5fd95`.
- The catalog regression now guards the server-side event/match listing, event join/review, match listing/comments, vote read/write, and comment-report create/review implementations against removal of the owner-controlled `private.event_safety_config.publishing_enabled` check.
- It also protects the user-owned withdrawal path for pending match proposals while public publication is paused.
- This is a static catalog regression, not a hosted API acceptance test. CI for the new test is pending; no claim of pass until the run completes.
- No managed Supabase settings, hosted database, production infrastructure, or live user data were changed.


## Итоговая проверка актуальной головы — 27 декабря 2026 (CI #1019)

**Проверенная голова PR #12:** `d7bc659f6c81ca44786c4bd4bc67f1584c038231`.

- GitHub Actions [CI #1019](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52133750101): **SUCCESS** на точной текущей голове.
- `verify`: **SUCCESS** — unit tests, TypeScript, lint, полный inventory dependency advisories, production dependency audit и production build.
- `local-database`: **SUCCESS** — изолированный локальный Supabase stack, полная цепочка миграций с пустой БД, каждый `tests/sql/*.sql` regression suite (включая 091 и 092), затем локальный двухаккаунтный Auth/PostgREST runner из CI workflow; сценарий выполняется в том же bash step и при ошибке завершает job с ошибкой.
- `staging-integration`: **SKIPPED** — отдельный disposable hosted staging project и его secrets отсутствуют. Это не успешный hosted acceptance.
- PR #12 остаётся **OPEN / DRAFT / UNMERGED**. Production, `main` и подключённая облачная БД не изменялись. PR migrations в hosted project не применялись.

### Повторная read-only проверка подключённого Supabase

Проект `exvtakhkwvfqhdsuajzk` доступен (`ACTIVE_HEALTHY`), PostgreSQL 17.11, регион `eu-west-1`. Последняя миграция, видимая в подключённой облачной БД, — `20261226211929`; ветка PR в неё не развёрнута.

- Security Advisor продолжает показывать `auth_leaked_password_protection` как disabled. Проект на Free plan; тариф не менялся.
- 17 таблиц с RLS и без политик остаются deny-by-default: browser-role table grants отсутствуют. Не добавлять к ним blanket policies для удаления информационного предупреждения.
- 38 `unused_index` рекомендаций не являются доказательством ненужных индексов; удаление без query plans/workload не выполнялось.
- Read-only SQL попытка прочитать `pgrst.db_schemas` и Auth signup-параметры через PostgreSQL вернула `NULL` для этих session settings. Это ожидаемо не доказывает облачную конфигурацию: Dashboard allow-list и GoTrue Auth settings нельзя подтвердить SQL-каталогом.
- Внешняя доставка moderation alerts не настроена; в подключённом проекте из ранее проверенного inventory активна только `delete-account`. Новая `dispatch-moderation-alerts` не развёрнута.

### Что действительно закрыто в пределах репозитория

- CI подтверждает unit/type/lint/dependency/build.
- Полная локальная migration chain и SQL-регрессии 091/092 проходят.
- Локальная двухаккаунтная интеграция остаётся частью CI local-database step.
- Локальный Supabase config закрывает публичную регистрацию и исключает `private` из локальных exposed schemas; тест проверяет Auth `disable_signup=true`, отказ signup endpoint и PGRST106 для private relation/RPC.
- Документы безопасности исправлены, включая ошибочное описание moderator exemption; регрессия разделения safety roles и публикационного gate включена.

### Не закрыто — нужны внешние полномочия / решения / доказательства

1. Managed Supabase Auth: подтвердить `disable_signup=true` и отказ прямого signup на подключённом hosted project.
2. Managed Supabase Data API: подтвердить отсутствие `private` в Exposed Schemas и выполнить hosted negative REST/RPC probes для anon и authenticated.
3. Safeguarding: независимо проверить личности, возраст 18+, согласие, учётные записи, обязанности и покрытие двух взрослых; до этого никого не назначать.
4. Legal/privacy: утвердить возрастную/guardian-модель, правовые основания, согласия, privacy/community docs, регион и сроки хранения.
5. Email/recovery: домен владельца, DNS/SMTP, OTP и recovery E2E.
6. Alerting/operations: relay, secret, schedule, retry/deduplication, мониторинг и staffed on-call.
7. Operations: отдельный hosted staging, backup/restore rehearsal, browser/mobile/accessibility acceptance и account-deletion partial-failure E2E.
8. Leaked Password Protection требует решения о поддерживаемом тарифе/настройке; никаких платежей без явного согласия.
9. Текущий Preview deployment для точной головы `d7bc659f6c81ca44786c4bd4bc67f1584c038231` отдельно не подтверждён; имеющийся старый Preview не выдаётся за свежую проверку этой головы.

**Решение:** внутренние кодовые и локальные CI-задачи, которые можно подтвердить без облачных/правовых полномочий, закрыты. Все остальные остаются release gates. Не открывать регистрацию, публикацию матчей/мероприятий и не переводить PR в Ready/Merge до независимого закрытия P0 и соответствующих P1 доказательствами.


## Confirmed hosted test-project finding — authorized pentest, 27 December 2026

A synthetic account/transaction probe confirmed that the connected hosted test project's legacy `public.list_reports` and `public.update_report_status` RPCs still trust an active session plus `app_metadata.role = moderator`, without requiring the current owner-controlled safety-staff appointment. The probe used an impossible report filter and a random nonexistent report UUID, returned no report content, made no persistent changes, and rolled back the synthetic Auth user/session. `public.count_new_reports` had the same stale-role authorization condition in its catalog definition.

The exact finding, scope, evidence and remediation are documented in [`docs/PENTEST_2026-12-27.md`](PENTEST_2026-12-27.md). The earlier owner-ledger migration set did not yet replace these three legacy user-report RPC implementations; this is corrected by migration `20261227242000_harden_legacy_user_report_rpcs.sql` plus expanded test 094 in the working branch. Do not treat the hosted project as fixed: its migration head is still `20261226211929`, and the remediation has not been applied there. Public release remains **NO-GO**.


## Additional authorization-surface coverage — 27 December 2026

A follow-up read-only catalog scan found remaining SECURITY DEFINER moderation functions in the connected hosted test project that also trusted the moderator JWT claim plus the legacy singleton `event_safety_config` pointer rather than the owner-controlled active assignment ledger. Affected paths include event-review queue and decisions, match-comment deletion, pending comment-image path visibility, and some media/moderation cleanup operations.

The current working branch already replaces the match-media Storage read/insert/delete helpers in migration `20261227230000_harden_match_media_storage_guards.sql`, the legacy match/comment/message moderation queues in `20261227240000_owner_ledger_guard_legacy_moderation.sql`, and rejected-image cleanup in `20261227241000_restore_rejected_photo_cleanup_with_operator_ledger.sql`. New migration `20261227243000_harden_remaining_event_comment_rpc_paths.sql` closes the four additional legacy paths:
- `delete_match_comment`: self-delete remains available to the author; deletion of another account's comment requires the active operator ledger.
- `list_match_comments`: non-public pending image paths are returned only to the author or currently appointed operator, never merely to a stale moderator claim.
- `list_pending_events` and `review_event`: both require the active operator ledger.

Regression test 095 creates synthetic accounts/events/comments in a transaction and checks stale-role denials plus active-operator positive controls. No hosted migrations are applied by the audit; the connected hosted database remains unchanged.
