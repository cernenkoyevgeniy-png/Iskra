import test from 'node:test';
import assert from 'node:assert/strict';
import { appendUniqueMessage } from '../src/lib/realtimeMessages.js';

test('appends a new database message', () => {
  const messages = [{ id: 'm1', body: 'hello' }];
  const next = appendUniqueMessage(messages, { id: 'm2', body: 'world' });
  assert.deepEqual(next, [
    { id: 'm1', body: 'hello' },
    { id: 'm2', body: 'world' },
  ]);
  assert.equal(messages.length, 1, 'input array is not mutated');
});

test('does not append the same database ID twice', () => {
  const messages = [{ id: 'm1', body: 'hello' }];
  const next = appendUniqueMessage(messages, { id: 'm1', body: 'hello' });
  assert.strictEqual(next, messages);
});

test('keeps distinct messages even when body and sender are identical', () => {
  const messages = [
    { id: 'm1', body: 'same text', sender_id: 'user-a' },
  ];
  const next = appendUniqueMessage(messages, {
    id: 'm2',
    body: 'same text',
    sender_id: 'user-a',
  });
  assert.equal(next.length, 2);
  assert.deepEqual(next.map((message) => message.id), ['m1', 'm2']);
});

test('keeps existing row when a duplicate ID arrives with different payload', () => {
  const messages = [{ id: 'm1', body: 'original' }];
  const next = appendUniqueMessage(messages, { id: 'm1', body: 'replacement' });
  assert.deepEqual(next, [{ id: 'm1', body: 'original' }]);
});
