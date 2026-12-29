-- Durable per-account upload ledger. Deleting a media object must not reset
-- the daily upload counter. Ledger rows cascade when the Auth account is deleted.
CREATE TABLE IF NOT EXISTS private.iskra_match_media_upload_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  object_name text NOT NULL,
  byte_size bigint NOT NULL CHECK (byte_size >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT iskra_match_media_upload_log_object_unique UNIQUE (user_id, object_name)
);

CREATE INDEX IF NOT EXISTS iskra_match_media_upload_log_user_created_idx
  ON private.iskra_match_media_upload_log (user_id, created_at DESC);

ALTER TABLE private.iskra_match_media_upload_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.iskra_match_media_upload_log FROM PUBLIC, anon, authenticated;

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

  INSERT INTO private.iskra_match_media_upload_log (
    user_id, object_name, byte_size
  )
  VALUES (v_user_id, NEW.name, v_size)
  ON CONFLICT (user_id, object_name)
  DO UPDATE SET
    byte_size = EXCLUDED.byte_size,
    created_at = now();

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS iskra_match_media_upload_quota_log ON storage.objects;
CREATE TRIGGER iskra_match_media_upload_quota_log
AFTER INSERT ON storage.objects
FOR EACH ROW
EXECUTE FUNCTION private.iskra_log_match_media_upload();

-- Count successful uploads from the durable ledger, even after the underlying
-- object is deleted. Retained bytes still use the live Storage object inventory.
CREATE OR REPLACE FUNCTION private.iskra_match_media_can_insert(
  p_name text,
  p_mime text,
  p_size bigint
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  parts text[] := string_to_array(COALESCE(p_name, ''), '/');
  v_match_id uuid;
  v_recent_uploads integer := 0;
  v_total_bytes bigint := 0;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR cardinality(parts) <> 4
     OR parts[1] <> me::text
     OR p_mime <> 'image/jpeg'
     OR COALESCE(p_size, 0) NOT BETWEEN 1 AND 2097152
     OR parts[4] !~ '^[0-9a-fA-F-]{36}[.]jpg$' THEN
    RETURN false;
  END IF;

  BEGIN
    v_match_id := parts[2]::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  PERFORM pg_advisory_xact_lock(hashtextextended(me::text || ':match_media_uploads', 0));

  SELECT count(*)::integer
    INTO v_recent_uploads
  FROM private.iskra_match_media_upload_log l
  WHERE l.user_id = me
    AND l.created_at >= now() - interval '24 hours';

  SELECT COALESCE(sum(
    CASE
      WHEN COALESCE(o.metadata ->> 'size', '') ~ '^[0-9]+$'
        THEN (o.metadata ->> 'size')::bigint
      ELSE 0
    END
  ), 0)::bigint
    INTO v_total_bytes
  FROM storage.objects o
  WHERE o.bucket_id = 'match-media'
    AND left(o.name, char_length(me::text) + 1) = me::text || '/';

  IF v_recent_uploads >= 10
     OR v_total_bytes + p_size > 20971520 THEN
    RETURN false;
  END IF;

  IF parts[3] = 'cover' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.created_by = me
        AND e.status = 'pending'
    );
  ELSIF parts[3] = 'comments' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.status = 'approved'
        AND EXISTS (
          SELECT 1
          FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id IS NOT NULL
            AND c.operator_verified = true
            AND c.publishing_enabled = true
        )
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
             OR (b.blocker_id = e.created_by AND b.blocked_id = me)
        )
    );
  END IF;

  RETURN false;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_log_match_media_upload() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
