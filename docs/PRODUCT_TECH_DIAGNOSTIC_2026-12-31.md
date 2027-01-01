# ISKRA SPORT — продуктовая и техническая диагностика

**Сверено:** 31 декабря 2026 года  
**Контур:** ветка `iskra/ui-safety-role-gating-2026-12-31`, PR #15, Preview и изолированный Supabase `Iskra-staging`.  
**Решение:** технические улучшения допустимы в Preview; публичный запуск и Production — **NO-GO** до закрытия независимых юридических, safeguarding и эксплуатационных условий.

## 1. Резюме

ISKRA SPORT уже имеет рабочее продуктовое ядро. Сейчас не нужна бесцельная россыпь функций. Главная ценность следующего этапа — сделать существующие сценарии предсказуемыми, удобными на мобильных устройствах, приватными по умолчанию и сопровождаемыми.

### Что уже реализовано в коде

- Авторизация Supabase, собственный профиль, настройки видимости и допустимости личных сообщений.
- Поиск спортсменов с фильтрами по видам спорта и интересам, с ограничением выдачи городом.
- Подбор спортивного партнёра/Match с взаимным интересом и уведомлением о взаимном выборе.
- Личные диалоги, групповые сообщества, приглашения, участники и роли внутри групп.
- Отправка сообщений, история, read receipts, блокировки и idempotency для безопасного повтора отправки.
- Спортивные матчи, интерес участников, комментарии, изображения и жалобы.
- События/тренировки с предварительной проверкой организатора/площадки и отдельным gate публикации.
- Жалобы на профили, сообщения, матчи и комментарии; собственная история жалоб.
- Удаление аккаунта и экспорт доступных пользователю данных.
- Разделение полномочий Safety Operator и Independent Appeal Reviewer; отдельные очереди апелляций и сигналов безопасности.
- Административная сводка ошибок и очереди модерационных уведомлений.
- Unit, TypeScript, lint, dependency и SQL regression tests; CI поднимает изолированную локальную Supabase и проигрывает всю цепочку миграций.

Это вывод по структуре приложения, сервисным модулям, страницам и существующим SQL/тестам. Наличие компонента или RPC не доказывает, что пользовательский сценарий уже принят в реальном браузере или на hosted staging.

## 2. Улучшения, сделанные в рамках этой диагностики

### UX и доступность

- Добавлен общий `useDialogFocus`: начальный фокус, Tab/Shift+Tab trap, Escape, блокировка прокрутки фона и возврат фокуса после закрытия.
- Диалог жалобы на сообщение и профильный диалог используют общий механизм, `role=dialog`, `aria-modal` и явные accessible labels/descriptions.
- Исправлен мобильный backdrop дополнительного меню навигации: он больше не может оставаться поверх desktop-интерфейса после изменения размера окна.
- Главная страница различает пустой список сообществ и ошибку сети; при ошибке пользователь видит понятное сообщение и действие «Повторить».
- Для рекомендаций также добавлено явное повторное выполнение при ошибке.

### Приватность и производительность клиента

- В активной главной странице заменены внешние Unsplash-изображения спортивных карточек и hero на first-party SVG из `public/visuals/`.
- Устаревший компонент Hero также больше не использует стороннее изображение Pexels.
- Это убирает запросы к сторонним image-hosting доменам для этих иллюстраций. Профильные аватары продолжают загружаться из Supabase Storage через подписанные ссылки — это отдельный, ожидаемый поток данных.
- Добавлены regression tests для доступности диалогов, локальных изображений, запрета сторонних изображений в активных страницах и состояния retry.

## 3. Проверка Supabase staging

Read-only проверки проекта `Iskra-staging`:

- Проект доступен: `ACTIVE_HEALTHY`.
- Проверки Security/Performance/Health завершены.
- На порогах severity warning и critical issues не вернулись; health issues отсутствуют. Это результат конкретных advisor checks staging, а не сертификат безопасности или оценка Production.
- Informational database linter items:
  - **27 таблиц** с RLS, но без политик. Значительная часть — закрытые `private`-таблицы и неопубликованные структуры модерации/мероприятий. Это ожидаемый fail-closed дизайн, где browser grants отсутствуют. Не добавлять blanket policies и не открывать `private` в Data API ради удаления предупреждения. Regression test `090-no-policy-tables-have-no-browser-grants` проверяет запрет браузерных grants.
  - **15 внешних ключей** без покрывающих индексов. Это реальный кандидат на отдельную performance migration после проверки существующих индексов и query plans.
  - **64 неиспользуемых индекса** по статистике небольшого staging-набора. Не удалять автоматически: отсутствие использования на пустой/малой БД не отражает production-профиль нагрузки.

### Рекомендуемое исправление производительности

