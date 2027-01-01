import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(new URL('../supabase/migrations/20261227190000_account_enforcement_appeals_chat_safety_alerts.sql', import.meta.url), 'utf8');
const staffMigration = await readFile(new URL('../supabase/migrations/20261227200000_safety_staff_assignment_and_role_scoping.sql', import.meta.url), 'utf8');
const legacyReportRls = await readFile(new URL('../supabase/migrations/20261227210000_operator_only_legacy_report_rls.sql', import.meta.url), 'utf8');
const restrictionScreen = await readFile(new URL('../src/components/AccountRestrictionScreen.tsx', import.meta.url), 'utf8');
const gate = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const authProvider = await readFile(new URL('../src/lib/auth.tsx', import.meta.url), 'utf8');
const safetyPanel = await readFile(new URL('../src/components/AccountSafetyPanel.tsx', import.meta.url), 'utf8');
const moderationPage = await readFile(new URL('../src/components/ModerationPage.tsx', import.meta.url), 'utf8');
const telemetry = await readFile(new URL('../src/lib/errorTelemetry.ts', import.meta.url), 'utf8');
const dispatcher = await readFile(new URL('../supabase/functions/dispatch-moderation-alerts/index.ts', import.meta.url), 'utf8');
const webhookValidator = await readFile(new URL('../supabase/functions/dispatch-moderation-alerts/webhook-url-allowlist.mjs', import.meta.url), 'utf8');

test('account restrictions are enforced server-side and target trusted safety staff is protected', () => {
  assert.match(migration, /private\.account_enforcements/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.is_current_user_active\(\)/);
  assert.match(migration, /e\.target_user_id = v_user_id[\s\S]*?e\.revoked_at IS NULL/);
  assert.match(migration, /Нельзя применять ограничение к назначенным сотрудникам безопасности/);
  assert.match(migration, /private\.is_verified_safety_operator\(\)/);
});

test('restricted users can still read their own status and submit a single appeal', () => {
  assert.match(migration, /private\.iskra_rpc_get_my_account_enforcement_status/);
  assert.match(migration, /private\.iskra_rpc_create_account_enforcement_appeal/);
  assert.match(migration, /UNIQUE \(enforcement_id\)/);
  assert.match(restrictionScreen, /createAccountEnforcementAppeal/);
  assert.match(restrictionScreen, /Подать апелляцию/);
  assert.match(gate, /getMyAccountEnforcementStatus/);
  assert.match(gate, /AccountRestrictionScreen/);
  assert.match(gate, /window\.setInterval[\s\S]*?30000/);
  assert.match(gate, /restrictionCheckError/);
  assert.match(gate, /restrictionChecking \\|\\| restrictionCheckError/);
  assert.match(gate, /restrictionStatusToken === session/);
  assert.match(gate, /if \(restriction && restrictionStatusVerified\)[\s\S]*?AccountRestrictionScreen/);
  assert.ok(
    gate.indexOf('const restrictionStatusVerified') < gate.indexOf('if (restriction && restrictionStatusVerified)'),
    'the restriction screen must render only after the current access token has been verified',
  );
  assert.match(gate, /AccountRestrictionScreen key=\{restriction\.enforcement_id\}/);
  assert.match(gate, /refreshAccountAccess\(\)\.catch\(\(\) => undefined\)/);
});

test('appeals require a separately appointed reviewer who did not issue the restriction', () => {
  assert.match(migration, /private\.account_safety_reviewers/);
  assert.match(migration, /v_original_moderator = me/);
  assert.match(migration, /private\.is_verified_appeal_reviewer\(\)/);
  assert.match(safetyPanel, /отдельно назначенный взрослый рецензент/i);
});

test('chat triage flags signals without copying text or applying automatic sanctions', () => {
  assert.match(migration, /private\.iskra_classify_chat_content/);
  assert.match(migration, /direct_messages_chat_safety_triage/);
  assert.match(migration, /group_messages_chat_safety_triage/);
  assert.match(migration, /private\.chat_safety_flags/);
  assert.match(safetyPanel, /автоматических наказаний нет/);
  assert.match(safetyPanel, /Закрыть без удаления/);
});

