# ISKRA SPORT — release readiness snapshot

**Date:** 27 December 2026  
**Repository:** `cernenkoyevgeniy-png/Iskra`  
**Working branch:** `iskra/local-supabase-ci-2026-12-26`  
**Pull request:** [#11 — Iskra Sport release hardening](https://github.com/cernenkoyevgeniy-png/Iskra/pull/11)  
**Verified commit:** `f0bec02a2686962542470356610720f4e31749e5`  
**Release decision:** **NO-GO for public users. Preview / engineering QA only.**

This is an evidence-based technical snapshot, not legal advice, certification, or proof that all real-user journeys have passed.

## Verified technical work

- CI run [#858](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52010751554) passed on the current branch commit above.
- The `verify` job passed: unit tests, TypeScript, lint with zero warnings, dependency advisory inventory, production dependency audit, and production build.
- The `local-database` job passed: a free database port was selected on the runner; a fresh local Supabase stack started; all 104 repository migrations applied from an empty database; every SQL regression suite passed; the two-account client-session integration test passed; and cleanup completed.
- Earlier CI attempts exposed a runner port collision and then a newline-escaping issue in the DB port override. The current workflow allocates a free port and writes a real newline to `GITHUB_ENV`; run #858 confirms the end-to-end fix.
- The optional remote `staging-integration` job was **skipped** because a separate staging project and disposable two-account credentials are not configured. This CI run is not evidence of hosted two-account/browser acceptance.
- The repository contains **104 SQL migration files**. The connected Supabase project records **104 applied migrations**, with latest version `20261226211929`. The branch migration filename exactly matches the hosted version. This is a checked schema/migration alignment, not a reason to run unreviewed migrations against another project.
- The connected Supabase project is `ACTIVE_HEALTHY`, PostgreSQL 17.11, region `eu-west-1` (Ireland). Treat it as the connected test project, not as an approved Production database.
- The `delete-account` Edge Function is active at **version 8** with `verify_jwt=true`. It cleans user-owned `avatars` and `match-media` objects and preserves images retained for active reports or pending adult moderation cleanup. A disposable-account end-to-end deletion test is still required.
- Supabase Security Advisor reports the warning **Leaked Password Protection Disabled**. No plan upgrade or paid service was initiated.
- Vercel Preview for current branch commit `f0bec02a2686962542470356610720f4e31749e5` reached **READY**. Preview URL: [iskra-audit-preview-808qlgpab-iskra15.vercel.app](https://iskra-audit-preview-808qlgpab-iskra15.vercel.app/). It is a Preview deployment, not Production, and SSO protection is enabled.
- Branch-specific Preview values `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` are configured for both `iskra/local-supabase-ci-2026-12-26` and `iskra/audit-remediation-2026-12-27`. On the current branch they are encrypted and scoped only to `preview`; they point to the connected test project noted above and are not added to Production. This does not represent a separately provisioned staging database.
- The Preview HTML and the lazy-loaded match and moderation JavaScript bundles were fetched successfully. Static bundle checks confirmed the match-report form, organizer-cancellation control, match-notification UI, moderation report queue and unpublish control are present. This is deployment verification, not full interactive/browser acceptance.

## Iskra Sport functions added in this release

| Function | Current implementation | Important boundary |
|---|---|---|
| Report a match listing | Reason categories, optional details, duplicate protection, a 10-report rolling 24-hour limit, self-report/block checks | A user cannot report their own match; report records are not directly readable by browser roles. |
| Match-report review | Separate queue, status changes, moderator notes and audit log | Queue and decisions require the designated verified adult operator. |
| Remove a reported match | Operator can resolve a report and remove the listing from public results | Uses the same server-side cancellation/notification path; the publication safety gate remains closed for new listings. |
| Organizer cancellation | Owner can cancel their own upcoming approved match with a required reason | The server checks ownership, status and start time; one user cannot cancel someone else's match. |
| Participant notices | A cancellation writes private in-app notices and cancels all current registrations in the same transaction | Each user can list or mark read only their own notices. |
| Unread notice counter | Accessible badge on desktop and mobile Matches navigation | Counter refreshes for the signed-in user; it is not an external emergency alert. |
| Account deletion media cleanup | Deletes user-owned media while retaining moderation evidence and pending rejected-image cleanup | Storage cleanup errors fail closed and prevent premature Auth deletion. |

## Audit remediation applied on 27 December 2026

- Added the seven foreign-key indexes previously identified by Supabase Advisor. The connected test database now has all seven indexes; Advisor no longer reports `unindexed_foreign_keys`.
- Added a server-side exact unread-match-notification counter scoped to the current active user. The public RPC is `SECURITY INVOKER`, its private implementation is `SECURITY DEFINER` with an empty `search_path`, and `anon` cannot execute either function.
- Updated the desktop/mobile navigation counter to use the exact server count rather than deriving a count from only the latest 30 notification rows.
- Added unit and SQL regression coverage for function grants, active-user scoping, unread filtering, and index presence.
- Aligned the migration filename to the hosted applied version `20261226211929`.
- Fixed a CI runner collision at the default Postgres port by selecting an available local database port. The final CI run #858 passed `verify`, fresh database startup, the complete migration chain, all SQL regressions, and the disposable two-account integration scenario.
- Supabase Advisor still reports **Leaked Password Protection Disabled**, informational RLS-without-policies items on tables with direct browser grants revoked, and unused indexes on the small test dataset. Do not remove indexes solely due to low traffic.

## Hosted database and access checks

- The new `match_reports`, `match_report_logs` and `match_notifications` tables have RLS enabled, with direct browser-role table privileges revoked.
- The organizer cancellation and match-report submission RPCs are executable by `authenticated`, not `anon`.
- Users cannot directly select report, audit or notification tables. User notifications are returned through a scoped RPC filtered by `auth.uid()`.
- Match-report queue/review functions independently require the designated moderator, verified adult operator identity.
- The account-deletion evidence-path helper is a `SECURITY DEFINER` function with an empty `search_path`; execution is granted only to `service_role`.
- Event safety configuration remains closed: no operator assigned, `operator_verified=false`, `publishing_enabled=false`, and zero approved public matches/events.
- PostgREST's actual **Exposed Schemas** allow-list has not been independently confirmed in the Supabase Dashboard. Do not claim that `private` is absent from the exposed-schema list until that dashboard setting and negative REST tests are recorded.

## Functional release blockers

| Area | Evidence / current state | Required closure evidence |
|---|---|---|
| New user registration | The current Auth screen explicitly says registration is temporarily closed. | Approved operator/legal/age model, final consent texts, a controlled signup flow, and real disposable-account signup test. |
| Email delivery | Resend has no verified sender domain configured; password recovery and OTP delivery have not been proven. | An operator-owned sender domain, DNS verification, SMTP configuration, and successful signup/resend/password-recovery delivery tests. |
| Hosted account acceptance | CI's remote `staging-integration` job was skipped; no hosted two-account/browser acceptance has been run for this release. | A separate staging project, two disposable accounts, branch-scoped staging secrets, and recorded two-account API/browser results. Do not use personal accounts. |
| PostgREST schema exposure | The actual Exposed Schemas allow-list has not been verified through the Supabase Dashboard. | Confirm `private` is absent from Data API → Exposed Schemas, then run authenticated and anonymous REST negative-access tests. |
| Account deletion | Edge Function v8 is active with JWT verification and evidence-preserving media cleanup. | Disposable-account E2E covering re-authentication, exact confirmation, avatar/match-media cleanup, session invalidation, cascades, retries, and retained moderation evidence. |
| Moderator operations | An in-app moderator counter and queue are not a staffed duty rota. | Named and trained adult operators, at least two trained moderators plus a safeguarding lead, coverage hours, P0/P1 escalation, appeals, conflict-of-interest rules, and audit review. |
| In-person sports events | Server-side event publication safety gate is closed by default. | Verify an adult operator outside the app, formally assign the trusted role, verify venues/supervision, and only then have the database owner deliberately enable publication. Keep the gate closed meanwhile. |
| Privacy and retention | Privacy, personal-data consent, and retention documents remain drafts/placeholders. | Operator details, purposes/legal grounds, processors, regions, contacts, retention/deletion schedule, final approved documents, and a process for data-subject requests. |
| Data region / messaging obligations | The connected project is in Ireland, while the initial target market is Moscow. Data residency and messaging-service classification have not been legally resolved. | Written review by a qualified local privacy/technology lawyer before production processing or choosing the production data region. |
| Leaked-password checks | Supabase Security Advisor reports leaked-password protection disabled. | Decide on the appropriate Supabase plan/configuration and explicitly approve any cost before enabling; then test the Auth setting. |

## Safety and privacy release rules

1. Do not use the connected test project as Production or treat the Preview as a public service.
2. Do not enable public registration while age/guardian, privacy, moderation, and data-region requirements remain unresolved.
3. Keep public in-person event publishing and registrations disabled until a real adult operator is independently verified and formally assigned.
4. Do not publish private locations, school information, phone numbers, or participant rosters. Keep only the minimum venue information required by the approved safety model.
5. A green CI run does not certify the website, mobile behavior, accessibility, load handling, legal compliance, email delivery, or real-world safeguarding.
6. Do not merge this draft PR into `main` or switch Production until all applicable gates above have evidence and the operator explicitly approves the release.

## Recommended release sequence

- [ ] Appoint the responsible operator and safeguarding/moderation team.
- [ ] Obtain written legal review for data residency, personal-data processing, age/guardian requirements, and messaging obligations.
- [ ] Choose and configure the approved Production/staging data region; keep the connected test project separate from Production.
- [ ] Verify PostgREST Exposed Schemas and negative REST access tests.
- [ ] Configure and verify operator-owned SMTP; run disposable-account email flows.
- [ ] Provision a separate staging project and disposable two-account credentials; run remote integration tests.
- [ ] Complete two-account browser acceptance for signup, sign-in, matches, reports, cancellation notices, comments, images, blocks, groups, DMs, moderation and account deletion.
- [ ] Test responsive layouts at supported mobile and desktop viewports; separately run accessibility, performance, backup/restore and incident-response checks.
- [ ] Obtain documented release approval; then merge through the reviewed PR and deploy to Production in a controlled rollout.

## Current release-preparation decision

**Engineering Preview: ready for controlled QA. Public launch: NO-GO.** The current code and migration chain pass CI; the remaining gates are operational, hosted end-to-end, safeguarding, email, configuration and legal checks. Keep registration and public in-person match/event publishing closed until those gates are independently evidenced.


## Safety remediation engineering update — 27 December 2026

A follow-up implementation is in progress on branch `iskra/audit-remediation-2026-12-27`; it is not part of the current production release and is not yet locally CI-verified.

Added in source:
- Temporary suspension and permanent account ban enforced by the shared private active-account guard.
- Restricted-account status screen and a one-appeal submission path.
- Independent appeal-reviewer allow-list; empty by default and managed only by the database owner.
- Rules-based triage for new direct and group messages. Signals enter a restricted queue and are never auto-deleted or auto-banned.
- Metadata-only alert outbox and signed Edge Function dispatcher. External webhook, secrets, schedule and on-call recipients remain unconfigured.
- First-party privacy-minimized client error summary with no exception messages, stack traces, URLs, request bodies or tokens.

The new migration is `20261227190000_account_enforcement_appeals_chat_safety_alerts.sql`; the accompanying SQL regression is `tests/sql/087-account-safety-appeals-chat-triage.sql`.

**Release remains NO-GO.** Before even a controlled pilot, run full CI from an empty local database, configure independent adult operator/reviewer fixtures in staging, perform two-account tests for restriction and appeal, test chat triage and webhook retries with synthetic content, and obtain safeguarding/legal/privacy approval. Production has not been changed.


## Follow-up audit state — 27 December 2026

A separate draft PR carries the follow-up hardening: [PR #12](https://github.com/cernenkoyevgeniy-png/Iskra/pull/12), branch `iskra/audit-remediation-2026-12-27`. This is not the previously verified PR #11 / Preview deployment above.

The follow-up commit `bd12755fefe19422e39abf7437c840e7b929bed6` passed CI run #924: unit tests, TypeScript, lint, dependency audits, production build, fresh local Supabase migration reset, all SQL regression tests and local two-account session integration. Hosted staging integration was skipped because separate staging credentials/project are not configured. A Vercel Preview was not created because of the provider build-rate limit.

A small additional migration/test change now caps stale alert-worker retries after unexpected crashes; that later commit must pass its own CI before it is considered verified. The follow-up PR remains draft and unmerged; it has not been applied to Production.

**Public release remains NO-GO.** The age/guardian model, real adult safeguarding roster, legal approval, approved data region, SMTP/account lifecycle acceptance, Exposed Schemas verification, leaked-password protection, hosted two-account browser acceptance, backup/restore and real alert delivery remain open release gates.


## Latest engineering verification — 27 December 2026

This update supersedes the earlier note that the latest follow-up migration was awaiting CI.

PR #12 (`iskra/audit-remediation-2026-12-27`) currently has tested commit `2ebc3b53d8c6c7ef45d884d6ba95bdefd39adf2f`. GitHub Actions CI run #936 completed with:
- `verify`: SUCCESS — tests, types, lint, dependency audits and production build.
- `local-database`: SUCCESS — fresh local Supabase migration reset, all SQL regression tests including test 088, and local two-account Auth/PostgREST integration.
- `staging-integration`: SKIPPED — no separate staging project and disposable credentials configured.

The behavioral SQL test now covers applying a restriction, the restricted user's own status and single appeal, rejection of duplicate appeals, prevention of self-review, independent reviewer acceptance, restored access, and DM/group message triage without automatic deletion.

The PR remains **DRAFT / UNMERGED**. No production migration or deployment was performed. The successful local CI is not evidence of hosted staging, browser, production, webhook-delivery or safeguarding readiness.

**Public release remains NO-GO.** Registration and public in-person event publishing must remain closed until the age/guardian model, verified adult safeguarding team and independent reviewer, legal/privacy approvals, approved data region, SMTP/account lifecycle, Exposed Schemas configuration, leaked-password protection, hosted two-account/browser acceptance, backup/restore and real alert-delivery checks are independently completed.


## Последняя проверка рабочей ветки — 27 декабря 2026 (CI #977)

Этот блок supersedes более ранние статусы CI #975/#976 и CI #936 для текущего head PR #12.

- Проверенный commit: `d35d471c026c3935a21b8b50ce3e9f4cb4ed75ec`.
- CI `verify`: **SUCCESS** — тесты, TypeScript, lint, dependency audits и production build.
- CI `local-database`: **SUCCESS** — новая локальная Supabase-БД с нуля, полная цепочка миграций, все SQL-регрессии и локальный двухаккаунтный Auth/PostgREST integration test.
- RLS regression test 062 теперь соответствует назначенной роли Safety Operator; миграция `20261227220000_cache_operator_policy_guards.sql` сохраняет authorization guards и оптимизирует stable checks через InitPlan.
- Test 089 использует синтетические аккаунты с обязательными versioned consent/rules metadata; production signup guard не ослаблялся.
- Hosted `staging-integration`: **SKIPPED** — отдельная staging-БД и одноразовые тестовые credentials отсутствуют.
- Vercel Preview для commit `d35d471...`: **READY** — [iskra-audit-preview-9cc6b11em-iskra15.vercel.app](https://iskra-audit-preview-9cc6b11em-iskra15.vercel.app/). Это Preview, не Production.
- PR #12 остаётся Draft и не объединён. `main`, production deployment artifact и удалённая тестовая БД не изменялись. Vercel SSO-защита отдельно переведена на `deploymentType=all` для всех deployment targets; это ограничение доступа, не production release.

**Публичный запуск по-прежнему NO-GO.** Зелёный CI не заменяет hosted browser acceptance, юридическое и safeguarding approval, подтверждение взрослых, возрастную/guardian-модель, SMTP, PostgREST Exposed Schemas + negative tests, внешние alert delivery/on-call, backup/restore и Production approval. Публичную регистрацию и публикацию офлайн-матчей не открывать до независимого закрытия этих требований.


## Temporary deployment access containment — 27 December 2026

The Vercel project previously had SSO enabled for `all_except_custom_domains`, while its stable project alias `iskra-audit-preview.vercel.app` was the project domain. The protection mode has now been changed to `all`; a fresh project read confirms `ssoProtection.enabled=true` and `deploymentType=all`. This requires Vercel team access for both the stale Production target and Preview deployments. The existing Production deployment still points to old `main` SHA `0b9ec7907cfe6b953e48156cff8c9a64e1223c93` (13 December 2026) and was not redeployed. This is an access-control containment change only; it does not change application code, database state, registration settings, or match-publication gates.


## Preview environment verification — 27 December 2026

The current working branch `iskra/audit-remediation-2026-12-27` now has two encrypted Vercel environment variables scoped to `target=preview` and the exact Git branch: `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`. They reuse the existing connected test project's Supabase URL and browser publishable/anon key from the prior isolated Preview branch. No service-role key, Production environment variable, paid service or separate Production database was created. A fresh environment listing confirmed both variables are present with no reported security issues. A new Vercel Preview build is required to consume the new environment settings.

## Current follow-up verification — 27 December 2026 (CI #992)

This section supersedes earlier follow-up branch statuses above for current HEAD `06e8c91a18bb93a8015113270a87688f4cbe6b33` on `iskra/audit-remediation-2026-12-27`.

- CI [#992](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52109591755): **SUCCESS**. `verify` and `local-database` both passed.
- Fresh local Supabase stack and full migration chain from empty database passed. All SQL suites passed, including test 090 (deny-by-default grants for RLS tables with no policies). The local disposable two-account integration passed.
- The two-account integration now also probes the actual PostgREST schema boundary for `private`: anonymous plus each of two authenticated test sessions attempt a direct private table query and a private helper RPC. Each must return HTTP 406 / `PGRST106`; CI #992 passed these checks. This is local PostgREST evidence, not proof of the connected hosted project's Dashboard allow-list.
- `staging-integration`: **SKIPPED** — a separate disposable hosted staging project and secrets remain unconfigured.
- Strict moderation webhook URL allow-list has dedicated tests for exact DNS host, HTTPS, no IP/local destination, no credentials, no alternate port, no query/fragment; the dispatcher rejects redirects and remains inactive without external secrets.
- Safety-role UI now explicitly distinguishes failed role verification from no current appointment and remains fail-closed in both states.
- Vercel Preview for this exact commit: [iskra-audit-preview-hq0v94rwu-iskra15.vercel.app](https://iskra-audit-preview-hq0v94rwu-iskra15.vercel.app/) — **READY**, with team SSO protection. This is not Production.

PR #12 remains Draft and unmerged. The connected hosted test project's `private` Exposed Schemas setting, adult identity/role verification, legal/guardian/retention approval, approved data region, SMTP, separate hosted staging, external alert delivery/on-call, backup/restore and browser/accessibility acceptance remain open. No production migration/deployment was performed. Keep registration and public in-person event publishing disabled; release decision remains **NO-GO**.

## Дополнительная security-регрессия — 27 декабря 2026 (ожидает CI нового HEAD)

- Test 090 теперь проверяет также PostgreSQL 17 `MAINTAIN`; read-only каталоговый запрос к подключённому тестовому проекту показал отсутствие этой привилегии для anon/authenticated на всех 17 RLS-enabled таблицах без политик.
- Исправлено избыточное исключение из account enforcement: устаревший `app_metadata.role=moderator` без действующего назначения больше не должен обходить ограничения аккаунта. Добавлен поведенческий сценарий в test 088; назначенный оператор и independent reviewer остаются защищёнными.
- Эти изменения уже в рабочей ветке, но ждут полного CI на новом HEAD. Не ссылаться на CI #992 как на доказательство этих последних правок.

## Server-side signup gate and additional SQL regression — 27 December 2026

CI #998 on code HEAD `cd1bf44ed463b8ebd43805535adb72413d164a07`: **SUCCESS** (`verify` + `local-database`); hosted staging remains **SKIPPED**.

- Test 090 includes PostgreSQL 17 `MAINTAIN`; the read-only catalog check found no such privilege for anon/authenticated on all 17 no-policy RLS tables.
- Test 088 covers active staff assignment as the source of truth for sanction exemptions, including allow-list drift and stale moderator metadata; passed in the full SQL suite.
- **Signup is not yet proven closed at the Auth service.** The connected test database has an `AFTER INSERT auth.users` trigger that checks consent versions but not the Auth `disable_signup` setting. Before release, verify `disable_signup=true` via Supabase Auth Settings / `/auth/v1/settings` and run a negative direct API signup test. UI closure alone is insufficient evidence. Registration remains closed in client UI.

- Hosted staging integration now has a preflight that asserts Supabase Auth `/settings` reports `disable_signup=true`; this assertion runs only when a separate hosted staging target is enabled. The connected test project's hosted Auth setting still requires manual Dashboard/API verification.

## Final CI verification — 27 December 2026 (CI #1002)

Tested PR HEAD: `349d63578750c604e754fb3759680b26a0b5fed4`.

- [CI #1002: SUCCESS](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52111081568). `verify` and full `local-database` succeeded; `staging-integration` skipped because no separate hosted staging project and credentials are configured.
- Full migrations from an empty local DB, SQL suites 088/090, local PostgREST private-schema isolation probes and local two-account groups/DM/privacy/block integration passed; disposable accounts were deleted.
- Hosted staging test code now preflights Auth `/settings` and requires `disable_signup=true`, but it has not executed because hosted staging is absent.
- Preview branch deployment is READY and SSO protected; PR #12 remains Draft/unmerged. No Production migration or `main` branch modification.

Keep public registration and event/match publishing closed. The connected hosted Auth `disable_signup` setting, hosted Data API Exposed Schemas, adult verification/appointments, legal/guardian/privacy approvals, production region, SMTP, separate staging, external alert receiver/on-call and backup/restore remain release blockers. Local CI success is not hosted acceptance.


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


## P1 authorization finding from authorized pentest — 27 December 2026

A synthetic, transaction-rolled-back probe against the connected hosted **test** Supabase project confirmed stale moderator-metadata authorization on three legacy user-report RPC paths: `list_reports`, `update_report_status`, and `count_new_reports`. A synthetic account with an active session and `app_metadata.role=moderator`, but no active owner-controlled safety appointment, passed the old RPC authorization gate. The probe returned no report content and did not update any real report. All synthetic database state was rolled back.

The working branch now contains migration `20261227242000_harden_legacy_user_report_rpcs.sql`, which requires `private.is_verified_safety_operator()` for all three routes. SQL regression 094 includes stale-role denial tests plus an active appointed-operator positive control. See [authorized pentest report](PENTEST_2026-12-27.md).

**Important:** this migration is in PR #12 only; it has not been applied to the connected hosted project. The hosted DB migration head remains `20261226211929`. CI #1036 passed before this new fix; CI #1037 for the current fix is pending. Do not merge or launch until CI #1037 passes and the migration is verified in a separate disposable hosted staging project. Public signup and match/event publishing remain closed.
