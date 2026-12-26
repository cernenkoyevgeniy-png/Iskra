-- ISKRA 076: repeated upload paths cannot reset the 24-hour media quota.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

-- Create one consented synthetic Auth user so the ledger test runs on a blank DB.
DO $fixture$
DECLARE
  v_user_id uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    v_user_id,
    'authenticated',
    'authenticated',
    'ledger-' || v_user_id::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'ledger_' || substr(v_user_id::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(),
    now()
  );
END;
$fixture$;

-- Supabase protects storage.objects from direct SQL DELETE. Replay the same
-- Storage insert event through the exact production trigger on a temporary table,
-- leaving the protected Storage catalog untouched.
CREATE TEMP TABLE iskra_storage_object_events (
  bucket_id text NOT NULL,
  name text NOT NULL,
  owner_id text,
  metadata jsonb
) ON COMMIT DROP;

CREATE TRIGGER iskra_test_match_media_upload_quota_log
AFTER INSERT ON pg_temp.iskra_storage_object_events
FOR EACH ROW
EXECUTE FUNCTION private.iskra_log_match_media_upload();

DO $test$
DECLARE
  v_trigger text;
  v_user_id uuid;
  v_object_name text;
  v_upload_count integer;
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

  IF NOT EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'storage'
      AND c.relname = 'objects'
      AND t.tgname = 'iskra_match_media_upload_quota_log'
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'The durable upload ledger trigger is missing from storage.objects';
  END IF;

  SELECT id INTO v_user_id
  FROM auth.users
  ORDER BY created_at ASC
  LIMIT 1;
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'An isolated staging test account is required for the upload trigger behavior test';
  END IF;

  v_object_name := 'quota-probe/' || gen_random_uuid()::text || '.jpg';

  INSERT INTO pg_temp.iskra_storage_object_events (bucket_id, name, owner_id, metadata)
  VALUES
  (
    'match-media',
    v_object_name,
    v_user_id::text,
    jsonb_build_object('mimetype', 'image/jpeg', 'size', 1)
  ),
  (
    'match-media',
    v_object_name,
    v_user_id::text,
    jsonb_build_object('mimetype', 'image/jpeg', 'size', 1)
  );

  SELECT count(*)::integer INTO v_upload_count
  FROM private.iskra_match_media_upload_log
  WHERE user_id = v_user_id
    AND object_name = v_object_name;

  IF v_upload_count <> 2 THEN
    RAISE EXCEPTION 'Repeated Storage insert events for one path must create separate ledger entries (count=%)', v_upload_count;
  END IF;
END;
$test$;

ROLLBACK;
