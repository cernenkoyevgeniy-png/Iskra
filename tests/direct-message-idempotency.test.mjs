import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const messages = await readFile(new URL('../src/lib/messages.ts', import.meta.url), 'utf8');
const chats = await readFile(new URL('../src/components/ChatsPage.tsx', import.meta.url), 'utf8');
const migration = await readFile(
  new URL('../supabase/migrations/20261228000600_dm_send_idempotency.sql', import.meta.url),
  'utf8',
);

test('direct message service sends and reconciles by the same client message key', () => {
  assert.match(messages, /client_message_id:\s*clientMessageId/);
  assert.match(messages, /\.eq\('client_message_id',\s*clientMessageId\)/);
  assert.match(messages, /existing\.recipient_id !== recipientId \|\| existing\.body !== trimmed/);
});

test('chat retries keep the key and preserve the draft after an uncertain result', () => {
  assert.match(chats, /pendingMessageIds = useRef\(new Map<string, string>\(\)\)/);
  assert.match(chats, /sendDirectMessage\(other\.id, body, clientMessageId\)/);
  assert.match(chats, /Черновик сохранён/);
  assert.match(chats, /pendingMessageIds\.current\.delete\(body\)/);
});

test('realtime messages are deduplicated by database id, not by matching message text', () => {
  assert.match(chats, /function mergeDirectMessage\(current: DirectMessage\[\], incoming: DirectMessage\)/);
  assert.equal(chats.includes('placeholderIdx'), false);
  assert.match(chats, /message\.client_message_id === clientMessageId/);
});

test('database migration backfills and freezes a unique per-sender idempotency key', () => {
  assert.match(migration, /SET client_message_id = gen_random_uuid\(\)/);
  assert.match(migration, /CREATE UNIQUE INDEX IF NOT EXISTS dm_sender_client_message_id_uidx/);
  assert.match(migration, /BEFORE UPDATE OF client_message_id/);
  assert.match(migration, /REVOKE ALL ON FUNCTION private\.prevent_direct_message_idempotency_key_change\(\)/);
});
