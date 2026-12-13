# Искра — статус оставшихся задач перед запуском
Дата: 14 декабря 2026  
Рабочая ветка: `iskra/audit-fixes`  
Тестовая Supabase: `exvtakhkwvfqhdsuajzk` (EU West / Ireland)

## Область и сохранность

Все изменения из этого документа относятся к изолированной тестовой ветке и тестовой Supabase. `main`, production-приложение и production Supabase не изменялись. Не сливать ветку и не применять миграции к production без отдельного согласования.

Последний кодовый commit, для которого Vercel Preview проверен как READY: `c657a72d44a72b5d050ea0c20069ae9dede33b4c`.  
Preview: https://iskra-audit-preview-git-iskra-audit-fixes-iskra15.vercel.app/  
GitHub Actions CI run 187 для commit c657a72 находится в очереди на момент этого документа. Более ранний CI run 173 на commit 956a225 завершился SUCCESS, но это не заменяет проверку последующих изменений. Отдельный integration job ранее был SKIPPED из-за отсутствия repository variable и тестовых Secrets.

## 1. Безопасное удаление аккаунта и файлов

**Реализовано в тестовой среде, но E2E-проверка ещё не пройдена.**

Добавлено:
- экран удаления аккаунта в Profile;
- повторный вход через текущие email/password;
- обязательное точное подтверждение DELETE;
- JWT-защищённая Edge Function `delete-account` (ACTIVE, version 2, verify_jwt=true);
- удаление объектов из текущего bucket `avatars`, очистка avatar_url и удаление Auth user;
- migration 041 — каскадная очистка `private.user_activity_rate_limits`;
- migration 042 — Storage write policies проверяют, что JWT subject ещё существует в `auth.users`; старый JWT не может создавать/изменять/удалять аватар после удаления пользователя;
- migration 043 — при удалении учётной записи модератора ссылка `report_logs.moderator_id` становится NULL, а не удаляет саму запись журнала.

Проверено в SQL/RLS тестовой БД:
- существующий JWT subject проходит helper `private.is_current_user_active()`;
- неизвестный/несуществующий UUID не проходит helper;
- попытка INSERT в `storage.objects` с неизвестным UUID отклоняется RLS;
- FK rate-limit таблицы с ON DELETE CASCADE установлен.

**Не выполнено:** реальное удаление disposable Auth user через интерфейс/HTTP ещё не запускалось. Нельзя считать flow полностью проверенным. До теста нужно определить, как должны обрабатываться сообщения и группы удалившегося пользователя. Текущие FK удаляют его DM и созданные группы, а также жалобы, где он reporter или reported; журналы этих жалоб могут удалиться по FK report_id. Удаление аккаунта не должно уничтожать сведения, которые оператор обязан законно хранить. Эта retention policy требует решения оператора и юриста.

Edge Function сейчас разрешает branch Preview и localhost. Для production домен нужно добавить в `APP_ALLOWED_ORIGINS`. Если в будущем появятся новые Storage buckets, функцию очистки нужно расширить.

## 2. SMTP и реальная доставка почты

**Не выполнено.**

- Подключённый Resend workspace вернул пустой список sender domains.
- SMTP-конфигурацию Supabase Auth через доступные инструменты подтвердить не удалось.
- Тестовые OTP/reset письма не отправлялись, delivery не подтверждён.

Нужно выбрать домен, которым владелец проекта вправе управлять, подтвердить DNS SPF/DKIM/DMARC, подключить Custom SMTP в Supabase Auth и проверить фактическую доставку на выделенные тестовые почтовые ящики. Не добавлять случайный домен и не публиковать SMTP/API credentials.

## 3. Защита от скомпрометированных паролей

**Не включена; текущий тариф не поддерживает эту функцию.**

- Supabase Advisor продолжает показывать leaked-password protection OFF.
- Подключённая Supabase organization имеет план Free.
- По документации Supabase leaked password protection доступна на Pro Plan и выше: https://supabase.com/docs/guides/auth/password-security.
- Тариф автоматически не повышался.
- В интерфейсе регистрации и сброса пароля минимальная длина увеличена до 8 символов. Это пока проверка на клиенте; server-side minimum length нужно отдельно выставить в Supabase Auth Dashboard.

Это не эквивалентно проверке HaveIBeenPwned и не закрывает пункт полностью.

## 4. Подтверждение, что private не опубликована через PostgREST

**Не подтверждено; требуется проверка в Dashboard.**

SQL-проверка прав схемы показала:
- роль `anon`: USAGE на `private` отсутствует;
- роль `authenticator`: USAGE на `private` отсутствует;
- роль `authenticated`: USAGE на `private` присутствует;
- роль `service_role`: USAGE на `private` отсутствует.

