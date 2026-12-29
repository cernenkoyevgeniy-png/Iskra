import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const service = await readFile(new URL('../src/lib/groups.ts', import.meta.url), 'utf8');
const component = await readFile(new URL('../src/components/GroupsPage.tsx', import.meta.url), 'utf8');
const migration = await readFile(
  new URL('../supabase/migrations/20261228000700_group_message_idempotency_and_insert_grants.sql', import.meta.url),
  'utf8',
);

test('group message service retries with the same sender-scoped idempotency key', () => {
  assert.match(service, /client_message_id:\s*clientMessageId/);
  assert.match(service, /\.eq\('group_id',\s*groupId\)/);
  assert.match(service, /\.eq\('client_message_id',\s*clientMessageId\)/);
  assert.match(service, /existing\.body !== trimmed/);
});

test('group chat retains drafts and idempotency keys after uncertain delivery', () => {
  assert.match(component, /pendingMessageIds = useRef\(new Map<string, string>\(\)\)/);
  assert.match(component, /sendGroupMessage\(group\.id, body, clientMessageId\)/);
  assert.match(component, /Черновик сохранён/);
  assert.match(component, /pendingMessageIds\.current\.delete\(body\)/);
});

test('group realtime uses durable row identity, not matching message bodies', () => {
  assert.match(component, /function mergeGroupMessage\(/);
  assert.equal(component.includes('placeholderIdx'), false);
  assert.match(component, /message\.client_message_id === clientMessageId/);
});

test('migration grants only the two idempotency columns and keeps chat keys immutable', () => {
  assert.match(migration, /GRANT INSERT \(client_message_id\)[\s\S]*public\.direct_messages TO authenticated/);
  assert.match(migration, /GRANT INSERT \(client_message_id\)[\s\S]*public\.group_messages TO authenticated/);
  assert.match(migration, /BEFORE UPDATE OF client_message_id ON public\.group_messages/);
  assert.equal(/GRANT INSERT\s+ON TABLE public\.(?:direct_messages|group_messages)/.test(migration), false);
});