test('client telemetry sends only sanitized class/category/source fields', () => {
  assert.match(telemetry, /p_category/);
  assert.match(telemetry, /p_error_name/);
  assert.match(telemetry, /p_component/);
  assert.doesNotMatch(telemetry, /stackTrace|componentStack|requestBody|access_token/);
  assert.match(migration, /20/);
  assert.match(migration, /client_error_events/);
  assert.match(migration, /left\(COALESCE\(p_error_name, 'Error'\), 120\)/);
});

test('emergency webhook dispatcher requires service role and signs metadata-only payloads', () => {
  assert.match(dispatcher, /SUPABASE_SERVICE_ROLE_KEY/);
  assert.match(dispatcher, /MODERATION_ALERT_WEBHOOK_URL/);
  assert.match(dispatcher, /MODERATION_ALERT_WEBHOOK_SECRET/);
  assert.match(dispatcher, /MODERATION_ALERT_WEBHOOK_ALLOWED_HOSTS/);
  assert.match(webhookValidator, /allowedHosts[.]has[(]host[)]/);
  assert.match(webhookValidator, /url[.]protocol !== 'https:'/);
  assert.match(webhookValidator, /url[.]port/);
  assert.match(webhookValidator, /url[.]username/);
  assert.match(webhookValidator, /url[.]search/);
  assert.match(webhookValidator, /url[.]hash/);
  assert.match(dispatcher, /webhookSecret\.length < 32/);
  assert.match(dispatcher, /x-iskra-signature/);
  assert.match(dispatcher, /x-iskra-timestamp/);
  assert.match(dispatcher, /idempotency-key.*alert\.alert_id/i);
  assert.match(dispatcher, /redirect: "error"/);
  assert.match(dispatcher, /message content remains in the restricted in-app moderation queue/i);
  assert.doesNotMatch(dispatcher, /message_body|author_nickname|user_email|profile_data/);
});


test('safety staff appointments are owner-only, distinct, auditable and safely revocable', () => {
  assert.match(staffMigration, /private\.safety_staff_assignments/);
  assert.match(staffMigration, /private\.iskra_admin_assign_safety_team/);
  assert.match(staffMigration, /private\.iskra_admin_revoke_safety_role/);
  assert.match(staffMigration, /p_operator_user_id = p_reviewer_user_id/);
  assert.match(staffMigration, /previous_app_role/);
  assert.match(staffMigration, /revocation_note/);
  assert.match(staffMigration, /DELETE FROM auth\.sessions s[\s\S]*?WHERE s\.user_id = v_assignment\.user_id/);
  assert.match(staffMigration, /publishing_enabled = false/);
  assert.match(staffMigration, /REVOKE ALL ON FUNCTION private\.iskra_admin_assign_safety_team[\s\S]*?FROM PUBLIC, anon, authenticated, service_role/);
  assert.match(staffMigration, /REVOKE ALL ON FUNCTION private\.iskra_admin_revoke_safety_role[\s\S]*?FROM PUBLIC, anon, authenticated, service_role/);
  assert.match(staffMigration, /CREATE OR REPLACE FUNCTION public\.get_my_safety_role/);
  assert.match(staffMigration, /CREATE OR REPLACE FUNCTION private\.is_verified_safety_operator\(\)[\s\S]*?private\.is_current_user_active\(\)/);
  assert.match(staffMigration, /CREATE OR REPLACE FUNCTION private\.is_verified_appeal_reviewer\(\)[\s\S]*?private\.is_current_user_active\(\)/);
});

