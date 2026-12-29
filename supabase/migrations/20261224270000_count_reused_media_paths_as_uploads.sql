-- Count each successful object insertion, including re-use of a previously
-- deleted object path. A uniqueness constraint on (user_id, object_name) let a
-- client delete and re-upload the same path to refresh its ledger timestamp and
-- evade the rolling 24-hour upload count.

ALTER TABLE private.iskra_match_media_upload_log
  DROP CONSTRAINT IF EXISTS iskra_match_media_upload_log_object_unique;

CREATE OR REPLACE FUNCTION private.iskra_log_match_media_upload()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid;
  v_size bigint := 0;
BEGIN
  IF NEW.bucket_id <> 'match-media' OR NEW.owner_id IS NULL THEN
    RETURN NEW;
  END IF;

  BEGIN
    v_user_id := NEW.owner_id::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN NEW;
  END;

  IF COALESCE(NEW.metadata ->> 'size', '') ~ '^[0-9]+$' THEN
    v_size := (NEW.metadata ->> 'size')::bigint;
  END IF;

  -- Keep only the rolling-window history needed for quota enforcement.
  DELETE FROM private.iskra_match_media_upload_log
  WHERE user_id = v_user_id
    AND created_at < now() - interval '24 hours';

  -- No conflict update: every successful new Storage object row is one upload,
  -- even when the owner reuses a filename that existed and was later deleted.
  INSERT INTO private.iskra_match_media_upload_log (
    user_id, object_name, byte_size
  )
  VALUES (v_user_id, NEW.name, v_size);

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_log_match_media_upload() FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';
