# Iskra — интеграционные тесты двух аккаунтов

Интеграционный набор находится в `tests/integration/supabase-two-account.test.mjs`. Он проверяет реальные клиентские сессии либо на одноразовой локальной Supabase-БД в CI, либо на отдельном disposable staging-проекте Supabase. Удалённая интеграция никогда не использует подключённую БД приложения.

## Жёсткая изоляция от рабочей базы

Тесты намеренно запрещают проект, к которому сейчас подключено приложение Iskra (`exvtakhkwvfqhdsuajzk`). Для запуска нужны одновременно:

- точный project ref отдельной staging-базы в `ISKRA_STAGING_SUPABASE_PROJECT_REF`;
- URL вида `https://<тот-же-project-ref>.supabase.co`;
- отдельный publishable/anon key этой staging-базы;
- две отдельные disposable-учётные записи.

URL проверяется по точному hostname, HTTPS, отсутствию логина/пароля, порта, пути, query и fragment. Сходный домен, production ref или произвольный Supabase URL не допускаются. CI дополнительно завершает job ошибкой при пропущенных secrets или неправильном target — а не выдаёт пропущенный тест за успешный.

**Не указывай production URL, личные аккаунты или реальные данные пользователей.** Не вставляй ключи и пароли в коммиты, PR, логи или чат.

## Что покрывается

- два отдельных аккаунта и проверка разных user ID;
- приватность Match: скрытый профиль нельзя лайкнуть через RPC;
- закрытая группа: прямой join запрещён;
- приглашение, список приглашений, принятие и членство;
- отправка группового сообщения и повторное чтение истории;
- DM: отправка, запрет редактирования, однократное мягкое удаление, запрет восстановления и физического удаления;
- блокировка: исчезновение диалога из RPC у обеих сторон и отказ в новом DM в обоих направлениях;
- read receipt личного сообщения;
- внутренние helper RPC недоступны как public RPC;
- схема `private` не включена в PostgREST/Data API Exposed Schemas: прямой запрос к `private.account_enforcements` и вызов `private.is_current_user_active()` должны возвращать `406 PGRST106` для `anon` и обеих авторизованных тестовых сессий.

Проверка private-schema выполняется через реальный HTTP Data API с `Accept-Profile` / `Content-Profile`, поэтому она проверяет именно список exposed schemas, а не только SQL grants. В локальном Supabase CLI по умолчанию exposed только core schemas; для hosted staging этот тест дополнительно подтверждает Dashboard-конфигурацию через поведение API.

Набор opt-in: обычный `npm test` не обращается к удалённой базе и не использует тестовые учётные записи.

## Переменные окружения

Задай только для отдельного тестового проекта:

- `ISKRA_RUN_INTEGRATION_TESTS=true`
- `ISKRA_TEST_SUPABASE_URL=https://<staging-project-ref>.supabase.co`
- `ISKRA_STAGING_SUPABASE_PROJECT_REF=<staging-project-ref>`
- `ISKRA_TEST_SUPABASE_ANON_KEY=...`
- `ISKRA_TEST_USER_A_EMAIL=...`
- `ISKRA_TEST_USER_A_PASSWORD=...`
- `ISKRA_TEST_USER_B_EMAIL=...`
- `ISKRA_TEST_USER_B_PASSWORD=...`

Запуск:

    npm ci
    npm run test:integration

Если ref, URL или аккаунты не соответствуют требованиям, набор пропускается локально. В GitHub Actions при включённом opt-in флаге отдельный preflight step требует все secrets и останавливает job при любом несоответствии.

## GitHub Actions

Нужно включить repository variables `ISKRA_RUN_INTEGRATION_TESTS=true` и `ISKRA_STAGING_PUBLISHABLE_KEY=sb_publishable_...` (только от Iskra-staging), а также добавить secrets:

- `ISKRA_TEST_SUPABASE_URL`
- `ISKRA_STAGING_SUPABASE_PROJECT_REF`
- `ISKRA_TEST_USER_A_EMAIL`
- `ISKRA_TEST_USER_A_PASSWORD`
- `ISKRA_TEST_USER_B_EMAIL`
- `ISKRA_TEST_USER_B_PASSWORD`

Тесты запускаются только на выделенных тестовых аккаунтах и проекте. Не используйте для них подключённый проект Iskra или любые реальные пользовательские аккаунты.

Публичный ключ `ISKRA_STAGING_PUBLISHABLE_KEY` хранится как GitHub Actions repository variable, а не secret. Workflow передаёт его в runtime-переменную `ISKRA_TEST_SUPABASE_ANON_KEY`; service-role/secret key для клиентских интеграционных тестов не используется.

## Локальный двухаккаунтный smoke-test

Основной CI дополнительно проверяет реальные клиентские сессии на той же одноразовой локальной Supabase:

- создаёт два временных Auth-аккаунта через локальный Auth Admin API;
- запускает обычный клиентский тест групп, приглашений, DM, read receipts, Match-приватности и блокировки;
- удаляет оба временных аккаунта в `finally`, включая их профили и связанные записи;
- перед созданием аккаунтов проверяет, что `API_URL` — строго `http://127.0.0.1:54321` или `http://localhost:54321` без пути, query, credentials или иных компонентов;
- не использует облачный staging, production URL, реальные аккаунты или отдельные платные ресурсы.

Вручную запускать этот сценарий не нужно: job `local-database` запускает его после всех `tests/sql/*.sql`, пока одноразовый локальный стек ещё работает. `SERVICE_ROLE_KEY` используется только из локального вывода Supabase CLI и не печатается в логах.

