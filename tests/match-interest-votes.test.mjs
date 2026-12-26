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
  new URL('../supabase/migrations/20261226201555_match_votes_and_submission_withdrawal.sql', import.meta.url),
  'utf8',
);
const followupMigration = await readFile(
  new URL('../supabase/migrations/20261226202000_my_registered_matches_and_organizer_votes.sql', import.meta.url),
  'utf8',
);

test('match interest votes are loaded in one bounded batch for visible cards', () => {
  assert.match(service, /export async function listMatchInterestVotes\(matchIds: string\[\]\)/);
  assert.match(service, /supabase\.rpc\('list_match_interest_votes'/);
  assert.match(service, /p_match_ids: Array\.from\(new Set\(matchIds\)\)/);
  assert.match(page, /await listMatchInterestVotes\(rows\.map\(\(match\) => match\.id\)\)/);
  assert.match(page, /interestByMatchId/);
});

test('each participant can set, switch or remove one private vote per match', () => {
  assert.match(service, /export async function setMatchInterestVote\(/);
  assert.match(service, /supabase\.rpc\('set_match_interest_vote'/);
  assert.match(page, /onInterestChange/);
  assert.match(page, /interest\.my_vote === 1 \? null : 1/);
  assert.match(page, /interest\.my_vote === -1 \? null : -1/);
  assert.match(page, /aria-label=\{interest\.my_vote === 1 \?/);
  assert.match(migration, /PRIMARY KEY \(match_id, user_id\)/);
  assert.match(migration, /CHECK \(vote IN \(-1, 1\)\)/);
});

test('the interface shows aggregate counts but never a voter roster', () => {
  assert.match(page, /interest\.positive_count/);
  assert.match(page, /interest\.negative_count/);
  assert.doesNotMatch(page, /listMatchInterestVoters|list_match_interest_voters|attendee roster/i);
  assert.match(migration, /REVOKE ALL ON TABLE public\.match_interest_votes FROM PUBLIC, anon, authenticated/);
});

test('match organizers can also vote on their own listing', () => {
  const start = followupMigration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_set_match_interest_vote(');
  const end = followupMigration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const latestVoteFunction = followupMigration.slice(start, end);
  assert.doesNotMatch(latestVoteFunction, /v_created_by = me/);
  assert.match(latestVoteFunction, /publishing_enabled = true/);
  assert.match(latestVoteFunction, /private\.is_current_user_active\(\)/);
});
