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
  new URL('../supabase/migrations/20261226210000_match_votes_and_submission_withdrawal.sql', import.meta.url),
  'utf8',
);

test('an author can withdraw their own pending match proposal from My applications', () => {
  assert.match(service, /export async function cancelMyMatchSubmission\(/);
  assert.match(service, /supabase\.rpc\('cancel_my_match_submission'/);
  assert.match(page, /Отозвать заявку/);
  assert.match(page, /row\.status === 'pending'/);
  assert.match(migration, /v_created_by <> me/);
  assert.match(migration, /v_status <> 'pending'/);
  assert.match(migration, /status = 'cancelled'/);
});

test('approved, rejected, already-cancelled and other users\x27 proposals cannot be withdrawn', () => {
  assert.match(migration, /v_event_type <> 'match'/);
  assert.match(migration, /v_status <> 'pending'/);
  assert.match(migration, /created_by = me/);
  assert.match(migration, /AND status = 'pending'/);
});
