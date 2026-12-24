import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('../supabase/functions/delete-account/index.ts', import.meta.url),
  'utf8',
);

test('account deletion cleans only existing allowlisted buckets before Auth deletion', () => {
  assert.ok(source.includes('async function listUserFiles('));
  assert.ok(source.includes('async function removeUserFilesFromExistingBuckets('));
  assert.ok(source.includes('admin.storage.listBuckets()'));
  assert.ok(source.includes('bucket.name ?? bucket.id'));
  assert.ok(source.includes('for (const bucket of ["avatars", "match-media"] as const)'));
  assert.ok(source.includes('if (availableBuckets.has(bucket))'));
  assert.ok(source.includes('await removeUserFiles(admin, userId, bucket)'));
  assert.ok(source.includes('await removeUserFilesFromExistingBuckets(admin, user.id)'));

  const bucketLookup = source.indexOf('await removeUserFilesFromExistingBuckets(admin, user.id)');
  const profileUpdate = source.indexOf('.from("profiles")');
  const authDeletion = source.indexOf('admin.auth.admin.deleteUser(user.id)');

  assert.ok(bucketLookup >= 0);
  assert.ok(profileUpdate > bucketLookup);
  assert.ok(authDeletion > profileUpdate, 'Auth deletion must happen only after Storage and profile cleanup');
});