## CORS для Edge Function удаления аккаунта

Текущая реализация не содержит встроенных production/Preview-доменов. Разрешённые браузерные origin поступают только из Edge Function secret `APP_ALLOWED_ORIGINS`; если переменная отсутствует или пуста, браузерный запрос с заголовком `Origin` не получает разрешающий CORS-заголовок и закрывается по умолчанию. Это намеренный fail-closed режим.

Перед браузерным QA или production настрой только точные canonical HTTPS origins, которые принадлежат и контролируются оператором. Значения разделяются запятыми; wildcard, произвольные Preview hostnames, path, query и fragment запрещены. Для локальной разработки `http://localhost:5173` допускается только при явном добавлении в эту переменную, и его нужно удалить после тестирования.

Не копируй старые Preview URL из прежних CI-документов. После смены deployment hostname отдельно проверь точный origin и настрой secret в соответствующей Supabase Edge Function environment. Запрос без заголовка `Origin` остаётся допустимым только для небраузерного клиента, но функция всё равно требует действительный Bearer-токен и подтверждает свежесть текущей Auth-сессии перед удалением.

Запросы без заголовка `Origin` остаются допустимыми для небраузерных клиентов, но функция всё равно требует действительный Bearer-токен и подтверждает свежесть именно текущей сессии перед удалением.

## Известные ограничения

- Автоматический тест не заменяет браузерную проверку адаптивности, фокуса, клавиатуры, OTP и восстановления пароля по email.
- Тест оставляет один мягко удалённый DM в базе, потому что физическое удаление DM для клиента специально запрещено.
- Тестирование реального удаления аккаунта требует отдельной disposable-учётной записи.
- Не запускай несколько экземпляров на одной и той же паре аккаунтов одновременно.
- Отчёт CI относится только к commit, на котором он выполнен.
- Этот набор пока не проверяет публикацию матчей/комментариев: для этого отдельно нужен DB-owned verified adult operator. Не включай публичную публикацию ради интеграционного теста.

## SQL preflight миграций

- `tests/sql/045-personal-data-consent.sql` — требования к версиям согласий.
- `tests/sql/048-group-rls-regression.sql` — сценарии групп, приглашений, сообщений, Match, блокировок и модерации.
- `tests/sql/049-default-privileges.sql` — default privileges.
- `tests/sql/054-conversation-preview-regression.sql` — превью входящих/удалённых DM и unread count.
- `tests/sql/061-private-definer-rpc-wrapper-regression.sql` — private SECURITY DEFINER implementations и public SECURITY INVOKER wrappers.
- `tests/sql/062-rls-policy-consolidation.sql` — объединённые RLS-политики и moderator JWT initplans.
- `tests/sql/068-events-privacy-moderation.sql` — базовая модель событий, таблицы и права.
- `tests/sql/069-match-media-and-comment-pagination.sql` — Storage access, изображения и cursor pagination.
- `tests/sql/070-match-comment-reports.sql` — жалобы на комментарии и модерация.
- `tests/sql/071-match-media-quotas-and-comment-cleanup.sql` — лимиты и очистка.
- `tests/sql/072-photo-moderation-during-publish-pause.sql` — модерация при остановленной публикации.
- `tests/sql/073-durable-match-media-upload-quotas.sql` — долговременный upload ledger.
- `tests/sql/074-rejected-comment-image-cleanup.sql` — долговременная очередь rejected-фото.
- `tests/sql/075-active-event-rpc-guards.sql` — активность аккаунта для всех event/match RPC.
- `tests/sql/076-media-upload-ledger-replay.sql` — реальное повторное использование пути через Storage trigger в транзакции с откатом.
- `tests/sql/077-reported-image-evidence-retention.sql` — сохранение снимков жалоб до решения взрослого оператора.
- `tests/sql/078-my-orphaned-match-media.sql` — собственная очередь восстановления незакреплённых загрузок.

Все SQL preflight-скрипты исполняются на чистой одноразовой локальной Supabase-БД в CI или на отдельно выделенной disposable staging-базе после применения миграций в установленном порядке. Не запускай их на подключённой рабочей БД или Production без отдельного согласованного плана. Скрипты используют транзакции с `ROLLBACK`, но сам запуск всё равно требует корректной тестовой базы.

## Прочие обязательные проверки до запуска

- Убедиться в Supabase Dashboard, что схема `private` не включена в exposed schemas.
- Проверить signup OTP, повторную отправку и reset-password email через настроенный SMTP.
- Выполнить двухаккаунтные тесты на staging и отдельный тест удаления аккаунта.
- Проверить Vercel Preview в браузере: регистрацию, вход, поиск, Match, DM, группы, блокировку, жалобу, аватар, logout и recovery.
- Утвердить политику конфиденциальности, правила, согласия, сроки хранения и процедуру отзыва с ответственным взрослым и профильным юристом.
- Назначить совершеннолетнего оператора и подготовить модерацию, эскалацию и процесс работы с жалобами.

**Не включай публичную регистрацию, публикацию матчей или комментарии до завершения внешней правовой и safeguarding-проверки.**

## Hosted Auth signup gate

The hosted two-account integration (`ISKRA_RUN_INTEGRATION_TESTS=true`) first reads `GET /auth/v1/settings` using the project's publishable/anon key and requires `disable_signup === true`. Local two-account CI deliberately skips this remote-only assertion because its disposable accounts are created through the local Auth Admin API. A hosted staging run therefore cannot pass while public signup is enabled. This check is evidence for the declared staging project only; verify the connected test project's Auth setting separately in its Dashboard / Auth settings endpoint.
