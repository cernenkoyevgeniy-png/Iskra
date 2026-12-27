-- ISKRA 02730000: make Storage authorization honour live sessions and
-- owner-controlled safety appointments. Storage RLS is an independent API
-- surface and must not rely on the client-side account restriction screen.
BEGIN;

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
  v_is_operator boolean;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR cardinality(parts) <> 4 THEN
    RETURN false;
  END IF;

  v_is_operator := private.is_verified_safety_operator();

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
            v_is_operator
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
            v_is_operator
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
      v_is_operator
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

CREATE OR REPLACE FUNCTION private.iskra_match_media_can_insert(p_name text, p_mime text, p_size bigint)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  parts text[] := string_to_array(COALESCE(p_name, ''), '/');
  v_match_id uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() OR cardinality(parts) <> 4 OR parts[1] <> me::text
     OR p_mime <> 'image/jpeg' OR COALESCE(p_size, 0) NOT BETWEEN 1 AND 2097152
     OR parts[4] !~ '^[0-9a-fA-F-]{36}[.]jpg$' THEN
    RETURN false;
  END IF;
  BEGIN
    v_match_id := parts[2]::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  IF parts[3] = 'cover' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.created_by = me
        AND e.status = 'pending'
    );
  ELSIF parts[3] = 'comments' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.status = 'approved'
        AND EXISTS (
          SELECT 1 FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id IS NOT NULL
            AND c.operator_verified = true
            AND c.publishing_enabled = true
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
             OR (b.blocker_id = e.created_by AND b.blocked_id = me)
        )
    );
  END IF;
  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_match_media_can_delete(p_name text)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND private.is_current_user_active()
    AND (
      (
        split_part(COALESCE(p_name, ''), '/', 1) = auth.uid()::text
        AND NOT EXISTS (
          SELECT 1 FROM public.events e WHERE e.image_path = p_name
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.match_comments mc WHERE mc.image_path = p_name
        )
        AND NOT EXISTS (
          SELECT 1
          FROM public.match_comment_reports r
          WHERE r.comment_image_path = p_name
            AND r.comment_image_cleaned_at IS NULL
            AND r.status <> 'dismissed'
        )
      )
      OR (
        private.is_verified_safety_operator()
        AND EXISTS (
          SELECT 1
          FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id = auth.uid()
            AND c.operator_verified = true
        )
        AND (
          EXISTS (
            SELECT 1
            FROM public.match_comment_image_moderation_logs l
            WHERE l.image_path = p_name
              AND l.decision = 'rejected'
          )
          OR EXISTS (
            SELECT 1
            FROM public.match_comment_reports r
            JOIN public.match_comment_report_logs l ON l.report_id = r.id
            WHERE r.comment_image_path = p_name
              AND r.comment_image_cleaned_at IS NULL
              AND r.status = 'resolved'
              AND l.action IN ('comment_removed', 'comment_already_removed')
          )
          OR EXISTS (
            SELECT 1
            FROM private.iskra_rejected_match_image_cleanup q
            WHERE q.image_path = p_name
              AND q.cleaned_at IS NULL
          )
        )
      )
    );
$function$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_read(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_read(text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text, text, bigint) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_delete(text) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
COMMIT;
