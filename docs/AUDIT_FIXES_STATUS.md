# Iskra — статус полного аудита

Основной подробный отчёт: [FULL_AUDIT_2026-12-14.md](./FULL_AUDIT_2026-12-14.md).

## Область и сохранность

- Рабочая ветка: `iskra/audit-fixes`.
- Проверялась подключённая тестовая Supabase `exvtakhkwvfqhdsuajzk` (EU West / Ireland).
- `main`, production-приложение и production Supabase не изменялись.
- Миграции 037–042 применены только к тестовой базе.
- Edge Function `delete-account` развёрнута только в тестовом проекте (ACTIVE, version 2), JWT verification включена; CORS ограничен Preview/localhost и переменной APP_ALLOWED_ORIGINS.
- Публичный запуск всё ещё запрещён внутренним release-gate.

## Что добавлено в этом этапе

- Пользовательский экран удаления аккаунта с вводом пароля и явным подтверждением DELETE.
- Повторная авторизация через текущий email/password перед вызовом удаления.
- JWT-защищённая Edge Function удаляет объекты аватара из единственного существующего bucket `avatars`, очищает ссылку профиля, а затем удаляет Auth user.
- Добавлен FK `private.user_activity_rate_limits.user_id → auth.users.id ON DELETE CASCADE`.
- CORS Edge Function ограничен branch Preview и localhost; дополнительные допустимые origins задаются через секрет/переменную окружения `APP_ALLOWED_ORIGINS`.
- Добавлен opt-in интеграционный тест с двумя тестовыми аккаунтами: приватность Match, частная группа, приглашения, групповые сообщения, DM, soft-delete, блокировки.
- Migration 042 добавила private.is_current_user_active() в Storage write policies. Stale JWT не может вставить/изменить/удалить аватар после удаления Auth user; SQL RLS-тест с несуществующим ID отклонён.
- Signup и reset UI теперь требуют не менее 8 символов; это клиентская проверка, server-side minimum ещё нужно настроить в Supabase Auth.
- Добавлен отдельный опциональный GitHub Actions job для интеграционных тестов.
- Созданы документы: `docs/INTEGRATION_TESTS.md`, `docs/MODERATION_POLICY.md`, `docs/LEGAL_REVIEW_CHECKLIST.md`.

## Проверки, выполненные в тестовой Supabase

Транзакционные тесты с ROLLBACK ранее подтвердили:
- создание частной группы, приглашение, принятие вторым аккаунтом и отправку группового сообщения;
- видимость DM до блокировки и сокрытие после неё;
- двустороннее исключение заблокированного собеседника из `list_conversations()` и `list_my_matches()`;
- отказ Match RPC для профиля с `hidden_from_match=true`;
- создание жалобы и блокировки с правильными actor ID;
- запрет редактирования и восстановления удалённого DM, при разрешённом однократном soft-delete;
- отсутствие временных тестовых записей после отката.

Для удаления аккаунта отдельно проверено, что FK rate-limit таблицы с ON DELETE CASCADE установлен, а Edge Function имеет статус ACTIVE и verify_jwt=true. Само удаление выделенного test user через UI/HTTP ещё не выполнялось, поэтому полное end-to-end удаление пока не сертифицировано. При удалении каскадно удаляются связанные DM, группы, жалобы и пользовательские данные; перед production требуется утвердить политику хранения доказательств и журналов модерации.

## Интеграционные тесты

Новый opt-in набор находится в `tests/integration/supabase-two-account.test.mjs`.

Он не запускается против production и пропускается обычным CI, пока владелец репозитория не задаст:
- repository variable `ISKRA_RUN_INTEGRATION_TESTS=true`;
- отдельные GitHub Actions Secrets для URL/anon key и двух тестовых аккаунтов.

Секреты не нужно отправлять в чат или коммитить. Подробная инструкция: [INTEGRATION_TESTS.md](./INTEGRATION_TESTS.md).

## Текущие внешние блокеры