Перед созданием миграции:
1. Сверить все 15 FK с существующими составными/частичными индексами и запросами, которые фильтруют по FK.
2. Проверить реальные планы запросов и selectivity на репрезентативной тестовой нагрузке.
3. Добавить только недостающие индексы отдельной migration; проверить write overhead, размер и SQL tests.
4. Не удалять 64 индекса до достаточного окна наблюдения на репрезентативной нагрузке.

Индексы в эту итерацию не менялись. Следующий шаг должен использовать штатный workflow создания Supabase migration, затем локальный replay и staging-only deployment.

## 4. Приоритетный backlog

### P0 — обязательные условия безопасного пилота

| Направление | Что нужно | Критерий готовности |
|---|---|---|
| Юридическая модель | Определить оператора, правовые основания, возрастную/guardian-модель, retention, применимость 152-ФЗ и 149-ФЗ/ОРИ, локализацию | Письменное заключение профильного юриста и утверждённые документы без плейсхолдеров |
| Регион данных | Текущий staging Supabase — Ireland, `eu-west-1` | Подтверждённая архитектура размещения и обработки данных до реальных пользователей |
| Safeguarding | Два разных совершеннолетних сотрудника: Safety Operator и Independent Appeal Reviewer | Верифицированные аккаунты, явное согласие, проверка 18+, owner-only appointment, график покрытия |
| Hosted acceptance | Два отдельных disposable staging аккаунта | Пройден удалённый двухаккаунтный test suite; реальные пользователи не используются |
| Уведомления безопасности | Утверждённый endpoint и отдельные staging secrets | Проверена реальная доставка, повторные попытки, отказоустойчивость и отсутствие PII/текста сообщений в payload |
| Email Auth | Подтверждённый домен оператора и SMTP | End-to-end signup/OTP/recovery на контролируемых ящиках |
| Backup/restore | Резервная копия, отдельная restore target | Успешная проверка восстановления, документированный RPO/RTO |
| Браузерный QA | Интерактивная проверка desktop/mobile | Приняты login/profile/search/Match/DM/groups/reports/blocking/events/logout/recovery и role denial |

### P1 — продуктовые улучшения после стабильного пилота

1. **Единый центр активности.** Объединить уведомления о сообщениях, Match, групповых приглашениях, статусе мероприятий, ответах на жалобы и изменениях участия в одной ленте с фильтрами и «прочитать всё». Сейчас есть отдельные unread counters для чатов и Match, но нет единого потока событий.
2. **Поиск по перепискам.** Быстрый поиск по диалогам и сообщениям, фильтр непрочитанных/групповых чатов, безопасная пагинация и сохранение последней позиции. Не индексировать содержание сообщений внешними поисковыми сервисами.
3. **Онбординг с прогрессом.** Первый запуск должен объяснять видимость профиля, город, виды спорта, правила и безопасное общение; подсвечивать незаполненные необязательные поля и не принуждать раскрывать личные данные.
4. **Карточка спортивной активности.** Единый формат: спорт, уровень/формат, время, публичная площадка/район без точного домашнего адреса, лимит мест, статус, правила участия и подтверждение организатора/надзора там, где это требуется. Публикация остаётся за серверным gate.
5. **Надёжная эксплуатация.** Health checks для критических RPC/Realtime/Edge Functions, измерение latency/error rate, дедупликация alerts, понятный incident runbook и проверенный on-call.
6. **Доступность.** Продолжить аудит всех модальных окон, меню, focus states, screen-reader labels, reduced-motion и touch targets; добавить browser-based a11y smoke tests.
7. **Поиск и качество выдачи.** Пояснять причины рекомендаций, учитывать активность/совпадение спорта/города без чувствительных характеристик и сохранять простые фильтры пользователя.

### P2 — после подтверждения спроса

- PWA install и осторожная offline-поддержка только для статической оболочки; не кэшировать сообщения, сессии, приватные данные или модерационные материалы.
- Локализация интерфейса и timezone-aware расписания для расширения за пределы одного города.
- Инструменты организаторов и команды: расписание, список участников, изменение/отмена мероприятия с уведомлением, история согласованных изменений.
- Продуктовая аналитика с минимизацией данных, понятной целью и юридическим основанием; не добавлять рекламное/поведенческое профилирование школьников.
- Импорт/экспорт пользовательских спортивных данных и настройки уведомлений по каналам.

## 5. Чего не стоит добавлять

- Открытый глобальный поиск людей без city boundary.
- Публичные точные локации и домашние адреса пользователей.
- Автоматические баны по классификатору сообщений без человеческой проверки.
- Общие административные роли, где оператор может рассматривать собственную апелляцию.
- Публичную регистрацию, публикацию матчей/мероприятий или поиск реальных пользователей ради демонстрации до закрытия P0.
- Сторонние image/analytics/chat SDK без инвентаризации, правового основания и оценки передачи данных.
- Автоматическое удаление «неиспользуемых» индексов из staging.

