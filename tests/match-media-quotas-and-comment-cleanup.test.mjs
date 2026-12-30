import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(
  new URL('../supabase/migrations/20261224210000_match_media_quotas_and_comment_cleanup.sql', import.meta.url),
  'utf8',
);
const moderationUi = await readFile(
  new URL('../src/components/ModerationPage.tsx', import.meta.url),
  'utf8',
);
const matchesUi = await readFile(
  new URL('../src/components/MatchesPage.tsx', import.meta.url),
  'utf8',
);
const matchesApi = await readFile(
  new URL('../src/lib/matches.ts', import.meta.url),
  'utf8',
);
const photoReviewMigration = await readFile(
  new URL('../supabase/migrations/20261224220000_keep_photo_moderation_available_during_publish_pause.sql', import.meta.url),
  'utf8',
);
const reportPhotoReadMigration = await readFile(
  new URL('../supabase/migrations/20261224230000_keep_reported_comment_images_reviewable.sql', import.meta.url),
  'utf8',
);
const durableQuotaMigration = await readFile(
  new URL('../supabase/migrations/20261224240000_durable_match_media_upload_quotas.sql', import.meta.url),
  'utf8',
);
const rejectedImageCleanupMigration = await readFile(
  new URL('../supabase/migrations/20261224250000_rejected_comment_image_cleanup_queue.sql', import.meta.url),
  'utf8',
);

