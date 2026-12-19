# Iskra — интеграционные тесты двух аккаунтов

Интеграционный набор находится в tests/integration/supabase-two-account.test.mjs. Он проверяет взаимодействие реальных клиентских сессий с изолированной тестовой Supabase.

## Что покрывается

- два отдельных аккаунта и проверка разных user ID;
- приватность Match: скрытый профиль нельзя лайкнуть через RPC;
- закрытая группа: прямой join запрещён;
- приглашение, список приглашений, принятие и членство;
- отправка группового сообщения;
- DM: отправка, запрет редактирования, однократное мягкое удаление, запрет восстановления и физического удаления;
- блокировка: исчезновение диалога из RPC у обеих сторон и отказ в новом DM в обоих направлениях;
- сохранение group message в истории при повторном запросе;
- read receipt личного сообщения: получатель устанавливает отметку, отправитель видит её;
- внутренние helper RPC `is_group_member/is_group_admin` недоступны как public RPC.

Набор opt-in: обычный npm test не обращается к удалённой базе и не использует тестовые учётные записи.

## Проверка отдельного согласия при регистрации

SQL preflight для миграции 045 находится в `tests/sql/045-personal-data-consent.sql`. Он должен выполняться только в изолированной тестовой базе после применения миграции 045. Скрипт проверяет, что Auth-пользователь без версии отдельного согласия отклоняется, а пользователь с версиями правил, политики и согласия получает записи в закрытых таблицах с серверным временем. В конце скрипт выполняет ROLLBACK, поэтому тестовые строки не остаются в БД.

Этот SQL preflight уже был выполнен на тестовом проекте `exvtakhkwvfqhdsuajzk` и завершился без ошибок. Он не заменяет тест реальной регистрации через браузер и не доказывает физический клик пользователя: версии согласий поступают в user metadata от клиента и могут быть подделаны прямым API-запросом.

## Требования

Использовать исключительно две отдельные, специально созданные тестовые учётные записи в изолированном тестовом проекте. Не используйте личные аккаунты или данные реальных школьников.

Локально задать переменные окружения (не добавлять их в репозиторий):

- ISKRA_RUN_INTEGRATION_TESTS=true
- ISKRA_TEST_SUPABASE_URL=https://exvtakhkwvfqhdsuajzk.supabase.co
- ISKRA_TEST_SUPABASE_ANON_KEY=...
- ISKRA_TEST_USER_A_EMAIL=...
- ISKRA_TEST_USER_A_PASSWORD=...
- ISKRA_TEST_USER_B_EMAIL=...
- ISKRA_TEST_USER_B_PASSWORD=...

Запустить:

    npm ci
    npm run test:integration

Тест намеренно пропускается, если:
- флаг opt-in не равен true;
- обязательные переменные отсутствуют;
- URL не указывает на изолированный проект exvtakhkwvfqhdsuajzk.supabase.co.

## GitHub Actions

Добавлен отдельный job staging-integration, который запускается только при repository variable:

ISKRA_RUN_INTEGRATION_TESTS=true

В GitHub Actions → Settings → Secrets and variables → Actions добавить secrets:

- ISKRA_TEST_SUPABASE_URL
- ISKRA_TEST_SUPABASE_ANON_KEY
- ISKRA_TEST_USER_A_EMAIL
- ISKRA_TEST_USER_A_PASSWORD
- ISKRA_TEST_USER_B_EMAIL
- ISKRA_TEST_USER_B_PASSWORD

Не вставлять пароли в pull request, логи, комментарии, исходники или чат. Использовать только тестовые учётные записи; после завершения тестирования удалить их через проверенный flow удаления аккаунта или Dashboard.

## Ограничения

- Автоматический тест не заменяет браузерную проверку адаптивности, фокуса, клавиатуры, экранных состояний и реального OTP.
- Тест оставляет один мягко удалённый DM в базе, потому что физическое удаление DM для клиента специально запрещено. Используйте выделенные тестовые аккаунты/тестовую базу и очищайте fixture контролируемо.
- Перед повторным запуском проверяйте состояние тестовых аккаунтов и лимиты. Не запускать одновременно несколько экземпляров на одной и той же паре аккаунтов.
- Отчёт CI считается доказательством только для того commit, на котором он выполнен.


## SQL preflight миграций 047–052

- `tests/sql/048-group-rls-regression.sql` проверяет ключевые RLS/RPC сценарии групп, приглашений, сообщений, Match, блокировок и модерации, а также передачу администраторской роли и удаление пустой группы.
- `tests/sql/049-default-privileges.sql` проверяет, что новые public table/function не получают доступ anon/authenticated автоматически, но service_role остаётся доступен.
- Оба сценария выполняются в одной транзакции с `ROLLBACK`; их запуск подтверждён на изолированном тестовом проекте после миграций 052 от 17 декабря 2026 года.
- Эти SQL tests проверяют поведение базы с синтетическими JWT claims. Они не заменяют логин реальных Auth test accounts, email OTP и UI/E2E в браузере.


## DM conversation regression after migrations 053–054

- `tests/sql/054-conversation-preview-regression.sql` exercises an incoming DM conversation using two existing isolated test profiles.
- It verifies that incoming messages appear in the recipient's conversation list, the latest soft-deleted message appears as `Сообщение удалено`, and deleted unread rows are excluded from the unread count.
- The script wraps its fixture rows in a transaction and rolls them back.
- Migration 053 also pins the 18 authenticated SECURITY DEFINER RPCs to an empty `search_path`; the Supabase Advisor still reports the generic authenticated-execution warning because app RPCs remain intentionally callable by signed-in users. The warning must be evaluated by function authorization and ACL, not suppressed by removing required app permissions.
