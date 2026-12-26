import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('../supabase/functions/delete-account/index.ts', import.meta.url),
  'utf8',
);
const migration = await readFile(
  new URL('../supabase/migrations/20261226193612_account_deletion_media_preservation.sql', import.meta.url),
  'utf8',
);

test('account deletion cleans only existing allowlisted buckets before Auth deletion', () => {
  assert.ok(source.includes('async function listUserFiles('));
  assert.ok(source.includes('async function removeUserFilesFromExistingBuckets('));
  assert.ok(source.includes('admin.storage.listBuckets()'));
  assert.ok(source.includes('bucket.name ?? bucket.id'));
  assert.ok(source.includes('availableBuckets.has("avatars")'));
  assert.ok(source.includes('availableBuckets.has("match-media")'));
  assert.ok(source.includes('await removeUserFiles(admin, userId, "avatars")'));
  assert.ok(source.includes('await removeUserFiles(admin, userId, "match-media", protectedPaths)'));

  const bucketLookup = source.indexOf('await removeUserFilesFromExistingBuckets(admin, user.id)');
  const profileUpdate = source.indexOf('.from("profiles")');
  const authDeletion = source.indexOf('admin.auth.admin.deleteUser(user.id)');

  assert.ok(bucketLookup >= 0);
  assert.ok(profileUpdate > bucketLookup);
  assert.ok(authDeletion > profileUpdate, 'Auth deletion must happen only after Storage and profile cleanup');
});

test('account deletion preserves every match-media object still held for moderation', () => {
  assert.ok(source.includes('async function listProtectedMatchMediaPaths('));
  assert.ok(source.includes('admin.rpc("list_account_deletion_protected_media_paths")'));
  assert.ok(source.includes('.order("image_path", { ascending: true })'));
  assert.ok(source.includes('.range(offset, offset + PAGE_SIZE - 1)'));
  assert.ok(source.includes('protectedPaths.add(entry.image_path)'));
  assert.ok(source.includes('paths.filter((path) => !protectedPaths.has(path))'));
  assert.ok(source.includes('const protectedPaths = await listProtectedMatchMediaPaths(admin)'));
  assert.doesNotMatch(source, /\.from\("match_comment_reports"\)/);

  assert.ok(migration.includes('public.match_comment_reports'));
  assert.ok(migration.includes('private.iskra_rejected_match_image_cleanup'));
  assert.ok(migration.includes('status <> \'dismissed\''));
  assert.ok(migration.includes('cleaned_at IS NULL'));
  assert.ok(migration.includes('TO service_role'));
  assert.ok(migration.includes('FROM PUBLIC, anon, authenticated'));

  const evidenceCheck = source.indexOf('const protectedPaths = await listProtectedMatchMediaPaths(admin)');
  const matchMediaRemoval = source.indexOf('await removeUserFiles(admin, userId, "match-media", protectedPaths)');
  const authDeletion = source.indexOf('admin.auth.admin.deleteUser(user.id)');

  assert.ok(evidenceCheck >= 0);
  assert.ok(matchMediaRemoval > evidenceCheck, 'Evidence must be checked before match-media removal');
  assert.ok(authDeletion > matchMediaRemoval, 'Evidence checks and media cleanup must precede Auth deletion');
});
