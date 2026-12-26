import test from 'node:test';
import assert from 'node:assert/strict';
import { readdir } from 'node:fs/promises';

const files = new Set(await readdir(new URL('../supabase/migrations/', import.meta.url)));

const appliedBaseline = [
  '20261221205629_adjust_chat_rate_limits.sql',
  '20261221205721_fix_group_creator_exit_order.sql',
  '20261221205956_enforce_group_creator_successor.sql',
  '20261223200440_055_remove_school_data_from_discovery.sql',
  '20261223200716_056_block_school_profile_fields.sql',
  '20261223201428_057_case_insensitive_nickname_unique.sql',
  '20261223202438_058_remove_duplicate_nickname_index.sql',
];

const pendingAfterBaseline = [
  '20261224100000_prevent_group_creator_removal_and_repair_orphans.sql',
  '20261224101000_preserve_existing_relationship_profile_access.sql',
  '20261224102000_disable_school_class_discovery.sql',
  '20261224103000_safe_blocked_user_list.sql',
  '20261224104000_moderator_report_count_rpc.sql',
  '20261224130000_add_moscow_city_launch.sql',
  '20261224150000_create_supervised_events.sql',
  '20261224170000_moscow_matches_and_comments.sql',
  '20261224180000_match_images_and_comment_photo_moderation.sql',
  '20261224190000_fix_match_media_review_pagination_and_account_cleanup.sql',
  '20261224200000_match_comment_reports_and_adult_moderation.sql',
  '20261224210000_match_media_quotas_and_comment_cleanup.sql',
  '20261224220000_keep_photo_moderation_available_during_publish_pause.sql',
  '20261224230000_keep_reported_comment_images_reviewable.sql',
  '20261224240000_durable_match_media_upload_quotas.sql',
  '20261224250000_rejected_comment_image_cleanup_queue.sql',
  '20261224260000_require_active_accounts_for_event_rpcs.sql',
  '20261224270000_count_reused_media_paths_as_uploads.sql',
  '20261224280000_preserve_reported_images_until_operator_cleanup.sql',
  '20261224290000_list_my_orphaned_match_media.sql',
];

test('the 77-version Supabase baseline has its exact applied migration files', () => {
  for (const filename of appliedBaseline) {
    assert.ok(files.has(filename), 'missing applied baseline migration: ' + filename);
  }
  for (const obsolete of [
    '20261221210000_adjust_chat_rate_limits.sql',
    '20261221210500_fix_group_creator_exit_order.sql',
    '20261221211000_enforce_group_creator_successor.sql',
  ]) {
    assert.ok(!files.has(obsolete), 'stale migration version still present: ' + obsolete);
  }
});

test('all 20 feature migrations are versioned after the remote baseline', () => {
  for (const filename of pendingAfterBaseline) {
    assert.ok(files.has(filename), 'missing pending feature migration: ' + filename);
    assert.ok(filename.slice(0, 14) > '20261223202438');
  }
});

const laterReleaseMigrations = [
  '20261226190000_harden_active_sessions_and_query_limits.sql',
  '20261226193612_account_deletion_media_preservation.sql',
  '20261226200000_index_sports_foreign_keys.sql',
  '20261226201555_match_votes_and_submission_withdrawal.sql',
  '20261226202000_my_registered_matches_and_organizer_votes.sql',
  '20261226203613_match_reporting_and_published_cancellation.sql',
  '20261226211929_notification_unread_count_and_match_fk_indexes.sql',
];

test('the release branch includes all later security and Iskra Sport migrations', () => {
  for (const filename of laterReleaseMigrations) {
    assert.ok(files.has(filename), 'missing release migration: ' + filename);
    assert.ok(filename.slice(0, 14) > '20261224290000');
  }
});
