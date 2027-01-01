import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (path) => readFile(new URL(path, import.meta.url), 'utf8');

test('group read state is changed only through the authenticated RPC', async () => {
  const [service, migration] = await Promise.all([
    read('../src/lib/groups.ts'),
    read('../supabase/migrations/20261231210000_group_message_activity_center.sql'),
  ]);

  assert.match(service, /mark_my_group_messages_read/);
  assert.doesNotMatch(service, /\.from\(['"]group_message_reads['"]\)/);
  assert.match(migration, /SECURITY DEFINER[\s\S]*?private\.iskra_mark_group_messages_read/);
  assert.match(migration, /SECURITY INVOKER[\s\S]*?public\.mark_my_group_messages_read/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.mark_my_group_messages_read\(uuid\)/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION public\.mark_my_group_messages_read\(uuid\)[\s\S]*?TO authenticated/);
});

test('group chat records reads through the server and excludes hidden tabs', async () => {
  const [component, migration] = await Promise.all([
    read('../src/components/GroupsPage.tsx'),
    read('../supabase/migrations/20261231210000_group_message_activity_center.sql'),
  ]);

  assert.match(component, /markMyGroupMessagesRead\(group\.id\)/);
  assert.match(component, /document\.visibilityState === 'hidden'/);
  assert.match(component, /if \(!document\.hidden\) void refreshVisibleMessages\(\);/);
  assert.match(component, /message_type === 'user'/);
  assert.match(migration, /private\.is_group_member\(p_group_id\)/);
  assert.match(migration, /m\.created_at >= gm\.joined_at/);
  assert.match(migration, /m\.sender_id <> me/);
});

test('group unread activity opens the exact community chat and contains no message body', async () => {
  const [activity, app, component, migration] = await Promise.all([
    read('../src/components/ActivityPage.tsx'),
    read('../src/App.tsx'),
    read('../src/components/GroupsPage.tsx'),
    read('../supabase/migrations/20261231210000_group_message_activity_center.sql'),
  ]);

  assert.match(activity, /group_message_conversation/);
  assert.match(activity, /onOpenGroup\(item\.entity_id\)/);
  assert.match(app, /initialGroupId=\{communityInitialGroupId\}/);
  assert.match(app, /onOpenGroup=\{openGroup\}/);
  assert.match(component, /onInitialGroupHandled/);
  assert.match(migration, /'group_message_conversation'::text/);
  assert.match(migration, /'group'::text AS entity_type/);
  assert.doesNotMatch(migration, /m\.body/);
});

test('mark-all and the global unread counter include one row per unread group', async () => {
  const migration = await read('../supabase/migrations/20261231210000_group_message_activity_center.sql');
  assert.match(migration, /GROUP BY gm\.group_id/);
  assert.match(migration, /private\.iskra_mark_group_messages_read\(NULL\)/i);
  assert.match(migration, /md5\('group:' \|\| g\.id::text\)::uuid/);
});