## 6. Текущие ограничения релиза

- Iskra-staging находится в Ireland, `eu-west-1`; это не подтверждает пригодность для обработки данных российских пользователей.
- Публичная регистрация остаётся выключенной.
- Публикация матчей/мероприятий остаётся выключенной.
- Два взрослых пока не имеют отдельных Iskra-аккаунтов и не назначены на safeguarding-роли. Владелец должен создать им обычные Auth-аккаунты, проверить возраст/личность/согласие и только затем выполнить owner-only назначения.
- Уведомления dispatcher остаются fail-closed, SMTP не настроен, backup/restore не проверен.
- Hosted двухаккаунтный и полноценный браузерный E2E acceptance не выполнены.
- PR #15 остаётся Draft/Unmerged; Production и общий Supabase-проект не изменялись.

**Итог:** основной продуктовый каркас уже существует. В ближайшей технической итерации фокус — стабильность сценариев, UX, accessibility и точечная производительность; функциональная дорожная карта — единый центр активности, поиск в чатах и улучшенный onboarding. Публичный запуск остаётся NO-GO до закрытия P0.


## Follow-up — avatar editor accessibility, 1 January 2027

- The avatar crop editor now exposes a labelled modal dialog with `aria-modal`, a title and an instruction description.
- It uses the shared focus-management hook for initial focus, keyboard focus containment, Escape close, scroll lock and focus restoration.
- The crop zoom slider has an explicit accessible name; conversion/upload failures are exposed as an alert.
- The shared focus trap now filters out CSS-hidden controls (including the visually hidden file input), disabled controls, negative-tabindex elements, and descendants of inert or aria-hidden containers.
- Regression tests cover the editor's modal semantics and the focusable-element filtering. CI and Preview evidence is recorded in PR #15 after the run completes.


## Current audit update — 1 January 2027

This section supersedes earlier staging counts and the older feature backlog in this document. It reflects read-only checks against current Iskra-staging and repository HEAD `319935555fd8dfa0a3c84d83905317267efe3bf6`.

### Current database and access posture

- Iskra-staging is `ACTIVE_HEALTHY`; migration history contains **127** entries, latest `20270101010000_index_uncovered_foreign_keys`.
- Supabase Security, Performance and Health checks completed. No warning- or critical-severity findings were returned.
- Current informational linter findings: **28** tables with RLS enabled and no policies, and **85** unused-index notices. No public table has RLS disabled.
- A live PostgreSQL privilege inventory found **0** browser grants on private tables, **0** public tables without RLS and browser grants, and **0** no-policy public tables with browser grants.
- The hosted PostgREST probe rejected the `private` schema with `406 / PGRST106`; the schema is not in Data API Exposed Schemas.
- No `SECURITY DEFINER` function is executable by `anon`. The current inventory counted 88 such functions executable by `authenticated`; each must remain object/user/role scoped. The inventory found no callable definer without an explicit `search_path`.
- All previously uncovered foreign keys are now indexed: the latest independent catalog check returned **0 uncovered FK columns** after the partial-index migration. Do not remove the 85 informational unused-index candidates from this low-volume staging database.
- The private `avatars` and `match-media` buckets both remain non-public and have a 2 MiB file limit.

### Current implementation state

- Unified Activity Center and group-message unread activity are implemented.
- Private chat-history search is implemented with server-side, participant-scoped filtering, block checks and a dedicated rate limit.
- Environment-scoped CSP is active on Preview; `connect-src` is limited to the Iskra-staging project.
- A stack-aware modal focus manager has been added for nested dialogs. The new implementation gives keyboard handling to the top dialog only, restores focus to the parent trigger and keeps body scrolling locked until the last dialog closes. CI evidence for this remediation is pending.

### Remaining work

- Browser-driven desktop/mobile acceptance is still required; source-level and Node regression tests are not browser E2E.
- Hosted two-account acceptance has not run because no disposable staging Auth users are provisioned.
- SMTP/recovery, backup/restore, adult safeguarding appointments and independent legal/privacy sign-off remain open.
- The 1.35 MB minified HEIC converter is already loaded dynamically; defer worker extraction or replacement until real device profiling confirms it is a user-visible bottleneck.
- The npm audit at the current baseline reported zero known advisories. The CI image emitted an ESLint support deprecation warning; update the toolchain separately after compatibility testing rather than bundling an unverified major upgrade into this modal fix.

**Release decision remains NO-GO.** Hosted Auth signup is disabled, `operator_verified=false`, `publishing_enabled=false`, there are zero staging Auth users and zero active adult safety assignments. Production and the shared Supabase project were not modified.
