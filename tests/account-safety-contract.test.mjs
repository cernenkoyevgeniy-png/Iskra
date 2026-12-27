import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(new URL('../supabase/migrations/20261227190000_account_enforcement_appeals_chat_safety_alerts.sql', import.meta.url), 'utf8');
const restrictionScreen = await readFile(new URL('../src/components/AccountRestrictionScreen.tsx', import.meta.url), 'utf8');
const gate = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const safetyPanel = await readFile(new URL('../src/components/AccountSafetyPanel.tsx', import.meta.url), 'utf8');
const telemetry = await readFile(new URL('../src/lib/errorTelemetry.ts', import.meta.url), 'utf8');
const dispatcher = await readFile(new URL('../supabase/functions/dispatch-moderation-alerts/index.ts', import.meta.url), 'utf8');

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
  assert.match(dispatcher, /allowedHosts[.]has[(]host[)]/);
  assert.match(dispatcher, /webhookSecret\.length < 32/);
  assert.match(dispatcher, /x-iskra-signature/);
  assert.match(dispatcher, /x-iskra-timestamp/);
  assert.match(dispatcher, /idempotency-key.*alert\.alert_id/i);
  assert.match(dispatcher, /redirect: "error"/);
  assert.match(dispatcher, /message content remains in the restricted in-app moderation queue/i);
  assert.doesNotMatch(dispatcher, /message_body|author_nickname|user_email|profile_data/);
});
