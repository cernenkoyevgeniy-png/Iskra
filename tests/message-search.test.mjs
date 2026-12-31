import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(
  new URL('../supabase/migrations/20261231230000_message_history_search.sql', import.meta.url),
  'utf8',
);
const messages = await readFile(new URL('../src/lib/messages.ts', import.meta.url), 'utf8');
const groups = await readFile(new URL('../src/lib/groups.ts', import.meta.url), 'utf8');
const chats = await readFile(new URL('../src/components/ChatsPage.tsx', import.meta.url), 'utf8');
const groupPage = await readFile(new URL('../src/components/GroupsPage.tsx', import.meta.url), 'utf8');
const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');

test('message search uses server-side full-text indexes and an authenticated-only RPC', () => {
  assert.match(migration, /USING gin \(to_tsvector\('russian'::regconfig/);
  assert.match(migration, /private\.iskra_rpc_search_messages/);
  assert.match(migration, /public\.search_my_messages/);
  assert.match(migration, /SECURITY DEFINER[\s\S]*?SET search_path = ''/);
  assert.match(migration, /SECURITY INVOKER[\s\S]*?SET search_path = ''/);
  assert.match(migration, /FROM PUBLIC, anon, authenticated/);
  assert.match(migration, /TO authenticated/);
  assert.match(migration, /v_count >= 60/);
  assert.match(migration, /p_before_created_at/);
});

test('server search preserves deleted-message, block, group-membership and system-message boundaries', () => {
  assert.match(migration, /dm\.deleted_at IS NULL/);
  assert.equal((migration.match(/private\.has_block\(/g) ?? []).length, 2);
  assert.match(migration, /CASE WHEN dm\.sender_id = me THEN dm\.recipient_id ELSE dm\.sender_id END,\\s*me/);
  assert.match(migration, /msg\.message_type = 'user'/);
  assert.match(migration, /membership\.user_id = me/);
  assert.match(migration, /char_length\(v_query_text\) > 100/);
  assert.match(migration, /LEAST\(GREATEST\(COALESCE\(p_limit, 20\), 1\), 50\)/);
});

test('client services call the scoped RPC and load a small message window around a search hit', () => {
  assert.match(messages, /search_my_messages/);
  assert.match(messages, /fetchDirectMessagesAround/);
  assert.match(messages, /fetchDirectMessagesAfter/);
  assert.match(groups, /fetchGroupMessagesAround/);
  assert.match(groups, /fetchGroupMessagesAfter/);
});

test('search results open the exact direct or group message and highlight it', () => {
  assert.match(chats, /Поиск по истории сообщений/);
  assert.match(chats, /onOpenGroup\(result\.group_id, result\.message_id\)/);
  assert.match(chats, /initialMessageId/);
  assert.match(chats, /chat-message-\$\{m\.id\}/);
  assert.match(groupPage, /initialMessageId/);
  assert.match(groupPage, /group-message-\$\{m\.id\}/);
  assert.match(app, /communityInitialMessageId/);
  assert.match(app, /chatInitialMessageId/);
});
