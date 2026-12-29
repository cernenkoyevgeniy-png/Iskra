import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(
  new URL('../supabase/migrations/20261224290000_list_my_orphaned_match_media.sql', import.meta.url),
  'utf8',
);

test('orphaned media recovery RPC is owner-scoped and excludes referenced evidence', () => {
  assert.match(migration, /is_current_user_active/);
  assert.match(migration, /o\.owner_id = me::text/);
  assert.match(migration, /public\.events/);
  assert.match(migration, /public\.match_comments/);
  assert.match(migration, /public\.match_comment_reports/);
  assert.match(migration, /comment_image_cleaned_at IS NULL/);
  assert.match(migration, /private\.iskra_rejected_match_image_cleanup/);
  assert.match(migration, /REVOKE ALL ON FUNCTION public\.list_my_orphaned_match_media\(integer\) FROM PUBLIC, anon/);
});
