import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const nav = await readFile(new URL('../src/components/AppNav.tsx', import.meta.url), 'utf8');
const matches = await readFile(new URL('../src/lib/matches.ts', import.meta.url), 'utf8');
const matchesPage = await readFile(new URL('../src/components/MatchesPage.tsx', import.meta.url), 'utf8');

test('unread match notices refresh per signed-in user and count only unread notices', () => {
  assert.match(matches, /export async function countMyUnreadMatchNotifications\(/);
  assert.match(matches, /supabase\.rpc\('count_my_unread_match_notifications'/);
  assert.match(app, /import \{ countMyUnreadMatchNotifications \} from '@\/lib\/matches'/);
  assert.match(app, /await countMyUnreadMatchNotifications\(\)/);
  assert.doesNotMatch(app, /listMyMatchNotifications/);
  assert.match(app, /setInterval\(\(\) => \{ void refreshMatchNotificationCount\(\); \}, 30000\)/);
  assert.match(app, /useState<number \| null>\(null\)/);
  assert.match(app, /setUnreadMatchNotificationsCount\(null\);\s*if \(!user\?\.id\) return;/);
});

test('desktop and mobile navigation show an accessible badge on the Matches tab', () => {
  assert.match(app, /unreadMatchNotificationsCount=\{unreadMatchNotificationsCount\}/);
  assert.match(nav, /unreadMatchNotificationsCount\?: number \| null/);
  assert.match(nav, /Матчи, новых уведомлений:/);
  assert.match(nav, /if \(key === 'matches' && unreadMatchNotificationsCount === null\)/);
  assert.match(nav, /Матчи, количество непрочитанных уведомлений временно недоступно/);
  assert.match(nav, /if \(key === 'matches' && typeof unreadMatchNotificationsCount === 'number' && unreadMatchNotificationsCount > 0\)/);
  assert.match(nav, /Не удалось загрузить количество непрочитанных уведомлений/);
  assert.match(nav, /renderBadge\(item\.key\)/);
  assert.match(nav, /renderBadge\(item\.key, true\)/);
  assert.match(nav, /value > 99 \? '99\+' : String\(value\)/);
  assert.match(nav, /countLabel\(unreadMatchNotificationsCount\)/);
  assert.match(nav, /aria-current=\{tab === item\.key \? 'page' : undefined\}/);
  assert.match(nav, /const PRIMARY_MOBILE_TABS: Tab\[\] = \['home', 'people', 'matches', 'chats', 'profile'\]/);
  assert.match(nav, /firstMoreItemRef\.current\?\.focus\(\)/);
  assert.match(nav, /event\.key === 'Escape'/);
  assert.match(nav, /moreTriggerRef\.current\?\.focus\(\)/);
  assert.match(nav, /aria-expanded=\{moreOpen\}/);
  assert.match(nav, /aria-controls="iskra-mobile-more-menu"/);
});


test('marking a match notification read immediately updates the navigation badge', () => {
  assert.match(app, /onNotificationRead=\{\(\) => setUnreadMatchNotificationsCount/);
  assert.match(matchesPage, /onNotificationRead\?: \(\) => void/);
  assert.match(matchesPage, /setMatchNotifications\([\s\S]*?onNotificationRead\?\.\(\)/);
});

test('unread badges return to an unknown state after a later refresh fails', () => {
  assert.match(app, /if \(active\) setUnreadMessagesCount\(null\)/);
  assert.match(app, /if \(active\) setUnreadMatchNotificationsCount\(null\)/);
});