Настройки `pgrst.db_schemas` / `pgrst.db_extra_search_path` из SQL-сессии не прочитались (NULL). Поэтому утверждать, что схема точно не включена в exposed schemas, нельзя. Поскольку authenticated имеет USAGE и EXECUTE на некоторых helper-функциях private, если private окажется в API allowlist, эти функции могут быть доступны напрямую.

Нужно вручную открыть Supabase Dashboard → API → Exposed schemas и убедиться, что `private` там отсутствует. После проверки — повторно проверить direct RPC endpoints и сохранить скриншот/результат в журнале аудита.

## 5. Ручная проверка всего UI с двумя браузерными аккаунтами

**Не выполнено.**

Vercel Preview доступен и имеет статус READY, но полноценная приёмка с двумя отдельными браузерными сессиями не проводилась. Нужны две отдельные disposable учётные записи и проверка:
- signup, OTP, sign-in/sign-out, reset password, смена аккаунта;
- личные сообщения, прочтение, мягкое удаление;
- публичные и частные группы, приглашения, вступление, выход, роли;
- block/unblock в обе стороны;
- Match и скрытые профили;
- жалобы и доступ модератора;
- удаление аккаунта и Storage cleanup;
- desktop/mobile layout, клавиатура и ошибки сети.

Не использовать реальные персональные данные школьников или реальные переписки.

## 6. Более широкие автоматические интеграционные тесты

**Тестовый набор добавлен, но в CI пока не запускался.**

Файл: `tests/integration/supabase-two-account.test.mjs`.  
Документация: `docs/INTEGRATION_TESTS.md`.

Набор проверяет взаимодействие двух пользовательских сессий с изолированной Supabase: приватность Match, частные группы, приглашения, групповые сообщения, DM, soft-delete, block и conversation filtering.

Для включения в GitHub Actions нужно:
- repository variable `ISKRA_RUN_INTEGRATION_TESTS=true`;
- secrets `ISKRA_TEST_SUPABASE_URL`, `ISKRA_TEST_SUPABASE_ANON_KEY`, `ISKRA_TEST_USER_A_EMAIL`, `ISKRA_TEST_USER_A_PASSWORD`, `ISKRA_TEST_USER_B_EMAIL`, `ISKRA_TEST_USER_B_PASSWORD`.

Задать Secrets должен владелец репозитория в GitHub Settings → Secrets and variables → Actions. Пароли не отправлять в чат и не коммитить. Тест использует только отдельные disposable аккаунты. До настройки job корректно SKIPPED, а не PASS.

## 7. Модерация и правовая проверка

**Документы подготовлены как проекты; утверждение не выполнено.**

- Регламент: `docs/MODERATION_POLICY.md`.
- Юридический чек-лист: `docs/LEGAL_REVIEW_CHECKLIST.md`.

До пилота нужно назначить двух подготовленных модераторов и старшего ответственного за безопасность детей, утвердить P0/P1 escalation, смены, апелляции и сроки хранения жалоб/журналов. Документы должны быть проверены оператором, ответственным взрослым и профильным юристом.

Критический правовой вопрос: test Supabase сейчас размещена в Ireland. Для сбора персональных данных граждан РФ нужно оценить локализацию по ч. 5 ст. 18 152-ФЗ и применимость исключений; также проверить классификацию мессенджера/организатора распространения информации по ст. 10.1 149-ФЗ, согласия по ст. 9 152-ФЗ и детский контент по 436-ФЗ. Это не готовое юридическое заключение.

Справочные редакции:
- 152-ФЗ, ст. 18: https://www.consultant.ru/document/cons_doc_LAW_61801/cbf4e15b7c330f9372e876cdf2bc928bad7950ef/
- 152-ФЗ, ст. 9: https://www.consultant.ru/document/cons_doc_LAW_61801/6c94959bc017ac80140621762d2ac59f6006b08c/
- 149-ФЗ, ст. 10.1 (ред. 26.06.2026, действует с 01.09.2026): https://www.consultant.ru/document/cons_doc_LAW_61798/9ab7abe2b9fe407f507610f7e6e14a951d575585/
- 436-ФЗ, ст. 5: https://www.consultant.ru/document/cons_doc_LAW_108808/9083b03e61777d3fe172fb3ef707a10e10688262/

## Итог

Из семи пунктов:
- удаление аккаунта — реализация и тестовые SQL/RLS меры есть, E2E не проверено;
- SMTP — не настроен/не подтверждён;
- leaked-password protection — отключена и недоступна на текущем Free плане;
- PostgREST/private — требует ручной проверки allowlist в Dashboard;
- ручная приёмка UI — не выполнена;
- интеграционные тесты — написаны, но ожидают test secrets и не запускались;
- модерация/право — документы подготовлены, утверждение и юридическое заключение отсутствуют.

Публичный запуск пока не рекомендуется. Production и main остаются нетронутыми.
