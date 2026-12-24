-- ISKRA 076: repeated upload paths cannot reset the 24-hour media quota.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_trigger text;
BEGIN
  IF to_regclass('private.iskra_match_media_upload_log') IS NULL THEN
    RAISE EXCEPTION 'Durable media upload ledger is missing';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'private.iskra_match_media_upload_log'::regclass
      AND conname = 'iskra_match_media_upload_log_object_unique'
  ) THEN
    RAISE EXCEPTION 'The per-object unique constraint can reset the rolling upload counter';
  END IF;

  v_trigger := pg_get_functiondef(
    'private.iskra_log_match_media_upload()'::regprocedure
  );

  IF position('INSERT INTO private.iskra_match_media_upload_log' IN v_trigger) = 0
     OR position('ON CONFLICT' IN v_trigger) > 0 THEN
    RAISE EXCEPTION 'Every successful Storage object insertion must create a new upload ledger row';
  END IF;

  IF position('DELETE FROM private.iskra_match_media_upload_log' IN v_trigger) = 0
     OR position('interval ''24 hours''' IN v_trigger) = 0 THEN
    RAISE EXCEPTION 'Old ledger rows should be pruned outside the rolling quota window';
  END IF;

  IF has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'SELECT')
     OR has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'INSERT')
     OR has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'UPDATE')
     OR has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'DELETE') THEN
    RAISE EXCEPTION 'The media upload ledger must stay inaccessible to client roles';
  END IF;
END;
$test$;

ROLLBACK;