test('operator and independent reviewer have separate server and UI capabilities', () => {
  assert.match(staffMigration, /OR NOT private\.is_verified_appeal_reviewer\(\)/);
  assert.match(staffMigration, /Очередь апелляций доступна только независимому взрослому рецензенту/);
  assert.match(safetyPanel, /get_my_safety_role/);
  assert.match(safetyPanel, /staffRole === 'operator'/);
  assert.match(safetyPanel, /staffRole === 'appeal_reviewer'/);
  assert.match(moderationPage, /staffRole !== 'operator'/);
  assert.match(moderationPage, /staffRole === 'appeal_reviewer'/);
  assert.match(moderationPage, /window\.setInterval[\s\S]*?15000/);
  assert.match(safetyPanel, /window\.setInterval[\s\S]*?15000/);
  assert.match(gate, /AppShell key=\{user\?\.id/);
  assert.match(gate, /safetyRole !== 'operator'/);
});


test('legacy report and audit table RLS policies are restricted to the assigned operator', () => {
  assert.match(legacyReportRls, /USING \([\s\S]*?private\.is_current_user_active\(\)[\s\S]*?reporter_id = auth\.uid\(\)[\s\S]*?OR private\.is_verified_safety_operator\(\)/);
  assert.match(legacyReportRls, /ON public\.reports[\s\S]*?FOR UPDATE[\s\S]*?USING \(private\.is_current_user_active\(\) AND private\.is_verified_safety_operator\(\)\)/);
  assert.match(legacyReportRls, /ON public\.report_logs[\s\S]*?FOR SELECT[\s\S]*?USING \(private\.is_current_user_active\(\) AND private\.is_verified_safety_operator\(\)\)/);
  assert.match(legacyReportRls, /ON public\.report_logs[\s\S]*?FOR INSERT[\s\S]*?WITH CHECK \(private\.is_current_user_active\(\) AND private\.is_verified_safety_operator\(\)\)/);
});


test('restricted appeal screen never exposes raw backend errors and handles sign-out failures', () => {
  assert.equal(restrictionScreen.includes('cause.message'), false);
  assert.ok(restrictionScreen.includes('Не удалось отправить апелляцию. Проверь подключение и повтори попытку.'));
  assert.ok(restrictionScreen.includes('Не удалось проверить восстановление доступа.'));
  assert.ok(restrictionScreen.includes('handleSignOut'));
  assert.ok(restrictionScreen.includes('Не удалось завершить сеанс.'));
  assert.ok(restrictionScreen.includes('disabled={signingOut}'));
});

test('AuthProvider never exposes or logs raw Supabase profile/session errors', () => {
  assert.ok(authProvider.includes('Не удалось загрузить профиль. Проверь подключение и повтори попытку.'));
  assert.equal(authProvider.includes('setProfileError(error.message)'), false);
  assert.equal(authProvider.includes('setProfileError(error instanceof Error'), false);
  assert.equal(authProvider.includes("console.error('profile load failed', error)"), false);
  assert.equal(authProvider.includes("console.error('session load failed', error)"), false);
  assert.equal(authProvider.includes("console.error('profile load failed after auth change', error)"), false);
});

test('moderation navigation follows the live owner-controlled safety role, not a stale JWT claim', () => {
  assert.match(gate, /supabase\.rpc\('get_my_safety_role'\)/);
  assert.match(gate, /safetyRoleToken === currentAccessToken/);
  assert.match(gate, /safetyRole === 'operator' \|\| safetyRole === 'appeal_reviewer'/);
  assert.match(gate, /window\.setInterval[\s\S]*?15000/);
  assert.match(gate, /if \(isModerator \|\| tab !== 'moderation'\) return;/);
  assert.doesNotMatch(gate, /const isModerator = user\?\.app_metadata\?\.role/);
});


test('moderation view state is isolated when the verified safety role changes', () => {
  assert.match(gate, /safetyRole: SafetyRole/);
  assert.match(gate, /<ModerationPage key=\{safetyRole\} \/>/);
  assert.match(gate, /safetyRole=\{safetyRole \?\? 'none'\}/);
});
