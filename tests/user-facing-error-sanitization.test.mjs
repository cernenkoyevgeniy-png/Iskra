import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const groups = await readFile(new URL('../src/components/GroupsPage.tsx', import.meta.url), 'utf8');
const safetyPanel = await readFile(new URL('../src/components/AccountSafetyPanel.tsx', import.meta.url), 'utf8');
const moderation = await readFile(new URL('../src/components/ModerationPage.tsx', import.meta.url), 'utf8');
const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');
const profilesService = await readFile(new URL('../src/lib/profiles.ts', import.meta.url), 'utf8');
const protectedScreenPaths = [
  '../src/components/AuthScreen.tsx',
  '../src/components/ResetPasswordScreen.tsx',
  '../src/components/ProfilePage.tsx',
  '../src/components/MatchesPage.tsx',
  '../src/components/MatchPage.tsx',
  '../src/components/MatchPage.tsx',
  '../src/components/EventsPage.tsx',
  '../src/components/ChatsPage.tsx',
  '../src/components/MessageReportDialog.tsx',
  '../src/components/UserProfileModal.tsx',
  '../src/components/AvatarEditor.tsx',
  '../src/components/PeoplePage.tsx',
];
const protectedScreens = await Promise.all(
  protectedScreenPaths.map((path) => readFile(new URL(path, import.meta.url), 'utf8')),
);

test('groups and safety panel use operation-specific fallback copy instead of raw provider errors', () => {
  assert.ok(groups.includes('return fallback;'));
  assert.equal(groups.includes('return error.message'), false);
  assert.equal(groups.includes('return message;'), false);
  assert.equal(groups.includes('e.message'), false);
  assert.equal(groups.includes('error.message'), false);
  assert.ok(safetyPanel.includes('return fallback;'));
  assert.equal(safetyPanel.includes('return error.message'), false);
});

test('moderation queues never expose raw Postgres/PostgREST exception text', () => {
  assert.equal(moderation.includes('cause.message'), false);
  assert.equal(moderation.includes('cause instanceof Error'), false);
  assert.equal(moderation.includes('rpcError.message'), false);
  assert.equal(moderation.includes('storageError.message'), false);
  assert.equal(moderation.includes('markError.message'), false);
  assert.ok(moderation.includes('Не удалось загрузить жалобы.'));
  assert.ok(moderation.includes('Очередь сообщений доступна только назначенному взрослому оператору.'));
  assert.ok(moderation.includes('Проверь очередь очистки позднее.'));
});

test('background counter failures do not print raw error objects to the browser console', () => {
  assert.equal(app.includes("console.warn('Could not refresh the moderator report counter', error)"), false);
  assert.equal(app.includes("console.warn('Could not refresh the unread message counter', error)"), false);
  assert.equal(app.includes("console.warn('Could not refresh the unread match notification counter', error)"), false);
  assert.equal(app.includes("console.warn('Could not refresh the moderator report counter', error)"), false);
  assert.equal(app.includes("console.warn('Could not refresh the unread message counter', error)"), false);
});


test('authentication, profile, sports and chat screens use safe backend error copy', () => {
  for (const screen of protectedScreens) {
    assert.ok(screen.includes("from '@/lib/safeErrorMessage'"));
    assert.equal(screen.includes('error.message'), false);
    assert.equal(screen.includes('cause.message'), false);
  }
});


test('account deletion and avatar cleanup do not expose raw Edge Function or Storage errors', () => {
  assert.ok(profilesService.includes('Не удалось удалить аккаунт. Проверь подключение и повтори попытку.'));
  assert.equal(profilesService.includes('error.message'), false);
  assert.equal(profilesService.includes("console.error('Avatar reference cleared, but Storage cleanup failed', error)"), false);
});
