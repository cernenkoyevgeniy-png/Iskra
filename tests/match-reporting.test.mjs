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
const moderation = await readFile(
  new URL('../src/components/ModerationPage.tsx', import.meta.url),
  'utf8',
);
const migration = await readFile(
  new URL('../supabase/migrations/20261226203000_match_reporting_and_published_cancellation.sql', import.meta.url),
  'utf8',
);

test('users can report a published match with a bounded reason and optional details', () => {
  assert.match(service, /export type MatchReportReason = 'unsafe_location'/);
  assert.match(service, /export async function submitMatchReport\(/);
  assert.match(service, /supabase\.rpc\('create_match_report'/);
  assert.match(page, /submitMatchReport\(match\.id, matchReportReason, matchReportDetails\)/);
  assert.match(page, /Пожаловаться на матч/);
  assert.match(page, /unsafe_location/);
  assert.match(page, /Недостоверная информация/);
  assert.match(page, /Личные данные или контакты/);
  assert.match(page, /Жалоба на матч отправлена назначенному модератору/);
});

test('match reports are private and can only be reviewed by the verified adult operator', () => {
  assert.match(migration, /CREATE TABLE IF NOT EXISTS public\.match_reports/);
  assert.match(migration, /ALTER TABLE public\.match_reports ENABLE ROW LEVEL SECURITY/);
  assert.match(migration, /REVOKE ALL ON TABLE public\.match_reports FROM PUBLIC, anon, authenticated/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.iskra_rpc_list_match_reports/);
  assert.match(migration, /operator_user_id = me[\s\S]{0,100}?operator_verified = true/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION private\.iskra_rpc_review_match_report/);
  assert.match(migration, /CREATE OR REPLACE FUNCTION public\.review_match_report/);
  assert.match(migration, /LANGUAGE sql\s+SECURITY INVOKER/);
  assert.match(migration, /CREATE TABLE IF NOT EXISTS public\.match_report_logs/);
  assert.match(migration, /INSERT INTO public\.match_report_logs/);
});

test('a report cannot be submitted against the reporter\x27s own match or a blocked organizer', () => {
  const start = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_create_match_report(');
  const end = migration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const body = migration.slice(start, end);
  assert.match(body, /IF v_creator_id = me THEN/);
  assert.match(body, /FROM public\.blocks b/);
  assert.match(body, /p_match_id/);
  assert.match(body, /interval '24 hours'/);
  assert.match(body, /v_count >= 10/);
});

test('only the designated operator can remove a match from public listings in a report decision', () => {
  const start = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_report(');
  const end = migration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const body = migration.slice(start, end);
  assert.match(body, /operator_user_id = me/);
  assert.match(body, /operator_verified = true/);
  assert.match(body, /p_unpublish_match/);
  assert.match(body, /private\.iskra_cancel_published_match_and_notify/);
  assert.match(moderation, /Жалобы на матчи/);
  assert.match(moderation, /reviewMatchReport\(report, 'resolved', true\)/);
  assert.match(moderation, /Снять матч с публикации/);
});
