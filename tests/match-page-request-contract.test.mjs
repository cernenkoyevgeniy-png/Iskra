import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const page = await readFile(new URL('../src/components/MatchPage.tsx', import.meta.url), 'utf8');

test('sports partner card requests ignore stale responses and finish only for the latest request', () => {
  assert.match(page, /const cardsRequestId = useRef\(0\)/);
  assert.match(page, /const requestId = \+\+cardsRequestId\.current/);
  assert.match(page, /if \(requestId !== cardsRequestId\.current\) return;/);
  assert.match(page, /if \(requestId === cardsRequestId\.current\) setLoading\(false\)/);
});

test('sports partner match-list requests cannot overwrite newer results', () => {
  assert.match(page, /const matchesRequestId = useRef\(0\)/);
  assert.match(page, /const requestId = \+\+matchesRequestId\.current/);
  assert.match(page, /if \(requestId === matchesRequestId\.current\) setMatches\(list\)/);
  assert.match(page, /if \(requestId === matchesRequestId\.current\) setMatchesLoading\(false\)/);
});

test('rapid repeated swipes are serialized and late actions are ignored after unmount', () => {
  assert.match(page, /const actingRef = useRef\(false\)/);
  assert.match(page, /if \(!card \|\| actingRef\.current\) return;/);
  assert.match(page, /const actionId = \+\+swipeRequestId\.current/);
  assert.match(page, /if \(actionId !== swipeRequestId\.current\) return;/);
  assert.match(page, /swipeRequestId\.current \+= 1/);
  assert.match(page, /actingRef\.current = false/);
});


const matchService = await readFile(new URL('../src/lib/match.ts', import.meta.url), 'utf8');

test('sports partner cards use only the explicit city-scoped server RPC', () => {
  assert.match(matchService, /supabase\.rpc\('get_match_cards', \{\s*limit_count: limit,\s*city_filter: city\s*\}\)/);
  assert.doesNotMatch(matchService, /supabase\.rpc\('get_match_cards', \{\s*limit_count: limit\s*\}\)/);
});


const profileService = await readFile(new URL('../src/lib/profiles.ts', import.meta.url), 'utf8');

test('people recommendations use only the explicit city-scoped server RPC', () => {
  assert.match(profileService, /supabase\.rpc\('list_recommended', \{\s*limit_count: limit,\s*city_filter: city\s*\}\)/);
  assert.doesNotMatch(profileService, /supabase\.rpc\('list_recommended', \{\s*limit_count: limit\s*\}\)/);
});


const chatPage = await readFile(new URL('../src/components/ChatsPage.tsx', import.meta.url), 'utf8');

test('direct chat UI is keyed by peer so messages and drafts cannot cross conversations', () => {
  assert.match(chatPage, /<ConversationView\s+key=\{activeUser\.id\}\s+other=\{activeUser\}/);
});


const peoplePage = await readFile(new URL('../src/components/PeoplePage.tsx', import.meta.url), 'utf8');
const matchPage = page;

test('viewed profile modals are keyed by user so stale profile state cannot cross identities', () => {
  assert.match(peoplePage, /<UserProfileModal\s+key=\{profileUserId\}\s+userId=\{profileUserId\}/);
  assert.match(matchPage, /<UserProfileModal\s+key=\{profileUserId\}\s+userId=\{profileUserId\}/);
});
