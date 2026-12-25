-- Preserve report evidence until the assigned adult operator has explicitly
-- resolved the report. An author may delete the comment row, but must not be able
-- to remove the image snapshot while an undismissed report still needs review.
-- Also allow the operator to finish cleanup when the author removed the comment
-- before moderation (the audit action is comment_already_removed).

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
        COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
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

-- A report whose comment was deleted by its author still requires an explicit
-- operator resolution before its evidence photo can be cleaned.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_comment_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  report_id uuid,
  comment_id uuid,
  comment_exists boolean,
  comment_image_path text,
  comment_image_cleanup_allowed boolean,
  comment_image_cleaned_at timestamptz,
  match_id uuid,
  match_title text,
  comment_author_id uuid,
  author_nickname text,
  comment_body text,
  reporter_nickname text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Очередь доступна только назначенному взрослому оператору';
  END IF;
  IF p_status IS NOT NULL
     AND p_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый фильтр статуса';
  END IF;

  RETURN QUERY
  SELECT
    r.id,
    r.comment_id,
    (r.comment_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.match_comments mc WHERE mc.id = r.comment_id
    )),
    r.comment_image_path,
    (
      r.comment_image_path IS NOT NULL
      AND r.comment_image_cleaned_at IS NULL
      AND r.status = 'resolved'
      AND NOT EXISTS (
        SELECT 1 FROM public.match_comments mc WHERE mc.id = r.comment_id
      )
      AND EXISTS (
        SELECT 1 FROM public.match_comment_report_logs l
        WHERE l.report_id = r.id
          AND l.action IN ('comment_removed', 'comment_already_removed')
      )
    ),
    r.comment_image_cleaned_at,
    r.match_id, r.match_title, r.comment_author_id,
    r.author_nickname, r.comment_body, r.reporter_nickname,
    r.reason, r.details, r.status, r.created_at, r.moderator_note
  FROM public.match_comment_reports r
  WHERE p_status IS NULL OR r.status = p_status
  ORDER BY r.created_at ASC
  LIMIT 100;
END;
$function$;

-- Only the assigned operator may acknowledge cleanup, and only after Storage
-- confirms the snapshot object is absent. Accept both explicit removal actions:
-- the operator removed it, or the author had removed it before review.
CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned(
  p_report_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_image_path text;
  v_cleaned_at timestamptz;
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1 FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Очистка фото доступна только назначенному взрослому оператору';
  END IF;

  SELECT r.comment_image_path, r.comment_image_cleaned_at
    INTO v_image_path, v_cleaned_at
  FROM public.match_comment_reports r
  WHERE r.id = p_report_id
    AND r.comment_image_path IS NOT NULL
    AND r.status = 'resolved'
    AND NOT EXISTS (
      SELECT 1 FROM public.match_comments mc WHERE mc.id = r.comment_id
    )
    AND EXISTS (
      SELECT 1 FROM public.match_comment_report_logs l
      WHERE l.report_id = r.id
        AND l.action IN ('comment_removed', 'comment_already_removed')
    )
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Нет подтверждённой очистки фото для этой жалобы';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'match-media'
      AND o.name = v_image_path
  ) THEN
    RAISE EXCEPTION 'Файл всё ещё присутствует в Storage; очистка не подтверждена';
  END IF;

  IF v_cleaned_at IS NOT NULL THEN
    RETURN;
  END IF;

  UPDATE public.match_comment_reports
  SET comment_image_cleaned_at = now()
  WHERE id = p_report_id;

  INSERT INTO public.match_comment_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (
    p_report_id, me, 'comment_image_cleaned', 'resolved', 'resolved',
    'Фото удалено из закрытого хранилища через Storage API'
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_delete(text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comment_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comment_reports(text) TO authenticated;
REVOKE ALL ON FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned(uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