test('match media uploads have serialized per-account daily and retained-storage quotas', () => {
  assert.match(migration, /pg_advisory_xact_lock\(hashtextextended\(me::text \|\| ':match_media_uploads'/);
  assert.match(migration, /o\.bucket_id = 'match-media'/);
  assert.match(migration, /left\(o\.name, char_length\(me::text\) \+ 1\) = me::text \|\| '\/'/);
  assert.match(migration, /interval '24 hours'/);
  assert.match(migration, /v_recent_uploads >= 10/);
  assert.match(migration, /v_total_bytes \+ p_size > 20971520/);
});

test('removed comment image paths remain available for verified operator cleanup', () => {
  assert.match(migration, /comment_image_path text/);
  assert.match(migration, /comment_image_cleaned_at timestamptz/);
  assert.match(migration, /l\.action = 'comment_removed'/);
  assert.match(migration, /r\.status = 'resolved'/);
  assert.match(migration, /l\.action = 'comment_removed'/);
  assert.match(migration, /operator_user_id = auth\.uid\(\)/);
  assert.match(migration, /operator_verified = true/);
  assert.ok(moderationUi.includes("await supabase.storage.from('match-media').remove([path])"));
  assert.ok(moderationUi.includes("await supabase.rpc('mark_rejected_match_image_cleaned'"));
  assert.ok(moderationUi.includes('Проверь очередь очистки позднее.'));
  assert.equal(moderationUi.includes('storageError.message'), false);
  assert.equal(moderationUi.includes('markError.message'), false);
  assert.match(moderationUi, /mark_match_comment_report_image_cleaned/);
  assert.match(moderationUi, /Очистить фото из хранилища/);
  assert.match(matchesUi, /Очистить временные фото|Повторить очистку временного фото/);
  assert.match(matchesApi, /20 МБ на аккаунт/);
});

test('comment report history is loaded through the adult-gated RPC, not direct table access', () => {
  assert.match(migration, /private\.iskra_rpc_list_match_comment_report_logs/);
  assert.match(migration, /operator_user_id = me[\s\S]*?operator_verified = true/);
  assert.match(moderationUi, /rpc\('list_match_comment_report_logs'\)/);
  assert.match(moderationUi, /comment_image_cleaned/);
});

test('reporting and moderation stay available when new publication is paused', () => {
  const reportCreateStart = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_create_match_comment_report');
  const reportCreateEnd = migration.indexOf('-- Recreate the queue RPC', reportCreateStart);
  const reviewStart = migration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_report');
  const reviewEnd = migration.indexOf('-- Mark media cleanup only', reviewStart);
  assert.ok(reportCreateStart >= 0 && reportCreateEnd > reportCreateStart);
  assert.ok(reviewStart >= 0 && reviewEnd > reviewStart);
  assert.doesNotMatch(migration.slice(reportCreateStart, reportCreateEnd), /publishing_enabled/);
  assert.doesNotMatch(migration.slice(reviewStart, reviewEnd), /publishing_enabled/);
});

test('pending comment photos stay reviewable while publication is paused', () => {
  const start = photoReviewMigration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_image');
  const end = photoReviewMigration.indexOf('REVOKE ALL ON FUNCTION private.iskra_rpc_review_match_comment_image', start);
  assert.ok(start >= 0 && end > start);
  const review = photoReviewMigration.slice(start, end);
  assert.match(review, /operator_user_id = me/);
  assert.match(review, /operator_verified = true/);
  assert.match(review, /is_current_user_active/);
  assert.doesNotMatch(review, /publishing_enabled/);
});

test('retained reported comment photos are readable only by the assigned operator', () => {
  assert.match(reportPhotoReadMigration, /r\.comment_image_path = p_name/);
  assert.match(reportPhotoReadMigration, /r\.comment_image_cleaned_at IS NULL/);
  assert.match(reportPhotoReadMigration, /r\.status <> 'dismissed'/);
  assert.match(reportPhotoReadMigration, /c\.operator_user_id = me/);
  assert.match(reportPhotoReadMigration, /c\.operator_verified = true/);
});

test('daily media upload quota is based on successful uploads, not only retained files', () => {
  assert.match(durableQuotaMigration, /private\.iskra_match_media_upload_log/);
  assert.match(durableQuotaMigration, /AFTER INSERT ON storage\.objects/);
  assert.match(durableQuotaMigration, /REFERENCES auth\.users\(id\) ON DELETE CASCADE/);
  assert.match(durableQuotaMigration, /l\.created_at >= now\(\) - interval '24 hours'/);
  assert.match(durableQuotaMigration, /v_recent_uploads >= 10/);
});


test('rejected comment images have durable adult-gated cleanup and Storage errors are visible', () => {
  assert.match(rejectedImageCleanupMigration, /private\.iskra_rejected_match_image_cleanup/);
  assert.match(rejectedImageCleanupMigration, /ENABLE ROW LEVEL SECURITY/);
  assert.match(rejectedImageCleanupMigration, /REVOKE ALL ON TABLE private\.iskra_rejected_match_image_cleanup FROM PUBLIC, anon, authenticated/);
  assert.match(rejectedImageCleanupMigration, /operator_user_id = me/);
  assert.match(rejectedImageCleanupMigration, /operator_verified = true/);
  assert.match(rejectedImageCleanupMigration, /storage\.objects/);
  assert.match(rejectedImageCleanupMigration, /cleaned_at IS NULL/);
  const reviewStart = rejectedImageCleanupMigration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_image');
  const reviewEnd = rejectedImageCleanupMigration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_list_rejected_match_image_cleanup', reviewStart);
  assert.ok(reviewStart >= 0 && reviewEnd > reviewStart);
  assert.doesNotMatch(rejectedImageCleanupMigration.slice(reviewStart, reviewEnd), /publishing_enabled/);
  const pendingListStart = rejectedImageCleanupMigration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_match_comment_images');
  const pendingListEnd = rejectedImageCleanupMigration.indexOf('-- Harden the older report-image cleanup acknowledgement', pendingListStart);
  assert.ok(pendingListStart >= 0 && pendingListEnd > pendingListStart);
  const pendingList = rejectedImageCleanupMigration.slice(pendingListStart, pendingListEnd);
  assert.match(pendingList, /is_current_user_active/);
  assert.match(pendingList, /operator_user_id = me/);
  assert.match(pendingList, /operator_verified = true/);
  assert.doesNotMatch(pendingList, /publishing_enabled/);
  const reportMarkStart = rejectedImageCleanupMigration.indexOf('CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned');
  const reportMarkEnd = rejectedImageCleanupMigration.indexOf('REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete', reportMarkStart);
  assert.ok(reportMarkStart >= 0 && reportMarkEnd > reportMarkStart);
  assert.match(rejectedImageCleanupMigration.slice(reportMarkStart, reportMarkEnd), /storage\.objects/);
  assert.match(moderationUi, /list_rejected_match_image_cleanup/);
  assert.match(moderationUi, /mark_rejected_match_image_cleaned/);
  assert.match(moderationUi, /Повторить очистку/);
  assert.ok(moderationUi.includes("await supabase.storage.from('match-media').remove([path])"));
  assert.ok(moderationUi.includes("await supabase.rpc('mark_rejected_match_image_cleaned'"));
  assert.ok(moderationUi.includes('Проверь очередь очистки позднее.'));
  assert.equal(moderationUi.includes('storageError.message'), false);
  assert.equal(moderationUi.includes('markError.message'), false);
  assert.match(matchesUi, /pathToClean/);
  assert.match(matchesApi, /class MatchMediaCleanupError/);
  assert.match(matchesApi, /await deleteMatchMediaObject\(path\)/);
});
