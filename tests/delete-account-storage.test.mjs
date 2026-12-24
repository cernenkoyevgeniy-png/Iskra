import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('../supabase/functions/delete-account/index.ts', import.meta.url),
  'utf8',
);

test('account deletion cleans only existing allowlisted buckets before Auth deletion', () => {
  assert.match(source, /async function listUserFiles[\\s\\S]*bucket: "avatars" \\| "match-media"/);
  assert.match(source, /async function removeUserFilesFromExistingBuckets[\\s\\S]*admin\\.storage\\.listBuckets\\(\\)/);
  assert.match(source, /new Set\\([\\s\\S]*bucket\\.name \\?\\? bucket\\.id/);
  assert.match(source, /for \\(const bucket of \\["avatars", "match-media"\\] as const\\)/);
  assert.match(source, /if \\(availableBuckets\\.has\\(bucket\\)\\) \\{[\\s\\S]*await removeUserFiles\\(admin, userId, bucket\\)/);
  assert.match(source, /await removeUserFilesFromExistingBuckets\\(admin, user\\.id\\);/);

  const bucketLookup = source.indexOf('await removeUserFilesFromExistingBuckets(admin, user.id)');
  const profileUpdate = source.indexOf('admin\\n      .from("profiles")');
  const authDeletion = source.indexOf('admin.auth.admin.deleteUser(user.id)');

  assert.ok(bucketLookup >= 0);
  assert.ok(profileUpdate > bucketLookup);
  assert.ok(authDeletion > profileUpdate, 'Auth deletion must happen only after Storage and profile cleanup');
});
