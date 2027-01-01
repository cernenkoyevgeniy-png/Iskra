import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const nav = await readFile(new URL('../src/components/AppNav.tsx', import.meta.url), 'utf8');
const activity = await readFile(new URL('../src/lib/activity.ts', import.meta.url), 'utf8');
const matchesPage = await readFile(new URL('../src/components/MatchesPage.tsx', import.meta.url), 'utf8');

test('unread activity refreshes per signed-in user and uses exact server-side unread RPCs', () => {
  assert.match(activity, /supabase\.rpc\('count_my_unread_activity_notifications'/);
  assert.match(app, /import \{ countMyUnreadActivityNotifications \} from '@\/lib\/activity'/);
  assert.match(app, /await countMyUnreadActivityNotifications\(\)/);
  assert.match(app, /await getUnreadTotal\(\)/);
  assert.match(app, /setInterval\(\(\) => \{\s*if \(document\.visibilityState !== 'hidden'\) void refresh\(\);\s*\}, 30000\)/);
  assert.match(app, /setUnreadActivityCount\(null\)/);
  assert.match(app, /if \(!user\?\.id\) \{\s*setUnreadActivityCount\(0\)/);
  assert.doesNotMatch(app, /countMyUnreadMatchNotifications/);
});

test('desktop and mobile navigation show the unified Activity badge', () => {
  assert.match(app, /unreadActivityCount=\{unreadActivityCount\}/);
  assert.match(nav, /unreadActivityCount\?: number \| null/);
  assert.match(nav, /Активность, новых уведомлений:/);
  assert.match(nav, /if \(key === 'activity' && unreadActivityCount === null\)/);
  assert.match(nav, /Активность, количество новых уведомлений временно недоступно/);
  assert.match(nav, /if \(key === 'activity' && typeof unreadActivityCount === 'number' && unreadActivityCount > 0\)/);
  assert.match(nav, /Не удалось загрузить количество новых событий/);
  assert.match(nav, /renderBadge\(item\.key\)/);
  assert.match(nav, /renderBadge\(item\.key, true\)/);
  assert.match(nav, /value > 99 \? '99\+' : String\(value\)/);
  assert.match(nav, /countLabel\(unreadActivityCount\)/);
  assert.match(nav, /aria-current=\{tab === item\.key \? 'page' : undefined\}/);
  assert.match(nav, /const PRIMARY_MOBILE_TABS: Tab\[\] = \['home', 'people', 'match', 'matches', 'chats', 'activity'\]/);
  assert.match(nav, /firstMoreItemRef\.current\?\.focus\(\)/);
  assert.match(nav, /event\.key === 'Escape'/);
  assert.match(nav, /moreTriggerRef\.current\?\.focus\(\)/);
  assert.match(nav, /aria-expanded=\{moreOpen\}/);
  assert.match(nav, /aria-controls="iskra-mobile-more-menu"/);
});

test('marking a match notification read immediately refreshes the unified activity badge', () => {
  assert.match(app, /onNotificationRead=\{\(\) => \{ void refreshActivityCount\(\); \}\}/);
  assert.match(matchesPage, /onNotificationRead\?: \(\) => void/);
  assert.match(matchesPage, /setMatchNotifications\([\s\S]*?onNotificationRead\?\.\(\)/);
});

test('all affected badges return to an unknown state after a later refresh fails', () => {
  assert.match(app, /setUnreadActivityCount\(null\)/);
  assert.match(app, /setUnreadMessagesCount\(null\)/);
});
