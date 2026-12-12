import test from 'node:test';
import assert from 'node:assert/strict';
import { MAX_MESSAGE_LENGTH, normalizeMessageBody } from '../src/lib/messageRules.js';

test('trims whitespace around a message', () => {
  assert.equal(normalizeMessageBody('  hello  '), 'hello');
});

test('rejects empty and whitespace-only messages', () => {
  assert.throws(() => normalizeMessageBody(''), /Пустое сообщение/);
  assert.throws(() => normalizeMessageBody('   '), /Пустое сообщение/);
});

test('rejects non-string input', () => {
  assert.throws(() => normalizeMessageBody(null), /должно быть текстом/);
});

test('accepts a message at the maximum length', () => {
  assert.equal(normalizeMessageBody('x'.repeat(MAX_MESSAGE_LENGTH)).length, MAX_MESSAGE_LENGTH);
});

test('rejects a message over the maximum length', () => {
  assert.throws(() => normalizeMessageBody('x'.repeat(MAX_MESSAGE_LENGTH + 1)), /4000 символов/);
});

test('counts Unicode code points instead of UTF-16 code units', () => {
  const maxEmojiMessage = '😀'.repeat(MAX_MESSAGE_LENGTH);
  assert.equal(Array.from(normalizeMessageBody(maxEmojiMessage)).length, MAX_MESSAGE_LENGTH);
  assert.throws(
    () => normalizeMessageBody('😀'.repeat(MAX_MESSAGE_LENGTH + 1)),
    /4000 символов/,
  );
});
