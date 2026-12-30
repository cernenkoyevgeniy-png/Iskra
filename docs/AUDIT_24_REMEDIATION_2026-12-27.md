# Реестр исправления 24 замечаний аудита — 27 декабря 2026

Рабочая ветка: `iskra/audit-remediation-2026-12-27`  
Основа: `iskra/local-supabase-ci-2026-12-26` (голова PR #11).  
Production, `main` и production-БД не изменялись.

Этот реестр отделяет исправление в коде от внешнего операционного/юридического подтверждения. Статус «реализовано в ветке» не означает, что функция уже включена в production или прошла hosted acceptance.

| № | Замечание | Статус на текущей ветке | Что подтверждено / что остаётся |
|---:|---|---|---|
| 1 | Возрастная и guardian-модель | BLOCKER — внешний | Нет утверждённой возрастной политики, процедуры проверки представителя и юридического заключения. Публичная регистрация остаётся закрытой. Не придумывать возрастные пороги до решения оператора и юриста. |
| 2 | Подтверждённая взрослая команда безопасности | PARTIAL — МЕХАНИЗМ РАЗДЕЛЕНИЯ ДОБАВЛЕН, РЕАЛЬНОЕ НАЗНАЧЕНИЕ ОЖИДАЕТ ПРОВЕРКИ | По сообщению владельца проекта, два взрослых согласны: взрослый №1 — Safety Operator, взрослый №2 — независимый Appeal Reviewer. Добавлены owner-only SQL-функции назначения/отзыва, закрытый журнал, раздельные backend/UI-права и проверка живой Auth-сессии. Новая миграция также закрывает старые RLS-политики общей очереди жалоб и report_logs для reviewer и просроченных JWT. SQL-проверка прямого доступа включена в тест 089. Фактическое назначение пока НЕ выполнено: нужны независимая проверка личности/совершеннолетия/согласия обоих взрослых, их реальные Auth UUID и вызов функции database owner. Затем нужны свежие JWT после повторного входа, полные SQL/CI проверки и подтверждение дежурного графика. Публичная регистрация и публикация матчей остаются закрытыми. |
| 3 | Блокировка/бан аккаунтов из приложения | IMPLEMENTED IN BRANCH — E2E REQUIRED | Добавлены временное ограничение/постоянная блокировка, общий серверный active-account guard, закрытый журнал и экран ограниченного аккаунта. Каждый запрос дополнительно проверяет подписанный `session_id` по `auth.sessions`; отсутствующий или отозванный session ID отклоняется. Inactivity timeout нужно отдельно сверить с настройками Supabase Auth. Нужны hosted two-account E2E и отдельная проверка нештатных Auth-сценариев. |
| 4 | Жалоба на конкретное DM/group-сообщение | IMPLEMENTED IN BRANCH — VERIFY | Есть UI диалога жалобы, RPC `create_message_report`, защищённая таблица снимков сообщений и очередь модерации для direct/group. Текущая очередь обычных жалоб, изменение статуса и badge count также закрыты проверкой назначенного взрослого оператора. Локальные SQL-регрессии пройдены; hosted two-account acceptance остаётся открытым. |
| 5 | Юридические документы не утверждены | BLOCKER — внешний | Политика, согласие и правила остаются проектами с незаполненными реквизитами. Нужны оператор, сроки хранения, правовые основания и письменное утверждение юриста. |
| 6 | Production-инфраструктура | BLOCKER — внешний | Текущая ветка/Preview не равны production. Нужны отдельная production-конфигурация, секреты, резервное копирование, мониторинг, восстановление и go-live approval. |
| 7 | Регион хранения данных | BLOCKER — внешний | Тестовая БД находится в Ирландии; пригодность региона для реальных пользователей не подтверждена. Нужна оценка локализации и потоков данных по всем поставщикам. |
| 8 | SMTP и восстановление пароля | BLOCKER — внешний | Отправитель и SMTP не подтверждены; OTP/reset delivery не прошли реальный end-to-end тест. Нужны домен оператора, DNS, SMTP и disposable-account тесты. |
| 9 | Реальный signup | BLOCKER — внешний | Публичная регистрация намеренно закрыта. Открывать её можно только после утверждения возрастной/guardian-модели, документов, SMTP и успешного теста регистрации. |
| 10 | Exposed Schemas | BLOCKER — конфигурация | SQL-проверки не доказывают allow-list Data API. В Dashboard нужно независимо подтвердить, что `private` исключена, и провести отрицательные REST-тесты для anon/authenticated. |
| 11 | Leaked Password Protection | BLOCKER — тариф/настройка | Advisor сообщает, что защита выключена; по текущей документации функция требует Pro+. Тариф не повышать без явного согласия владельца. |
| 12 | CORS удаления аккаунта | IMPLEMENTED IN BRANCH — TESTED | Удалены жёстко заданные краткоживущие Preview origins; используется точный `APP_ALLOWED_ORIGINS`, пустая конфигурация закрывает browser-origin запросы. Есть регрессионные тесты allowlist. |
| 13 | Атомарность Storage/Auth удаления | PARTIAL / NEEDS E2E | Функция удаляет пользовательские файлы до удаления Auth и останавливается при ошибках Storage; сохраняет доказательства модерации. Это fail-closed последовательность, но не одна транзакция между Storage и Auth. Нужен disposable-account E2E и проверка восстановления после частичного сбоя. |
| 14 | Удалённые двухаккаунтные browser-тесты | PARTIAL | Локальный disposable two-account integration включён в CI и проходил ранее. Hosted Preview/staging browser acceptance двумя независимыми аккаунтами остаётся не выполнен. |
| 15 | Апелляции | IMPLEMENTED IN BRANCH — REVIEWER SETUP REQUIRED | Добавлены однократная подача апелляции, очередь и аудит. Решение принимает только отдельно назначенный взрослый reviewer из закрытого allow-list, который не принимал исходное решение. Allow-list по умолчанию пуст, поэтому апелляции нельзя завершать до назначения второго взрослого. |
| 16 | Внешние экстренные уведомления модерации | IMPLEMENTED IN BRANCH — NOT CONFIGURED | Добавлены metadata-only outbox и Edge Function с service-role guard, timestamp-bound HMAC, точным allow-list хостов, idempotency key и bounded retry. Webhook endpoint, secret, schedule, тестовый получатель и реальный on-call не настроены; фактическая доставка не подтверждена. |
| 17 | Частые polling-запросы | IMPROVED IN BRANCH — VERIFY | Realtime используется как основной путь; резервный polling чатов выполняется раз в 30 секунд только при проблемах канала и для видимой страницы. Глобальные счётчики также обновляются периодически; после нагрузки требуется проверить частоту и масштабирование. |
| 18 | Ошибки unread counter показываются как ноль | IMPLEMENTED IN BRANCH — TESTED | Ошибка счётчика пробрасывается, UI сохраняет последнее значение/неизвестное состояние вместо ложного нуля; есть тест на обработку ошибки. |
| 19 | Перегруженная мобильная навигация | IMPLEMENTED IN BRANCH — TESTED | Основная мобильная панель сокращена до пяти направлений; вторичные разделы перенесены в доступное меню «Ещё» с управлением фокусом и badge. |
| 20 | Централизованный мониторинг ошибок | PARTIAL — FIRST-PARTY SUMMARY IMPLEMENTED | Добавлена privacy-minimized first-party телеметрия имени класса ошибки/категории/компонента с лимитом 20 событий на пользователя в час и закрытой агрегированной сводкой. Нет внешнего APM, алертинга, distributed tracing и утверждённого retention. |
| 21 | Автоматическая проверка контента в чатах | PARTIAL — RULE-BASED TRIAGE IMPLEMENTED | Добавлены триггеры на DM/group и правила для ограниченного набора сигналов. Сигнал не копирует исходный текст в флаг, не удаляет сообщение и не блокирует аккаунт; каждое решение принимает человек. Классификатор не AI, имеет false positives/negatives и требует тестов на реальных безопасных сценариях. |
| 22 | Самостоятельный экспорт данных | IMPLEMENTED IN BRANCH — VERIFY | В профиле есть JSON-экспорт собственных данных через RLS-scoped запросы с пагинацией. Нужен тест полноты/границ экспорта на disposable-account и сверка категорий с утверждённой политикой. |
| 23 | Устаревшие документы/workflow | PARTIAL | Добавлены актуальные release-readiness и CI/SQL security проверки, но старые аудиты и workflow-файлы ещё требуют маркировки архивными/актуализации. |
| 24 | Google Fonts не отражены в политике | CODE FIX PRESENT / DOC UPDATED | В текущем `index.html` нет ссылок на `fonts.googleapis.com` и `fonts.gstatic.com`; используется системный CSS font stack. Черновик политики приведён в соответствие и требует повторной проверки production-сборки. |

## Следующие обязательные шаги

1. Закрыть реализуемые технические пункты: полноценный ban/suspension, appeals workflow, мониторинг ошибок и chat-content safety pipeline — с миграциями, RLS/RPC тестами и UI.
2. Выполнить локальную миграционную цепочку и все unit/SQL/two-account tests на текущей голове ветки.
3. Провести отдельную hosted browser acceptance на disposable-аккаунтах после настройки тестового SMTP и staging credentials.
4. Получить независимые решения оператора/юриста по возрасту, представителям, персональным данным, регионам, срокам хранения и правилам офлайн-встреч.
5. Не открывать регистрацию, публикацию матчей и не сливать PR в `main`, пока P0 и release gates не закрыты доказательствами.

## Ограничения

- Не применять миграции к production.
- Не включать публичную регистрацию и публикацию офлайн-матчей.
- Не повышать тарифы и не подключать платные сервисы без отдельного согласия.
- Не считать наличие UI/SQL миграции доказательством работы функции на hosted backend.


## Дополнение 27 декабря 2026 — новая safety-итерация

В текущую ветку добавлены отдельная миграция `20261227190000_account_enforcement_appeals_chat_safety_alerts.sql`, клиентские экраны и Edge Function.

- Account enforcement now blocks protected app access through the shared active-account guard; the restricted user can still view their own restriction and submit one appeal.
- Appeals require a separately appointed adult reviewer; the allow-list is intentionally empty until a database owner verifies and appoints an independent adult.
- New DM/group messages receive limited rules-based safety triage; flags are reviewed by an adult and never automatically create a sanction.
- High-priority flags create an internal outbox row. A signed metadata-only Edge Function is present, but webhook secrets, cron schedule and real delivery have not been configured.
- First-party client error summaries store only category, sanitized error class and fixed source. They do not store exception text, stack traces, URLs, request bodies, tokens or user-agent.

### Verification status

CI run #924 passed on commit `bd12755fefe19422e39abf7437c840e7b929bed6`:
- `verify`: SUCCESS — unit tests, TypeScript, lint, dependency advisory inventory, production dependency audit and production build.
- `local-database`: SUCCESS — fresh local Supabase stack, all migrations from an empty database, every SQL regression suite and local two-account client-session integration.
- `staging-integration`: SKIPPED — no separate staging project/secrets/disposable accounts configured.
- Vercel Preview was not created because the provider returned a build-rate-limit / plan-limit failure.
- No production database, `main` branch or production deployment was changed.

A subsequent retry-limit correction for crashed alert workers is being added after #924 and requires a fresh CI run before that correction is considered verified. Hosted browser acceptance, external webhook delivery, legal/safeguarding approval and production configuration remain unverified. Do not apply this migration to production.


## Latest verification — 27 December 2026 (CI #936)

This section supersedes the older "retry-limit correction pending verification" note above.

Current tested commit: `2ebc3b53d8c6c7ef45d884d6ba95bdefd39adf2f`.

- `verify`: **SUCCESS** — unit tests, TypeScript, lint, full dependency advisory inventory, production dependency audit and production build.
- `local-database`: **SUCCESS** — isolated Supabase stack, complete migration chain applied to an empty database, all SQL regression scripts (including 087 and the new behavioral flow test 088), and local two-account Auth/PostgREST integration.
- `staging-integration`: **SKIPPED** — a separate staging project and disposable-account secrets are not configured. This is not a staging pass.
- The previous SQL failures in test 088 were test-fixture defects (an owner insert bypassing the authenticated actor requirement, followed by an invalid PostgreSQL custom-setting namespace); the fixture now uses authenticated group RPCs and a valid `iskra.audit_088.*` namespace. The latest full SQL suite passed.
- Additional hardening in this iteration: account restriction UI binds displayed state to the currently verified access token; appeal component state resets per enforcement; retry errors are handled; the internal chat classifier is explicitly non-executable by client roles; moderation/privacy/runbook wording now accurately describes server-side chat analysis.
- PR #12 remains draft and unmerged. No `main` branch, production database or production deployment was changed.

The local CI result does not establish hosted staging or production acceptance. The outstanding legal, safeguarding, external alert delivery, configuration, SMTP, regional data-residency and hosted browser checks remain open. Do not apply these migrations to production.


## Последняя техническая проверка — 27 декабря 2026, CI #977

Этот блок supersedes предыдущие статусы CI #975 и #976.

- Проверенный commit: `d35d471c026c3935a21b8b50ce3e9f4cb4ed75ec`.
- `verify`: **SUCCESS** — unit tests, TypeScript, ESLint без предупреждений, dependency advisory inventory, production dependency audit и production build.
- `local-database`: **SUCCESS** — чистый локальный Supabase stack, вся цепочка миграций с пустой БД, все SQL regression suites и disposable two-account Auth/PostgREST integration.
- Исправление RLS InitPlan: миграция `20261227220000_cache_operator_policy_guards.sql` сохраняет проверку активной сессии и назначенного Safety Operator, но кеширует стабильные проверки на запрос. Тест 062 теперь проверяет актуальную модель авторизации.
- Исправление test fixture 089: синтетические аккаунты теперь включают те же версии Правил сообщества и согласий, которые требует signup trigger. Проверки согласий не отключались и не ослаблялись.
- `staging-integration`: **SKIPPED** — отдельный staging project и disposable credentials не настроены; это не hosted acceptance.
- Vercel Preview на том же commit: **READY**, [открыть Preview](https://iskra-audit-preview-9cc6b11em-iskra15.vercel.app/).
- PR #12 остаётся **DRAFT / UNMERGED**. Код `main`, production deployment artifact и подключённая тестовая Supabase-БД не изменялись; миграция не применялась к удалённой БД. Отдельно включена Vercel SSO-защита для всех deployment targets (`ssoProtection.deploymentType=all`), чтобы ограничить доступ к устаревшему production deployment и Preview участниками команды.

**Решение о запуске остаётся NO-GO.** CI подтверждает код и локальные тесты, но не закрывает возрастную/guardian-модель, офлайн-проверку и назначение взрослых, юридическое утверждение документов, регион Production, SMTP и реальную доставку писем, Exposed Schemas + negative REST tests, hosted browser acceptance, внешние alert webhook/on-call, backup/restore и Production rollout approval. Публичная регистрация и публикация матчей должны оставаться закрытыми.


## Временное ограничение доступа — 27 декабря 2026

- Vercel project `iskra-audit-preview` имел `ssoProtection.enabled=true`, но режим `all_except_custom_domains`; его домен `iskra-audit-preview.vercel.app` исключался из общей SSO-защиты.
- Режим изменён на `all`. Повторное чтение настроек подтвердило `ssoProtection.enabled=true` и `deploymentType=all`; проектный домен, deployment URLs, Production и Preview требуют входа Vercel и членства в команде.
- Старый production target остаётся на SHA `0b9ec7907cfe6b953e48156cff8c9a64e1223c93` (`main`, 13 декабря 2026); он не обновлялся и не удалялся. Доступ временно ограничен SSO до отдельного решения по запуску.
- Изменение доступа не открывает регистрацию, не меняет код, не меняет БД и не разрешает публикацию матчей.

## Supabase grant audit and RLS no-policy tables — 27 December 2026

A read-only catalog audit of the connected **test** Supabase project (exvtakhkwvfqhdsuajzk, not Production) confirmed 17 tables with RLS enabled and no policies: six in private and eleven in public.

- For all 17 tables, effective privileges for anon and authenticated are absent across SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER and PostgreSQL 17 MAINTAIN.
- The eleven public event/match tables retain server-side service_role privileges. Do not remove these grants without redesigning the server-side access path.
- Added tests/sql/090-no-policy-tables-have-no-browser-grants.sql. The CI workflow automatically includes it via tests/sql/*.sql. It asserts that any RLS-enabled table without a policy in public or private remains inaccessible to browser roles. The same assertion was run in a read-only transaction against the connected test project and completed without an exception.
- These advisor findings are therefore a **deny-by-default configuration**, not evidence that the tables are publicly readable. Do not add blanket policies merely to silence the informational advisor warning.

### Data API exposed-schema verification remains a release blocker

The SQL audit also confirmed that authenticated has USAGE on schema private and EXECUTE on a number of private helper/RPC functions. This is compatible with the current architecture only while private remains excluded from the PostgREST/Data API exposed-schema allowlist; public invoker wrappers call these helpers internally.

The database session did not expose a readable pgrst.db_schemas setting, so the SQL result cannot prove what the hosted Data API actually exposes. Before any hosted release:

1. Verify in Supabase Dashboard > Integrations > Data API that private is **not** in Exposed schemas.
2. Run negative REST/PostgREST tests confirming direct calls to private relations and RPC paths are rejected for both anonymous and authenticated test users.
3. Keep the exposed surface limited to the intended API schemas; do not revoke private-schema usage blindly, because current SECURITY INVOKER wrappers rely on private helper execution.

### Remaining Auth configuration warning

Supabase Security Advisor currently reports **Leaked Password Protection Disabled** on the connected test project. This is an Auth configuration/plan limitation, not an SQL migration issue. No plan upgrade or paid configuration change was made. Keep it on the release checklist and enable it only through a supported project setting/plan after explicit cost approval.

## Последняя техническая проверка — 27 декабря 2026 (CI #992)

Проверенный HEAD ветки `iskra/audit-remediation-2026-12-27`: `06e8c91a18bb93a8015113270a87688f4cbe6b33`.

- GitHub Actions [CI #992](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52109591755): **SUCCESS**.
- `verify`: **SUCCESS** — 128 unit tests total (127 pass, one opt-in remote integration test skipped under ordinary `npm test`), TypeScript, lint with zero warnings, dependency audit and production build. Added webhook URL validation coverage: exact host allow-list; HTTPS only; rejects IP/local hosts, embedded credentials, alternate ports, query and fragment.
- `local-database`: **SUCCESS** — clean local Supabase stack, complete migration chain from empty DB, every SQL regression suite including test 090, real PostgREST probes and local disposable two-account integration. The CI log confirms `private` relation and RPC negative tests for anon and both authenticated test accounts, with expected `PGRST106`; groups/DM/privacy/block integration passed and both disposable users were deleted.
- `staging-integration`: **SKIPPED** — no separate disposable hosted staging project and credentials. Do not describe this as hosted acceptance.
- Vercel Preview for this exact commit: **READY**, URL [iskra-audit-preview-hq0v94rwu-iskra15.vercel.app](https://iskra-audit-preview-hq0v94rwu-iskra15.vercel.app/). It is team-SSO protected; project read confirms `ssoProtection.enabled=true`, `deploymentType=all`. This is not Production.
- UI now distinguishes an actual lack of staff appointment from an unsuccessful server-side role verification. On verification failure, staff controls remain closed and the UI presents an explicit retry/status explanation.
- PR #12 remains **DRAFT / UNMERGED**. No `main`, Production deployment, or connected remote Supabase database was changed.

### Remaining blockers are not code fixes

1. Confirm in Supabase Dashboard that `private` is absent from Data API → Exposed schemas for the connected hosted test project. The CI PGRST106 assertions prove the local test configuration only; they do not prove the connected hosted Dashboard setting.
2. Independently verify the proposed adults' age 18+, identity, consent, account ownership, duties, availability and coverage before owner-only appointment. Neither role is assigned.
3. Obtain local legal/safeguarding/privacy review and approve age/guardian model, privacy/consent documents, retention, data-processing roles and region.
4. Configure an operator-owned sender domain/SMTP. Resend currently reports no configured domains; password recovery/OTP delivery is not verified.
5. Provision a separate disposable hosted staging project/accounts, then run hosted API/browser acceptance and account-deletion E2E.
6. Configure and test the external metadata-only alert receiver, secret, host allow-list, schedule, retry/deduplication and a staffed on-call rota.
7. Complete backup/restore, mobile/accessibility, rate-limit and incident-response acceptance. Supabase leaked-password protection remains unavailable on the connected Free plan; enabling it requires Pro+ and explicit cost approval.

Public signup, event/match publishing and registration remain closed. Public launch remains **NO-GO** until these independent gates have evidence and release approval.

## Дополнительное закрытие двух найденных edge cases — 27 декабря 2026

### Полный deny-by-default контроль для PostgreSQL 17

Тест `tests/sql/090-no-policy-tables-have-no-browser-grants.sql` расширен привилегией `MAINTAIN`, доступной в PostgreSQL 17. Повторный read-only запрос к 17 RLS-enabled таблицам без политик в подключённом тестовом проекте подтвердил `anon_maintain=false` и `authenticated_maintain=false` для всех строк. Новая версия теста теперь охватывает SELECT/INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER/MAINTAIN. Это каталожная проверка тестовой БД, не изменение grants.

### Устаревший moderator metadata claim не должен обходить санкции

В исходной реализации `apply_account_enforcement` исключала из санкций любую учётную запись с `raw_app_meta_data.role = moderator`, даже если старое назначение давно отозвано. Это создавало риск бессрочного исключения для устаревших moderator-аккаунтов. Окончательная версия после migration `20261227200000` использует `private.safety_staff_assignments` как источник истины: от санкций исключаются только пользователи с `is_active=true` в ledger назначений. Общая JWT/app_metadata-метка `moderator` не является назначением. Поведенческий SQL test 088 проверяет два противоположных сценария: реальный staff остаётся защищённым даже при временном рассинхроне вторичного reviewer allow-list; обычный пользователь со старой moderator-меткой, но без активного назначения, может быть ограничен. Оба сценария прошли CI #998.

## Последняя проверка — 27 декабря 2026 (CI #998)

Текущий проверенный кодовый HEAD: `cd1bf44ed463b8ebd43805535adb72413d164a07`.

- [CI #998](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52110418676): **SUCCESS** — verify and local-database passed; staging-integration skipped because a separate hosted staging project/credentials are unavailable.
- Test 090 теперь включает `MAINTAIN` для PostgreSQL 17. Повторный read-only запрос к всем 17 RLS-enabled таблицам без политик в подключённом тестовом проекте подтвердил отсутствие `MAINTAIN` у `anon` и `authenticated` для всех 17.
- Test 088 теперь подтверждает, что только active rows в `private.safety_staff_assignments` являются исключением из account enforcement. Назначенный staff защищён даже при отключённой вторичной reviewer allow-list; stale `raw_app_meta_data.role=moderator` без active appointment больше не даёт иммунитета. Полный SQL suite passed.

### Публичная регистрация: hosted Auth configuration ещё не подтверждена

Read-only проверка Auth DB triggers в подключённом test project обнаружила `private.enforce_community_rules_acceptance()` как `AFTER INSERT ON auth.users`. Он проверяет только версии Правил/согласий/политики и не является блокировкой публичного signup. Отдельная настройка Auth `disable_signup` — уровень GoTrue/Auth service, а не SQL-таблица. UI-кнопка и текст «регистрация закрыта» сами по себе не блокируют прямой вызов `/auth/v1/signup`.

До любого public release требуется проверить в Supabase Auth Settings или через `GET /auth/v1/settings`, что `disable_signup=true`, и выполнить отрицательный test signup API. Актуальная документация Supabase описывает параметр `disable_signup` в [Update Auth config](https://supabase.com/docs/reference/api/v1-update-auth-service-config) и публичный Auth settings endpoint. Подключённый hosted setting пока не считался проверенным; не открывать регистрацию, пока это не подтверждено.

## Hosted Auth signup setting — integration coverage

The hosted two-account integration now reads `GET /auth/v1/settings` and asserts `disable_signup=true` before running account tests. The assertion is conditional on the separate hosted staging path and is not run by the local CI path. It will catch a hosted staging project where the frontend signup button is hidden but GoTrue still permits direct signup. The connected hosted test project's `disable_signup` value has not yet been read; this remains a release blocker until verified in its Auth settings.

## Final verification — 27 December 2026 (CI #1002)

Latest PR head tested: `349d63578750c604e754fb3759680b26a0b5fed4`.

- GitHub Actions [CI #1002](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52111081568): **SUCCESS**. `verify` and `local-database` passed; `staging-integration` was **SKIPPED** because no separate hosted staging project/secrets exist.
- The fresh local Supabase stack applied the full migration chain from an empty database. All SQL regression tests passed, including 088 (active assignment vs stale moderator metadata), 090 (no-policy RLS tables with PostgreSQL 17 MAINTAIN), and the local two-account PostgREST probes. The private relation/RPC requests were rejected with PGRST106; the two disposable users were deleted.
- The hosted-staging two-account test now also requires Auth `GET /auth/v1/settings` to return `disable_signup=true`. This hosted-only check did not run because staging is not configured.
- Latest branch Preview deployment: [iskra-audit-preview-5qo0in2e7-iskra15.vercel.app](https://iskra-audit-preview-5qo0in2e7-iskra15.vercel.app/), **READY**, SSO protected. It is Preview, not Production.
- PR #12 remains Draft and unmerged; `main`, Production and the connected hosted Supabase test database were not changed.

**Important remaining cloud gate:** the connected test project's hosted Auth `disable_signup` value has not been read or changed. Its `auth.users` SQL trigger verifies consent metadata but is not a public-signup kill switch. Do not treat frontend signup closure as proof that the direct Auth API is closed. Verify Auth Settings / `/auth/v1/settings`, then run a negative direct signup API test before any launch.


## Авторизованный security review Preview и подключённой тестовой БД — 27 декабря 2026

**Область проверки:** только принадлежащий проекту Vercel Preview и подключённая тестовая Supabase-БД `exvtakhkwvfqhdsuajzk` (eu-west-1, PostgreSQL 17.11). Проверки БД были read-only. Не выполнялись brute force, массовые запросы, эксплуатация чужих систем, создание пользователей, изменение строк, загрузка файлов, DDL, миграции или действия в Production.

### Каталожная проверка тестовой БД

- В схемах `public`, `private`, `storage` не найдено таблиц без RLS.
- 17 таблиц с включённым RLS и без прямых политик остаются недоступны browser-ролям через прямые table grants; это 6 таблиц в `private` и 11 в `public`. Информационный advisor warning для них ожидаемый; добавлять blanket policies не следует.
- Все найденные SECURITY DEFINER в прикладных схемах имеют закреплённый безопасный `search_path`: пустой для функций приложения либо `pg_catalog` для трёх системных Storage lifecycle функций.
- 10 SECURITY DEFINER функций в `public` не имеют эффективного EXECUTE для `anon` и `authenticated`; доступ оставлен `service_role`.
- Для 63 функций в `private` роль `authenticated` имеет выбранные EXECUTE grants, а `anon` не имеет USAGE на схему и EXECUTE на эти private helpers. Поэтому критично отдельно подтвердить в hosted Data API, что `private` не добавлена в Exposed Schemas. Само SQL-каталожное состояние не заменяет проверку PostgREST allow-list.
- Не выявлены обычные public views без `security_invoker=true`, доступные browser-ролям.
- Оба Storage bucket — `avatars` и `match-media` — имеют `public=false`, лимит 2 MiB и разрешённый MIME только `image/jpeg`. RLS policies ограничивают avatar-доступ владельцем/видимостью профиля, учитывают блокировки и active-account check; match-media используют scoped helper checks и лимиты.
- Текущий hosted test project имеет 38 информационных `unused_index` замечаний. Индексы не удалялись: без query plans и workload статистики это не доказательство лишних индексов.
- Supabase Security Advisor продолжает отмечать Leaked Password Protection как disabled на Free plan. Платный апгрейд не выполнялся.

### Проверка Preview HTTP-артефактов

Текущий успешный Preview `https://iskra-audit-preview-5qo0in2e7-iskra15.vercel.app/` отдаёт приложение с HTTP 200 и заголовками:
- CSP с ограниченным `connect-src` только self и подключённый Supabase project;
- `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, строгий Referrer-Policy, Permissions-Policy без camera/microphone/geolocation;
- HSTS и `X-Robots-Tag: noindex`.

Прямой GET `/admin` возвращает SPA HTML shell, не встроенную очередь жалоб или данные модерации. Это не доказывает авторизацию после входа; её критические ограничения проверяются SQL/RPC и локальными двухаккаунтными интеграционными тестами.

В скачанном browser JS bundle (319,159 bytes) не найдено маркеров `SUPABASE_SERVICE_ROLE_KEY`, service-role token или PostgreSQL connection string. Source-map reference в bundle не обнаружен. Это статическая проверка конкретного артефакта, не доказательство отсутствия всех возможных секретов.

### Регрессионное закрепление

Добавлен `tests/sql/091-security-definer-and-rls-baselines.sql`: каталоговый тест проверяет RLS на прикладных таблицах, безопасный фиксированный `search_path` у SECURITY DEFINER, отсутствие browser EXECUTE на public SECURITY DEFINER и security-invoker semantics у browser-readable public views.

GitHub Actions [CI #1005](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52114072790) для HEAD `f92e05808171477f6adf94670ecd5d79b7a12ba9`: **SUCCESS**.
- `verify`: SUCCESS — unit tests, TypeScript, lint, dependency advisory checks, production dependency audit и build.
- `local-database`: SUCCESS — свежая локальная Supabase, вся цепочка миграций с пустой БД, все SQL regression suites (включая 091), local two-account Auth/PostgREST integration и cleanup.
- `staging-integration`: SKIPPED — отдельная disposable hosted staging project и credentials не настроены.
- Новый commit — только SQL regression test; текущий успешный Preview runtime deployment предшествует этому тестовому commit. Отдельная Vercel проверка для нового SHA получила provider build-rate-limit, поэтому новый Preview deployment для этого SHA не подтверждён.

### Что security review не подтверждает

Не выполнены hosted two-account API probes против connected cloud project, authenticated browser/device acceptance и direct signup negative test. Не прочитаны реальные cloud-настройки GoTrue `disable_signup` и PostgREST Exposed Schemas. Authenticated browser session для Supabase Dashboard в этом запуске недоступна, поэтому ни одна cloud setting не менялась.

В подключённом hosted test DB последняя применённая миграция — `20261226211929`; миграции из текущего follow-up PR в этот project не применялись. Единственная активная Edge Function по read-only inventory — `delete-account`; новый `dispatch-moderation-alerts` не развёрнут, внешний alert delivery отсутствует.

**Итог:** в проверенных областях не обнаружен подтверждённый эксплуатируемый дефект. Это ограниченный non-destructive review, не полноценный penetration test и не гарантия отсутствия уязвимостей. PR остаётся Draft/unmerged; `main`, Production и hosted test DB не менялись. Публичная регистрация и публикация офлайн-матчей остаются закрытыми; выпуск остаётся **NO-GO** до закрытия hosted Auth/Data API, safeguarding, legal, alerting, SMTP, backup/restore и acceptance gates.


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


## Confirmed hosted authorization finding — 27 December 2026 pentest

The authorized synthetic transaction probe found three legacy user-report RPCs in the connected hosted test project that trust stale moderator metadata instead of the active owner-controlled safety assignment: `list_reports`, `update_report_status`, and `count_new_reports`. The probe read no report rows and rolled back its synthetic account/session. Remediation is now added to the working branch in migration `20261227242000_harden_legacy_user_report_rpcs.sql`; test 094 covers both stale-role denial and active-operator positive controls. Hosted migration not applied. See [pentest report](PENTEST_2026-12-27.md).


## Additional authorization-surface coverage — 27 December 2026

A follow-up read-only catalog scan found remaining SECURITY DEFINER moderation functions in the connected hosted test project that also trusted the moderator JWT claim plus the legacy singleton `event_safety_config` pointer rather than the owner-controlled active assignment ledger. Affected paths include event-review queue and decisions, match-comment deletion, pending comment-image path visibility, and some media/moderation cleanup operations.

The current working branch already replaces the match-media Storage read/insert/delete helpers in migration `20261227230000_harden_match_media_storage_guards.sql`, the legacy match/comment/message moderation queues in `20261227240000_owner_ledger_guard_legacy_moderation.sql`, and rejected-image cleanup in `20261227241000_restore_rejected_photo_cleanup_with_operator_ledger.sql`. New migration `20261227243000_harden_remaining_event_comment_rpc_paths.sql` closes the four additional legacy paths:
- `delete_match_comment`: self-delete remains available to the author; deletion of another account's comment requires the active operator ledger.
- `list_match_comments`: non-public pending image paths are returned only to the author or currently appointed operator, never merely to a stale moderator claim.
- `list_pending_events` and `review_event`: both require the active operator ledger.

Regression test 095 creates synthetic accounts/events/comments in a transaction and checks stale-role denials plus active-operator positive controls. No hosted migrations are applied by the audit; the connected hosted database remains unchanged.
