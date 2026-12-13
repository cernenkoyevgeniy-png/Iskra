# Iskra — manual acceptance plan

This checklist is for the isolated `iskra/audit-fixes` preview only. It is not evidence that a flow has passed. Mark a case PASS only after performing it against the preview with disposable test accounts.

## Rules for the test session

- Use only fictional profiles and test email accounts. Do not enter real students' personal data.
- Do not use the production app or production database.
- Use only the isolated Supabase test project; migrations through 041 are recorded there. Never apply them to production.
- Capture the exact screen, expected result, actual result, and timestamp for each failure. Never share passwords, OTP codes, access tokens, or service keys.

## P0 — account access and session safety

- [ ] Register a new test account. Expected: after registration the app opens the email-code screen directly.
- [ ] Enter a valid code for the same email. Expected: confirmation succeeds and the authenticated profile loads.
- [ ] Enter an invalid code. Expected: clear error; account is not treated as confirmed.
- [ ] Use an expired code, request a new one once, and use only the newest code. Expected: no false success; rate-limit errors are displayed clearly.
- [ ] Register with leading/trailing spaces in the email and nickname. Expected: email is trimmed; nickname is trimmed consistently.
- [ ] Try a duplicate email and duplicate nickname. Expected: no duplicate profile; no private account-existence details are revealed.
- [ ] Sign in with the confirmed account. Refresh the browser while signed in. Expected: session and own profile remain consistent.
- [ ] Sign out and sign in as a second test user. Expected: the first user's profile never flashes or remains visible.
- [ ] Request password reset and complete the flow. Expected: only the password changes; the user returns to a valid session.
- [ ] Simulate a profile-load failure. Expected: an explicit retry and sign-out action; no endless spinner.

## P0 — privacy and access control

- [ ] With two test users, enable “hide from search” for one. Expected: the other user cannot find or open that profile through search/recommendations.
- [ ] Enable “hide from Match”. Expected: the profile does not appear in Match results.
- [ ] Keep school/class hidden. Expected: another user never receives those fields from search, recommendations, or profile RPC.
- [ ] Change DM privacy to “matches” and “none”. Expected: the server rejects disallowed first messages even if the client is bypassed.
- [ ] Block user A from user B. Test both directions. Expected: neither side can DM, view the blocked profile, invite the other, or continue accessing the conversation.
- [ ] Unblock. Expected: access returns only where the relevant privacy settings allow it.
- [ ] Open the blocked-users section. Expected: the own block rows load without requiring direct `profiles` table SELECT; a query failure must show an error, not a false empty list. Current UI identifies entries by a shortened user ID until a dedicated privacy-safe server RPC can return display names.
- [ ] Inspect network responses for profile RPCs. Expected: another user's internal privacy flags are not disclosed.
- [ ] Inspect all public tables. Expected: RLS is enabled and no cross-user reads or writes are possible.

## P1 — direct messages

- [ ] Send, receive, and refresh a direct conversation.
- [ ] Mark incoming messages as read; confirm the read state is visible only to the appropriate participants.
- [ ] Load older messages repeatedly. Expected: no duplicates or gaps, including messages with identical timestamps.
- [ ] Delete a sent message. Expected: the other participant sees the deletion marker; they cannot edit or delete the sender's message.
- [ ] As the sender, attempt to change the body of an existing message and clear `deleted_at` through a direct API request. Expected: both operations are rejected. Migration 036 is applied to the isolated test DB; this behavioral test is still required.
- [ ] After blocking another user, inspect the conversation list response directly. Expected: no conversation preview or last-message body is returned for the blocked peer. Migration 036 adds symmetric block filtering; verify with two disposable accounts.
- [ ] After blocking a matched user, inspect `list_my_matches()` directly. Expected: blocked user's profile details are absent. Migration 036 adds symmetric block filtering; verify with two disposable accounts.
- [ ] Try to access a conversation by changing the other user's ID in the client request. Expected: server rejects access.
- [ ] Trigger the per-user server rate limit. Expected: excess sends are rejected by the database, not merely hidden by the UI.

## P1 — groups