1. **Удаление аккаунта:** реализация добавлена и Edge Function развёрнута в тестовом проекте. Нужно провести безопасный E2E-тест на выделенном disposable аккаунте. Требуется также утвердить правила сохранения/удаления журналов жалоб, чтобы не потерять законно необходимые записи.
2. **SMTP:** подключённый Resend workspace не содержит sender domains. SMTP конфигурация Supabase и реальная доставка OTP/reset не подтверждены. Нужен домен, которым владелец проекта вправе управлять, verified DNS и настройка SMTP в Supabase Auth.
3. **Leaked Password Protection:** Supabase Advisor продолжает показывать, что защита от скомпрометированных паролей выключена. Организация тестового проекта сейчас на плане Free; Supabase документирует эту функцию как доступную на Pro Plan и выше. В текущем тарифе включить её нельзя. Не повышать тариф автоматически; владелец проекта должен решить вопрос тарифа, затем включить настройку в Auth settings и повторно проверить Advisor. UI-клиент теперь требует 8 символов, но это не заменяет server-side Auth policy и проверку по утёкшим паролям.
4. **PostgREST/private schema:** SQL показывает, что `anon` и `authenticator` не имеют USAGE на `private`, но `authenticated` имеет USAGE. Настройка exposed schemas PostgREST не читается через доступные SQL-метаданные (GUC вернул NULL). Поэтому нельзя утверждать, что схема точно не опубликована. Нужно проверить Dashboard → API → Exposed schemas: `private` там быть не должно. Если она включена, часть helper-функций private может стать доступна напрямую, поскольку у authenticated есть USAGE и EXECUTE на некоторых helper-функциях.
5. **Браузерная приёмка:** ещё нужна ручная проверка двумя отдельными браузерными сессиями. Она должна включать регистрацию/OTP, вход, смену аккаунта, DM/group, block/unblock, Match, жалобы, удаление аккаунта.
6. **SMTP/доставка:** Resend sender-domain list вернул пустой список; письмо не отправлялось, delivery не подтверждён.
7. **Модерация и право:** проект регламента и юридический чек-лист подготовлены, но не утверждены ответственным взрослым, оператором и юристом.

## Supabase Advisor

На последней проверке:
- 1 security warning — публичная SECURITY DEFINER функция `check_nickname_available(text)`, возвращающая только boolean; нужна защита от перебора ников.
- 1 security warning — leaked-password protection выключена.
- 19 RLS init-plan performance warnings.
- 2 multiple permissive policy warnings.
- 12 unused index INFO warnings; удалять индексы без анализа нагрузки нельзя.
- 21 предупреждение о SECURITY DEFINER RPC для authenticated — каждую функцию проверяют по её authorization logic, это не означает автоматически 21 уязвимость.

## CI / Preview

Последний code commit на момент проверки: `956a2251ce6872c0cf5e1f07b0b572400d7ef59b`.
- CI run 183 для commit `baa4d93` должен быть проверен после последней правки. Предыдущий CI run 173 на commit `956a225` завершился SUCCESS: unit tests, TypeScript, ESLint, production dependency audit и production build прошли. Staging-integration job был SKIPPED, так как repository variable и тестовые Secrets не настроены.
- Vercel Preview на commit `956a225` имел статус READY: https://iskra-audit-preview-git-iskra-audit-fixes-iskra15.vercel.app/. После последующих изменений требуется проверить Preview на актуальном commit.
- GitHub Pages — отдельная публикационная цель; предыдущие runs завершались ошибкой на deploy после успешной сборки. Активным Preview остаётся Vercel.

## Тариф Supabase

Connected test organization `doyxzesuigjksqlxnmol` имеет план `free`. Supabase docs указывают, что Leaked Password Protection доступна на Pro Plan и выше. См. https://supabase.com/docs/guides/auth/password-security. Это настройка проекта/тарифа, а не исправление кода.

## Документы

- [Полный технический отчёт](./FULL_AUDIT_2026-12-14.md)
- [Чек-лист ручного тестирования](./RELEASE_TEST_PLAN.md)
- [Инструкция по интеграционным тестам](./INTEGRATION_TESTS.md)
- [Регламент модерации](./MODERATION_POLICY.md)
- [Юридический чек-лист](./LEGAL_REVIEW_CHECKLIST.md)

## Правило сохранения

Не сливать ветку и не применять миграции к production без отдельного согласования и проверки фактической production-схемы. Не выполнять реальные удаления пользователей в production в рамках тестирования.
