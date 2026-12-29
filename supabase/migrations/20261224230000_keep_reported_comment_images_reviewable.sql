-- A reported comment image remains reviewable by the assigned operator after
-- the comment row is removed. No other user receives access to the snapshot image.
CREATE OR REPLACE FUNCTION private.iskra_match_media_can_read(p_name text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  parts text[] := string_to_array(COALESCE(p_name, ''), '/');
  v_match_id uuid;
  v_role text := COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '');
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR cardinality(parts) <> 4 THEN
    RETURN false;
  END IF;

  BEGIN
    v_match_id := parts[2]::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  IF parts[3] = 'cover' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.image_path = p_name
        AND (
          e.created_by = me
          OR (
            v_role = 'moderator'
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id = me
                AND c.operator_verified = true
            )
          )
          OR (
            e.status = 'approved'
            AND NOT EXISTS (
              SELECT 1
              FROM public.blocks b
              WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
                 OR (b.blocker_id = e.created_by AND b.blocked_id = me)
            )
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id IS NOT NULL
                AND c.operator_verified = true
                AND c.publishing_enabled = true
            )
          )
        )
    );
  ELSIF parts[3] = 'comments' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.match_comments mc
      JOIN public.events e ON e.id = mc.event_id
      WHERE mc.event_id = v_match_id
        AND mc.image_path = p_name
        AND e.event_type = 'match'
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = mc.author_id)
             OR (b.blocker_id = mc.author_id AND b.blocked_id = me)
             OR (b.blocker_id = me AND b.blocked_id = e.created_by)
             OR (b.blocker_id = e.created_by AND b.blocked_id = me)
        )
        AND (
          mc.author_id = me
          OR (
            v_role = 'moderator'
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id = me
                AND c.operator_verified = true
            )
          )
          OR (
            mc.image_status = 'approved'
            AND e.status = 'approved'
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id IS NOT NULL
                AND c.operator_verified = true
                AND c.publishing_enabled = true
            )
          )
        )
    ) OR (
      v_role = 'moderator'
      AND EXISTS (
        SELECT 1
        FROM public.match_comment_reports r
        JOIN public.events e ON e.id = r.match_id
        JOIN private.event_safety_config c
          ON c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
        WHERE r.match_id = v_match_id
          AND r.comment_image_path = p_name
          AND r.comment_image_cleaned_at IS NULL
          AND r.status <> 'dismissed'
          AND e.event_type = 'match'
      )
    );
  END IF;

  RETURN false;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_read(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_read(text) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