- [ ] Create a public group and find it from a second account.
- [ ] Join a public group and send/receive messages.
- [ ] Create a private group. Expected: it is not discoverable and only invited users can join.
- [ ] Invite a user, accept the invitation, and verify membership.
- [ ] Decline an invitation. Expected: the user is not added.
- [ ] Test member/admin permissions: ordinary members cannot invite, remove members, or promote themselves.
- [ ] Test removing a member and leaving a group.
- [ ] Load older group messages and test the server-side group-message rate limit.
- [ ] Test invitation flows with a block in each direction.

## P1 — reports and moderation

- [ ] Submit a report from a regular account. Expected: bounded reason text and a success/error result.
- [ ] Call the moderation RPC as a regular account. Expected: access is denied by the database.
- [ ] Open the moderation tab as a trusted moderator. Expected: only allowed report fields are returned.
- [ ] Change report status, reopen it, and add a note. Expected: status, resolution timestamp, and audit log remain consistent.
- [ ] Try an overlong note and an invalid status. Expected: server rejects both.
- [ ] Verify moderator authority comes only from trusted `app_metadata`, never editable user metadata.

## P1 — client and responsive behavior

- [ ] Check the full sign-up/sign-in/reset/verify sequence on desktop and a narrow mobile viewport.
- [ ] Press Enter in the message composer. Expected: one message is sent; Shift+Enter inserts a newline.
- [ ] Test empty messages, whitespace-only input, a 4,000-character message, a 4,001-character message, and emoji at the boundary.
- [ ] Use slow network and refresh during loading. Expected: no stale account data or duplicate message creation.
- [ ] Verify every action has visible loading, success, and error states.


## Database behavior checks — 14 December 2026

The following checks passed in the isolated Supabase test project using disposable test identities. Each check ran inside a transaction that was rolled back:

- Private group creation, invitation, acceptance by the invited account, and group-message insertion.
- Direct message visibility before blocking and RLS hiding after blocking.
- Symmetric block filtering in `list_conversations()` and `list_my_matches()`.
- `record_swipe()` rejection for a profile with `hidden_from_match=true`.
- Report creation and user blocking with correct actor IDs.
- DM edit rejection, one-time soft-delete acceptance, and undelete rejection.
- No temporary test rows remained after rollback.

These are database-level checks. They do not replace manual browser testing of registration, navigation, responsive layout, and complete user flows.


## Дополнительные release-проверки — 14 декабря 2026

### Удаление аккаунта
- [ ] Открыть профиль под выделенным disposable аккаунтом.
- [ ] Ввести неправильный пароль: удаление не должно начаться.
- [ ] Ввести правильный пароль, не вводить подтверждение DELETE: удаление не должно начаться.
- [ ] Повторно войти, ввести правильный пароль и точное подтверждение DELETE.
- [ ] Убедиться, что объект(ы) в avatars Storage удалены, Auth user удалён, профиль и связанные данные обработаны согласно утверждённой retention policy, локальная сессия очищена.
- [ ] Проверить, что прежний JWT не позволяет читать или создавать записи после удаления; проверить Storage отдельно.
- [ ] Проверить ошибку Storage list/remove и убедиться, что Auth user не удаляется до подтверждённой очистки файлов.
- [ ] До теста зафиксировать, что удаление аккаунта по текущим FK удаляет связанные личные сообщения, созданные группы, жалобы и журналы; оператор должен утвердить это поведение.

### Email и настройки Auth
- [ ] Настроить sender domain, SPF/DKIM/DMARC и Supabase Custom SMTP.
- [ ] Отправить OTP и password reset на отдельные тестовые ящики.
- [ ] Проверить фактическое получение, spam folder, bounce/delivery status и повторную отправку.
- [ ] Решить вопрос Supabase Pro Plan: Leaked Password Protection доступна только на Pro и выше; на текущем Free плане она не включена.

### Private schema / PostgREST
- [ ] В Dashboard → API → Exposed schemas проверить, что private отсутствует.
- [ ] Если private опубликована, убрать её из allowlist; после этого перепроверить вызовы публичных RPC, которые используют private helpers в RLS.
- [ ] Проверить, что private helper-функции нельзя вызвать напрямую через /rest/v1/rpc от authenticated/anon.

