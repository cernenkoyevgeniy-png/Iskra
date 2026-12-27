-- Restore the latest quota-aware Storage INSERT guard after the active-account
-- Storage hardening migration. Preserve both per-account limits and session enforcement.
BEGIN;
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
     OR parts[4] !~ '^[0-9a-fA-F-]{36}[.]jpg
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
 THEN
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
      WHEN COALESCE(o.metadata ->> 'size', '') ~ '^[0-9]+
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;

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
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
