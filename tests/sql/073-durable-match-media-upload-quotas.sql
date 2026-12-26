-- ISKRA 073: durable upload quota survives Storage object deletion.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_insert text;
  v_trigger text;
BEGIN
  IF to_regclass('private.iskra_match_media_upload_log') IS NULL THEN
    RAISE EXCEPTION 'Durable match-media upload ledger is missing';
  END IF;

  IF NOT (
    SELECT relrowsecurity FROM pg_class
    WHERE oid = 'private.iskra_match_media_upload_log'::regclass
  ) THEN
    RAISE EXCEPTION 'Upload ledger must have RLS enabled';
  END IF;

  IF has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'SELECT')
     OR has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'INSERT')
     OR has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'UPDATE')
     OR has_table_privilege('authenticated', 'private.iskra_match_media_upload_log', 'DELETE') THEN
    RAISE EXCEPTION 'Clients must not access the upload ledger directly';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid = 'storage.objects'::regclass
      AND tgname = 'iskra_match_media_upload_quota_log'
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'Storage upload ledger trigger is missing';
  END IF;

  v_insert := pg_get_functiondef(
    'private.iskra_match_media_can_insert(text,text,bigint)'::regprocedure
  );
  IF position('iskra_match_media_upload_log' IN v_insert) = 0
     OR position('interval ''24 hours''' IN v_insert) = 0
     OR position('v_recent_uploads >= 10' IN v_insert) = 0 THEN
    RAISE EXCEPTION 'Daily upload limit must use durable successful-upload history';
  END IF;

  v_trigger := pg_get_functiondef(
    'private.iskra_log_match_media_upload()'::regprocedure
  );
  IF position('storage.objects' IN v_trigger) > 0
     OR position('match-media' IN v_trigger) = 0
     OR position('INSERT INTO private.iskra_match_media_upload_log' IN v_trigger) = 0
     OR position('ON CONFLICT' IN v_trigger) > 0 THEN
    RAISE EXCEPTION 'Upload trigger must record every match-media object insertion without conflict updates';
  END IF;
END;
$test$;

ROLLBACK;
