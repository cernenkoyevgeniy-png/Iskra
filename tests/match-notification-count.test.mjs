import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const service = await readFile(new URL('../src/lib/matches.ts', import.meta.url), 'utf8');
const activityService = await readFile(new URL('../src/lib/activity.ts', import.meta.url), 'utf8');
const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const nav = await readFile(new URL('../src/components/AppNav.tsx', import.meta.url), 'utf8');
const migration = await readFile(
  new URL('../supabase/migrations/20261226211929_notification_unread_count_and_match_fk_indexes.sql', import.meta.url),
  'utf8',
);
const activityMigration = await readFile(
  new URL('../supabase/migrations/20261231180000_unified_activity_center.sql', import.meta.url),
  'utf8',
);
const sqlRegression = await readFile(
  new URL('./sql/084-notification-unread-count-and-fk-indexes.sql', import.meta.url),
  'utf8',
);

test('the unified activity badge uses an exact server-side count, including legacy match notices', () => {
  assert.match(activityService, /count_my_unread_activity_notifications/);
  assert.match(activityService, /Number\.isSafeInteger\(count\)/);
  assert.match(app, /countMyUnreadActivityNotifications/);
  assert.match(app, /await countMyUnreadActivityNotifications\(\)/);
  assert.match(activityMigration, /FROM public\.match_notifications mn/);
  assert.match(activityMigration, /mn\.user_id = me/);
  assert.match(activityMigration, /mn\.read_at IS NULL/);
  assert.match(nav, /key: 'activity', label: 'Активность'/);
  assert.match(nav, /unreadActivityCount/);
  assert.doesNotMatch(app, /listMyMatchNotifications/);
});

test('legacy match-notification read and count RPCs remain user-scoped and authenticated-only', () => {
  assert.match(service, /export async function countMyUnreadMatchNotifications\(/);
  assert.match(service, /supabase\.rpc\('count_my_unread_match_notifications'/);
  assert.match(migration, /private\.iskra_rpc_count_my_unread_match_notifications/);
  assert.match(migration, /n\.user_id = me/);
  assert.match(migration, /n\.read_at IS NULL/);
  assert.match(migration, /private\.is_current_user_active\(\)/);
  assert.match(migration, /LANGUAGE sql\s+SECURITY INVOKER/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.count_my_unread_match_notifications\(\)[\s\S]*?FROM PUBLIC, anon/);
  assert.match(sqlRegression, /has_function_privilege\('anon', v_public, 'EXECUTE'\)/);
  assert.match(sqlRegression, /n\.user_id = me/);
});

test('foreign keys found unindexed in the last Supabase audit now have explicit indexes', () => {
  for (const name of [
    'events_cancelled_by_idx',
    'match_notifications_match_id_idx',
    'match_report_logs_moderator_id_idx',
    'match_report_logs_report_id_idx',
    'match_reports_match_creator_id_idx',
    'match_reports_match_id_idx',
    'match_reports_moderator_id_idx',
  ]) {
    assert.match(migration, new RegExp(name));
    assert.match(sqlRegression, new RegExp(name));
  }
});
