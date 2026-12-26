import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const service = await readFile(
  new URL('../src/lib/matches.ts', import.meta.url),
  'utf8',
);
const page = await readFile(
  new URL('../src/components/MatchesPage.tsx', import.meta.url),
  'utf8',
);
const migration = await readFile(
  new URL('../supabase/migrations/20261226203000_match_reporting_and_published_cancellation.sql', import.meta.url),
  'utf8',
);

test('only an organizer can cancel their published upcoming match from My applications', () => {
  assert.match(service, /export async function cancelMyPublishedMatch\(/);
  assert.match(service, /supabase\.rpc\('cancel_my_published_match'/);
  assert.match(page, /row\.status === 'approved'/);
  assert.match(page, /onCancelPublished=\{cancelPublishedMatch\}/);
  assert.match(page, /Отменить опубликованный матч/);
  assert.match(migration, /v_created_by <> me/);
  assert.match(migration, /v_status <> 'approved'/);
  assert.match(migration, /v_starts_at <= now\(\)/);
});

test('cancellation notifies registered participants and closes their registrations in the same transaction', () => {
  const start = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_cancel_published_match_and_notify(');
  const end = migration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const body = migration.slice(start, end);
  assert.match(body, /FROM public\.event_registrations registration/);
  assert.match(body, /registration\.status = 'registered'/);
  assert.match(body, /INSERT INTO public\.match_notifications/);
  assert.match(body, /UPDATE public\.event_registrations/);
  assert.match(body, /SET status = 'cancelled'/);
  assert.match(body, /ON CONFLICT \(user_id, match_id\)/);
});

test('match notifications are private and each user can only list or mark their own notifications', () => {
  assert.match(migration, /CREATE TABLE IF NOT EXISTS public\.match_notifications/);
  assert.match(migration, /ALTER TABLE public\.match_notifications ENABLE ROW LEVEL SECURITY/);
  assert.match(migration, /REVOKE ALL ON TABLE public\.match_notifications FROM PUBLIC, anon, authenticated/);
  assert.match(service, /export async function listMyMatchNotifications\(/);
  assert.match(service, /supabase\.rpc\('list_my_match_notifications'/);
  assert.match(service, /export async function markMyMatchNotificationRead\(/);
  assert.match(service, /supabase\.rpc\('mark_my_match_notification_read'/);
  assert.match(migration, /WHERE n\.user_id = me/);
  assert.match(migration, /WHERE id = p_notification_id\s+AND user_id = me/);
  assert.match(page, /Уведомления по матчам/);
  assert.match(page, /onMarkNotificationRead=\{markNotificationRead\}/);
  assert.match(migration, /Матч отменён организатором или модератором/);
  assert.ok(page.includes('{item.message}'));
});

test('cancel reasons are mandatory and validated on the server', () => {
  const start = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_cancel_my_published_match(');
  const end = migration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const body = migration.slice(start, end);
  assert.match(body, /char_length\(COALESCE\(v_reason, ''\)\) NOT BETWEEN 5 AND 300/);
  assert.match(body, /https\?:/);
  assert.ok(body.includes('v_starts_at <= now()'));
});