### Интеграционные тесты
- [ ] Создать две отдельные disposable учётные записи в изолированной тестовой Supabase.
- [ ] Добавить secrets и repository variable согласно docs/INTEGRATION_TESTS.md.
- [ ] Запустить staging-integration job и получить PASS; сейчас этот job SKIPPED, потому что секреты/variable не настроены.
- [ ] После интеграционного теста удалить/сбросить тестовые аккаунты и проверить отсутствие посторонних данных.

### Модерация и правовая проверка
- [ ] Утвердить docs/MODERATION_POLICY.md, назначить двух модераторов и старшего ответственного за безопасность детей.
- [ ] Утвердить P0/P1 escalation, смены, апелляции и сроки хранения жалоб/журналов.
- [ ] Получить письменное юридическое заключение по 152-ФЗ, 149-ФЗ, 436-ФЗ, локализации, роли оператора и требованиям к сервису сообщений.


## Дополнительные проверки по удалению и Auth — 14 декабря 2026

- [ ] Использовать только отдельный disposable account для полного удаления; не использовать аккаунт владельца проекта.
- [ ] Проверить неправильный пароль и отсутствие точного подтверждения DELETE — запрос должен быть отклонён.
- [ ] Выполнить повторный вход и подтвердить удаление; убедиться, что объект аватара удалён из bucket avatars, Auth user и профиль исчезли, сессия очищена.
- [ ] До теста зафиксировать ожидаемое поведение по сообщениям, группам, жалобам и audit logs: текущие FK могут каскадно удалить связанные записи.
- [ ] С прежним JWT проверить, что Storage insert/update/delete для удалённого пользователя отклоняются. Migration 042 добавила private.is_current_user_active() в Storage write policies; SQL проверка случайного/несуществующего ID отклонена.
- [ ] При ошибке list/remove Storage убедиться, что Auth user не удаляется.
- [ ] Для нового пароля проверить минимальные 8 символов в UI; Supabase Auth server-side minimum length отдельно нужно настроить в Dashboard.
- [ ] Leaked Password Protection остаётся OFF: организация Supabase на Free, а функция по документации Supabase доступна на Pro Plan и выше. План не менялся.
- [ ] SMTP остаётся не настроен/не подтверждён: в подключённом Resend workspace sender domains не обнаружены; реальные OTP/reset письма не отправлялись.

## Release blockers not settled by this code branch

- Migrations through 042 are recorded in the isolated Supabase test project's migration history; production was not modified.
- Confirm in Supabase Dashboard → API → Exposed schemas that private is absent. SQL check shows anon/authenticator do not have USAGE, but authenticated does; the PostgREST allowlist itself remains unconfirmed.
- Transactional SQL checks for migration 036 passed: symmetric block filtering in both RPCs, sender content-edit rejection, one-time soft-delete acceptance, and undelete rejection. Manual browser/API acceptance with disposable accounts is still required.
- Account deletion UI + JWT-protected Edge Function are implemented and deployed to isolated staging only. Verify with a disposable account, including avatar Storage cleanup, session invalidation, cascades and retry/failure behavior before release. Define moderation-evidence retention first.
- Production email delivery requires a properly configured SMTP provider and verified sender domain.
- Russian-user data residency and applicable personal-data / messaging-service obligations need a qualified legal review before a public launch.
- A real moderation rota and escalation procedure must exist before admitting school-age users.

## Result summary

| Area | Result | Evidence / issue |
|---|---|---|
| CI | PASS for code commit `c212e79` (run 159) | Tests, typecheck, lint, production dependency audit and production build succeeded |
| Vercel Preview | READY for code commit `c212e79` | Stable branch preview URL is listed below; deployment protection may require Vercel sign-in |
| GitHub Pages | Build PASS; deploy FAIL | Separate GitHub Pages deploy job fails after artifact upload; it is not the active preview host |
| Auth / email delivery | Not manually verified | Auth callback lock risk fixed in code; actual SMTP delivery still requires disposable-account verification |
| RLS / RPC / migrations | Database behavior checks PASS in transactions | Migrations through 040 applied to isolated test project only; manual browser acceptance remains |
| DM / groups / Match / block / reports | Database checks PASS | Full UI/E2E acceptance remains open |
| Account deletion | Blocked | Secure deletion and Storage cleanup not implemented |
| Public launch readiness | Blocked | Account deletion, SMTP, Auth hardening, private-schema exposure check, moderation and legal review remain |
