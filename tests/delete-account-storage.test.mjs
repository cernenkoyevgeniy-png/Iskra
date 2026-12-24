import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('../supabase/functions/delete-account/index.ts', import.meta.url),
  'utf8',
);

test('account deletion recursively cleans both user-owned Storage buckets before Auth deletion', () => {
  assert.match(source, /async function listUserFiles[\s\S]*bucket: "avatars" \| "match-media"/);
  assert.match(source, /async function removeUserFiles[\s\S]*bucket: "avatars" \| "match-media"/);
  assert.match(source, /await removeUserFiles\(admin, user\.id, "avatars"\);/);
  assert.match(source, /await removeUserFiles\(admin, user\.id, "match-media"\);/);

  const avatarCleanup = source.indexOf('await removeUserFiles(admin, user.id, "avatars")');
  const mediaCleanup = source.indexOf('await removeUserFiles(admin, user.id, "match-media")');
  const authDeletion = source.indexOf('admin.auth.admin.deleteUser(user.id)');

  assert.ok(avatarCleanup >= 0);
  assert.ok(mediaCleanup > avatarCleanup);
  assert.ok(authDeletion > mediaCleanup, 'Auth deletion must happen only after both Storage cleanups succeed');
});
