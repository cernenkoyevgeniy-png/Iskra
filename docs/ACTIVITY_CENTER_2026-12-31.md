# ISKRA SPORT — единый центр активности

**Контур:** Engineering Preview / отдельный Supabase `Iskra-staging`  
**Дата:** 31 декабря 2026 года  
**Статус:** реализовано в ветке PR #15; локальная миграционная цепочка и SQL regression suites прошли. Hosted staging deployment запускается отдельным commit-gated workflow.

## Что увидит пользователь

Единый раздел **«Активность»** доступен в desktop-навигации и в основной мобильной нижней панели. В нём есть фильтры:

- Все события
- Личные сообщения
- Сообщества
- Партнёры и матчи
- События
- Жалобы

Список обновляется при открытии/смене фильтра, вручную и автоматически раз в 30 секунд, пока вкладка видима. Запросы, сделанные для предыдущего фильтра, игнорируются при позднем завершении.

Пользователь может отметить одно событие прочитанным или нажать «Прочитать всё». Общий счётчик unread-событий находится в навигации. При прочтении уведомления о Match из старого экрана матчей общий счётчик также обновляется без ожидания следующего polling interval.

## Источники событий

| Источник | Получатель | Событие |
|---|---|---|
| Личный диалог | Получатель сообщения | Сводка непрочитанного по каждому собеседнику |
| `match_notifications` | Пользователь | Существующие уведомления об изменениях матчей |
| `group_invitations` | Приглашённый участник | Новое приглашение |
| `group_invitations` | Создатель приглашения | Принято / отклонено |
| `event_registrations` | Организатор | Новая запись / отмена записи участником |
| `events` | Автор заявки | Заявка одобрена / отклонена |
| `events` | Записанные участники | Публичная тренировка отменена |
| `matches` | Оба участника | Взаимный интерес к совместным тренировкам |
| `message_reports`, `match_reports`, `match_comment_reports` | Автор жалобы | Жалоба взята на проверку / рассмотрена / закрыта |

События с повторной доставкой защищены уникальным `(user_id, dedupe_key)`; триггеры не создают дубликаты при повторном выполнении той же операции.

### Текущие границы

- Личные сообщения представлены количеством непрочитанных сообщений по собеседнику. Тело личного сообщения не копируется и не отображается в ленте.
- Уведомления о жалобах содержат только общий статус. Текст жалобы, evidence и moderator notes в ленту не копируются.
- Непрочитанные сообщения групповых чатов пока не входят в единый счётчик: существующий групповой чат ещё не поддерживает общий per-user read-state для activity feed. Групповые чаты и их история продолжают работать в своём разделе.
- Почтовые и системные push-уведомления не включаются этой функцией. Центр — только in-app.
- На экране загружаются последние 60 записей; серверный RPC ограничивает запрос максимум 100. Старые события остаются в профильных разделах.

## Хранение и безопасность

- Постоянные уведомления хранятся в `private.user_activity_notifications`.
- Таблица имеет RLS и не выдаёт прямые SELECT/INSERT/UPDATE/DELETE grants ролям `anon`, `authenticated` или `service_role`.
- `private` остаётся исключённой из Supabase Data API Exposed Schemas.
- Клиент вызывает только authenticated public RPC wrappers с `SECURITY INVOKER`.
- Внутренние функции имеют `SECURITY DEFINER`, пустой `search_path`, проверяют `auth.uid()` и текущий active-account guard; выдача/изменения ограничены текущим пользователем.
- Триггеры для приглашений, записей на события, взаимных совпадений и статусов жалоб выполняются в той же транзакции, что и исходное изменение.
- Существующие `match_notifications` и direct messages не копируются в отдельную таблицу.

### RPC

| RPC | Назначение |
|---|---|
| `list_my_activity_notifications(limit, category)` | Лента текущего пользователя |
| `count_my_unread_activity_notifications()` | Точный общий счётчик |
| `mark_my_activity_notification_read(id, kind)` | Прочитать одну запись/диалог |
| `mark_all_my_activity_notifications_read()` | Прочитать все записи, уведомления матчей и доступные непрочитанные личные сообщения |

Для каждого RPC есть внутренний закрытый helper в `private`; анонимная роль не получает EXECUTE.

## Регрессия

Добавлен `tests/sql/101-unified-activity-center.sql`, который проверяет:
- закрытость таблицы и отсутствие браузерных grants;
- RLS, SECURITY DEFINER + empty search_path у private helpers;
- SECURITY INVOKER public wrappers и authenticated-only grants;
- user scope и запрет копирования содержимого личных сообщений;
- blocked-conversation filter для выдачи и mark-all;
- наличие enabled activity triggers;
- индексы для выдачи ленты.

Добавлен `tests/unified-activity-center.test.mjs` для клиентских RPC, категорий, mark-all, навигации, polling, stale-response protection и отсутствия прямого доступа клиента к таблицам сообщений.

## Развёртывание и ограничения

Миграция `20261231180000_unified_activity_center.sql` предназначена для отдельного проекта `Iskra-staging` (ref `gukdrvrqjcffgtyzaqpn`). Локальный CI replay всей миграционной цепочки и SQL regression suites завершились успешно до staging deployment.

Публичная регистрация и публикация матчей/мероприятий остаются выключенными. Эта функция не отменяет необходимость hosted двухаккаунтной проверки, browser E2E, назначений двух отдельных совершеннолетних safeguarding-ответственных, юридического заключения, SMTP и проверенного backup/restore.

Production и подключённый общий Supabase-проект не должны получать эту миграцию через текущий PR без отдельного review и owner approval.


## Hosted staging deployment — independently verified 31 December 2026

The migration `20261231180000_unified_activity_center` was applied by the pinned staging migration job in push CI [#1333](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/53011814714). The PR run [#1334](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/53011822421) completed verify, full local migration replay, all SQL regressions, and the staging configuration audit successfully; staging deployment was correctly skipped in the PR event to avoid a duplicate apply.

Independent read-only verification against `Iskra-staging` confirmed:

- Project status `ACTIVE_HEALTHY`; migration history has **124** entries, latest `20261231180000_unified_activity_center`.
- `private.user_activity_notifications` exists, RLS is enabled, and row count is 0.
- Direct SELECT is false for `anon`, `authenticated`, and `service_role`.
- Internal RPC implementations are `SECURITY DEFINER` with `search_path=""`; public wrappers are `SECURITY INVOKER`; anon EXECUTE is false and authenticated EXECUTE is true for the four public RPCs.
- All nine activity triggers are enabled.
- Supabase warning-severity advisor checks returned **0 issues**.

The latest branch Preview [is READY](https://iskra-audit-preview-9u3cwdmkk-iskra15.vercel.app/); its HTML returns HTTP 200 and its client bundle targets the staging project, not the shared Supabase project.

The staging-only deployment is not a public release. The hosted two-account test and real authenticated UI flow remain untested because disposable test accounts have not yet been provisioned; full manual browser E2E is also still open. Keep signup and match/event publishing disabled.
