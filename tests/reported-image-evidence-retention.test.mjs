import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(
  new URL('../supabase/migrations/20261224280000_preserve_reported_images_until_operator_cleanup.sql', import.meta.url),
  'utf8',
);
const moderationUi = await readFile(
  new URL('../src/components/ModerationPage.tsx', import.meta.url),
  'utf8',
);

function functionBody(name) {
  const start = migration.indexOf('FUNCTION private.' + name + '(');
  assert.ok(start >= 0, 'missing function: ' + name);
  const end = migration.indexOf('$function$;', start);
  assert.ok(end > start, 'missing body: ' + name);
  return migration.slice(start, end);
}

test('reported image evidence is retained until an operator resolves the report', () => {
  const storageDelete = functionBody('iskra_match_media_can_delete');
  assert.match(storageDelete, /comment_image_cleaned_at IS NULL/);
  assert.match(storageDelete, /r\.status <> 'dismissed'/);
  assert.match(storageDelete, /comment_already_removed/);
  assert.match(storageDelete, /operator_user_id = auth\.uid\(\)/);
  assert.match(storageDelete, /operator_verified = true/);

  const queue = functionBody('iskra_rpc_list_match_comment_reports');
  assert.match(queue, /comment_already_removed/);

  const mark = functionBody('iskra_rpc_mark_match_comment_report_image_cleaned');
  assert.match(mark, /comment_already_removed/);
  assert.match(mark, /storage\.objects/);
});
