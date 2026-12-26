import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const nav = await readFile(new URL('../src/components/AppNav.tsx', import.meta.url), 'utf8');
const matches = await readFile(new URL('../src/lib/matches.ts', import.meta.url), 'utf8');

test('unread match notices refresh per signed-in user and count only unread notices', () => {
  assert.match(matches, /export async function countMyUnreadMatchNotifications\(/);
  assert.match(matches, /supabase\.rpc\('count_my_unread_match_notifications'/);
  assert.match(app, /import \{ countMyUnreadMatchNotifications \} from '@\/lib\/matches'/);
  assert.match(app, /await countMyUnreadMatchNotifications\(\)/);
  assert.doesNotMatch(app, /listMyMatchNotifications/);
  assert.match(app, /setInterval\(\(\) => \{ void refreshMatchNotificationCount\(\); \}, 30000\)/);
  assert.match(app, /if \(!user\?\.id\)[\s\S]{0,80}?setUnreadMatchNotificationsCount\(0\)/);
});

test('desktop and mobile navigation show an accessible badge on the Matches tab', () => {
  assert.match(app, /unreadMatchNotificationsCount=\{unreadMatchNotificationsCount\}/);
  assert.match(nav, /unreadMatchNotificationsCount\?: number/);
  assert.match(nav, /Матчи, новых уведомлений:/);
  assert.match(nav, /it.key === 'matches' && unreadMatchNotificationsCount > 0/);
  assert.match(nav, /it\.key === 'matches' && unreadMatchNotificationsCount > 0/g);
  assert.match(nav, /unreadMatchNotificationsCount > 99 \? '99\+' : unreadMatchNotificationsCount/g);
});
