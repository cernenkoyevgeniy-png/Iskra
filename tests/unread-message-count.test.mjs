import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const nav = await readFile(new URL('../src/components/AppNav.tsx', import.meta.url), 'utf8');
const messages = await readFile(new URL('../src/lib/messages.ts', import.meta.url), 'utf8');

test('an unread-message query failure is not converted into a zero count', () => {
  assert.match(messages, /if \(error\) throw error/);
  assert.match(app, /useState<number \| null>\(null\)/);
  assert.match(app, /setUnreadMessagesCount\(null\)/);
  assert.match(app, /const messageCount = await getUnreadTotal\(\);[\s\S]*?setUnreadMessagesCount\(messageCount\)/);
  assert.match(app, /if \(!user\?\.id\)[\s\S]*?setUnreadMessagesCount\(0\)/);
});

test('the unread message count has one owner and is refreshed by the unified badge poller', () => {
  assert.equal((app.match(/getUnreadTotal\(\)/g) ?? []).length, 1);
  assert.equal(app.includes('refreshUnreadCount'), false);
  assert.match(app, /setUnreadActivityCount\(null\);[\s\S]*?setUnreadMessagesCount\(null\);/);
  assert.match(app, /await refreshActivityCount\(\)/);
});

test('the navigation visibly distinguishes unknown unread count from a known empty inbox', () => {
  assert.match(nav, /if \(key === 'chats' && unreadMessagesCount === null\)/);
  assert.match(nav, /Не удалось загрузить количество непрочитанных сообщений/);
  assert.match(nav, /количество непрочитанных сообщений временно недоступно/);
  assert.match(nav, /typeof unreadMessagesCount === 'number' && unreadMessagesCount > 0/);
  assert.match(nav, /countLabel\(unreadMessagesCount\)/);
});
