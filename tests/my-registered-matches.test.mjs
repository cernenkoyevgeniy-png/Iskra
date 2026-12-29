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
  new URL('../supabase/migrations/20261226202000_my_registered_matches_and_organizer_votes.sql', import.meta.url),
  'utf8',
);

test('the client loads only the current user\x27s upcoming registrations through the dedicated RPC', () => {
  assert.match(service, /export async function listMyRegisteredMatches\(sportKey\?: string\)/);
  assert.match(service, /supabase\.rpc\('list_my_registered_matches'/);
  assert.match(service, /p_city: LAUNCH_CITY/);
  assert.match(service, /p_sport_key: sportKey \|\| null/);
  assert.match(page, /type View =[^;]*'registered'/);
  assert.match(page, /listMyRegisteredMatches\(filter\)/);
  assert.match(page, />Мои записи</);
});

test('the registered list shows a safe empty state and keeps leave action available', () => {
  assert.match(page, /view === 'registered' \? 'Пока нет предстоящих записей'/);
  assert.match(page, /Найти матч/);
  assert.match(page, /onToggle=\{toggleRegistration\}/);
  assert.match(page, /await refresh\(\)/);
  assert.match(migration, /mine\.user_id = me/);
  assert.match(migration, /mine\.status = 'registered'/);
  assert.match(migration, /positive_count|registered_count/);
  const start = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_registered_matches(');
  const end = migration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const listFunction = migration.slice(start, end);
  assert.doesNotMatch(listFunction, /SELECT\s+(?:mine|er)\.user_id/i);
});

test('the registered matches RPC does not publish participant identities', () => {
  assert.match(migration, /SECURITY DEFINER/);
  assert.match(migration, /SET search_path = ''/);
  assert.match(migration, /SECURITY INVOKER/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.list_my_registered_matches/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.list_my_registered_matches[^;]*FROM PUBLIC, anon/);
  assert.match(migration, /private\.is_current_user_active\(\)/);
  assert.match(migration, /publishing_enabled = true/);
  assert.match(migration, /NOT EXISTS \([\s\S]*?FROM public\.blocks/);
  assert.doesNotMatch(migration, /attendee_roster|participant_user_ids|list_event_attendees/i);
});
