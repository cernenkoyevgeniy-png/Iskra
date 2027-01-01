import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (path) => readFile(new URL(path, import.meta.url), 'utf8');

test('activity client calls only the authenticated RPC interface', async () => {
  const source = await read('../src/lib/activity.ts');

  assert.match(source, /list_my_activity_notifications/);
  assert.match(source, /count_my_unread_activity_notifications/);
  assert.match(source, /mark_my_activity_notification_read/);
  assert.match(source, /mark_all_my_activity_notifications_read/);
  assert.doesNotMatch(source, /\.from\(['"](?:direct_messages|match_notifications|user_activity_notifications)['"]\)/);
});

test('activity center supports all five categories, mark-all, and per-item navigation', async () => {
  const source = await read('../src/components/ActivityPage.tsx');

  for (const category of ['messages', 'communities', 'matches', 'events', 'reports']) {
    assert.match(source, new RegExp(`value: ['"]${category}['"]`));
  }
  assert.match(source, /markAllMyActivityNotificationsRead/);
  assert.match(source, /markMyActivityNotificationRead/);
  assert.match(source, /onOpenChat\(item\.actor_id\)/);
  assert.match(source, /onOpenGroup\(item\.entity_id\)/);
  assert.match(source, /onUnreadCountChange\(\)/);
  assert.match(source, /items\.length >= 60/);
});

test('activity center is reachable from desktop and the mobile primary navigation', async () => {
  const [app, nav] = await Promise.all([
    read('../src/App.tsx'),
    read('../src/components/AppNav.tsx'),
  ]);

  assert.match(app, /tab === 'activity'/);
  assert.match(app, /countMyUnreadActivityNotifications/);
  assert.match(nav, /key: 'activity', label: 'Активность'/);
  assert.match(nav, /'activity'/);
  assert.match(nav, /unreadActivityCount/);
});

test('the client does not copy direct-message bodies into activity notifications', async () => {
  const [service, component] = await Promise.all([
    read('../src/lib/activity.ts'),
    read('../src/components/ActivityPage.tsx'),
  ]);

  assert.doesNotMatch(service, /direct_messages|message_body|message\.body/i);
  assert.doesNotMatch(component, /last_body|message_body|direct_messages/i);
  assert.match(component, /unread_count/);
});
