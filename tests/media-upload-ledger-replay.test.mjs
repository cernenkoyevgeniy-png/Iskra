import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(
  new URL('../supabase/migrations/20261224270000_count_reused_media_paths_as_uploads.sql', import.meta.url),
  'utf8',
);

test('reusing a deleted Storage path cannot reset the rolling upload quota', () => {
  assert.match(migration, /DROP CONSTRAINT IF EXISTS iskra_match_media_upload_log_object_unique/);
  const start = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_log_match_media_upload');
  const end = migration.indexOf('$function$;', start);
  assert.ok(start >= 0 && end > start);
  const trigger = migration.slice(start, end);
  assert.match(trigger, /INSERT INTO private\.iskra_match_media_upload_log/);
  assert.doesNotMatch(trigger, /ON CONFLICT/);
  assert.match(trigger, /DELETE FROM private\.iskra_match_media_upload_log/);
  assert.match(trigger, /interval '24 hours'/);
});
