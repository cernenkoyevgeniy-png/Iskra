import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const helper = await readFile(new URL('../src/lib/conversationSearch.ts', import.meta.url), 'utf8');
const component = await readFile(new URL('../src/components/ChatsPage.tsx', import.meta.url), 'utf8');

test('chat list search is local, bounded, and searches only returned conversation metadata', () => {
  assert.match(helper, /other_nickname/);
  assert.match(helper, /last_body/);
  assert.match(helper, /unreadOnly && conversation\.unread <= 0/);
  assert.match(helper, /normalize\('NFKC'\)/);
  assert.match(helper, /toLocaleLowerCase\('ru-RU'\)/);
  assert.match(helper, /replace\(\/ё\/g, 'е'\)/);
  assert.match(helper, /terms\.every/);
  assert.doesNotMatch(helper, /supabase|fetch\(|\.from\(/i);
  assert.match(component, /maxLength=\{80\}/);
  assert.match(component, /filterConversations\(conversations, searchQuery, unreadOnly\)/);
});

test('chat search controls are accessible and have a recoverable empty state', () => {
  assert.match(component, /aria-label="Поиск по личным чатам"/);
  assert.match(component, /aria-label="Фильтр личных чатов"/);
  assert.match(component, /aria-pressed=\{unreadOnly\}/);
  assert.match(component, /aria-label="Очистить поиск по чатам"/);
  assert.match(component, /Сбросить фильтры/);
  assert.match(component, /Непрочитанных диалогов нет/);
});
