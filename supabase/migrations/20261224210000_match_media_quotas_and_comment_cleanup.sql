-- ISKRA SPORT hardening: per-account media quotas, moderator media cleanup,
-- and a unified audit trail for comment-specific moderation.
-- Apply only after migration-history reconciliation on an isolated staging DB.

ALTER TABLE public.match_comment_reports
  ADD COLUMN IF NOT EXISTS comment_image_path text,
  ADD COLUMN IF NOT EXISTS comment_image_cleaned_at timestamptz;

-- Capture the comment image path at report time; the value is stored only in the
-- private report table and exposed solely to the assigned verified operator.
CREATE OR REPLACE FUNCTION private.iskra_rpc_create_match_comment_report(
  p_comment_id uuid,
  p_reason text,
  p_details text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_reason text := lower(btrim(COALESCE(p_reason, '')));
  v_details text := NULLIF(btrim(p_details), '');
  v_comment_body text;
  v_comment_image_path text;
  v_author_id uuid;
  v_event_id uuid;
  v_match_title text;
  v_author_nickname text;
  v_reporter_nickname text;
  v_report_id uuid;
  v_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF v_reason NOT IN ('spam', 'harassment', 'personal_data', 'inappropriate', 'other') THEN
    RAISE EXCEPTION 'Выбери причину жалобы';
  END IF;
  IF char_length(COALESCE(v_details, '')) > 500 THEN
    RAISE EXCEPTION 'Пояснение слишком длинное';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Жалобы на комментарии временно недоступны: оператор не активирован';
  END IF;

  SELECT mc.body, mc.image_path, mc.author_id, mc.event_id,
         e.title, author.nickname, reporter.nickname
    INTO v_comment_body, v_comment_image_path, v_author_id, v_event_id,
         v_match_title, v_author_nickname, v_reporter_nickname
  FROM public.match_comments mc
  JOIN public.events e ON e.id = mc.event_id
  JOIN public.profiles author ON author.id = mc.author_id
  JOIN public.profiles reporter ON reporter.id = me
  WHERE mc.id = p_comment_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Комментарий недоступен для жалобы';
  END IF;
  IF v_author_id = me THEN
    RAISE EXCEPTION 'Нельзя пожаловаться на собственный комментарий';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_author_id)
       OR (b.blocker_id = v_author_id AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Нельзя отправить жалобу из-за настроек блокировки';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(me::text || ':match_comment_reports', 0));
  SELECT count(*)::integer INTO v_count
  FROM public.match_comment_reports r
  WHERE r.reporter_id = me
    AND r.created_at >= now() - interval '24 hours';
  IF v_count >= 10 THEN
    RAISE EXCEPTION 'Лимит жалоб достигнут. Попробуй завтра';
  END IF;

  INSERT INTO public.match_comment_reports (
    comment_id, match_id, match_title, comment_author_id, author_nickname,
    comment_body, comment_image_path, reporter_id, reporter_nickname, reason, details
  )
  VALUES (
    p_comment_id, v_event_id, v_match_title, v_author_id, v_author_nickname,
    v_comment_body, v_comment_image_path, me, v_reporter_nickname, v_reason, v_details
  )
  ON CONFLICT (reporter_id, comment_id) WHERE comment_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_report_id;

  IF v_report_id IS NULL THEN
    RAISE EXCEPTION 'Ты уже отправлял жалобу на этот комментарий';
  END IF;

  RETURN v_report_id;
END;
$function$;

-- Recreate the queue RPC because PostgreSQL does not permit CREATE OR REPLACE
-- to change a RETURNS TABLE row type.
DROP FUNCTION IF EXISTS public.list_match_comment_reports(text);
DROP FUNCTION IF EXISTS private.iskra_rpc_list_match_comment_reports(text);

CREATE FUNCTION private.iskra_rpc_list_match_comment_reports(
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
        WHERE l.report_id = r.id AND l.action = 'comment_removed'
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

CREATE FUNCTION public.list_match_comment_reports(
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
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_comment_reports(p_status);
$wrapper$;

-- Allow only the assigned verified operator to remove a comment image after
-- the corresponding report has been resolved by removing that comment.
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
              AND r.status = 'resolved'
              AND l.action = 'comment_removed'
              AND l.moderator_id = auth.uid()
          )
        )
      )
    );
$function$;

-- Serialize uploads for each account and cap both daily volume and retained
-- bytes. These limits include cover and comment photos, including orphaned
-- objects, so abandoned uploads cannot evade the quota.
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

  SELECT
    (count(*) FILTER (WHERE o.created_at >= now() - interval '24 hours'))::integer,
    COALESCE(sum(
      CASE
        WHEN COALESCE(o.metadata ->> 'size', '') ~ '^[0-9]+$'
          THEN (o.metadata ->> 'size')::bigint
        ELSE 0
      END
    ), 0)::bigint
  INTO v_recent_uploads, v_total_bytes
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

-- Moderation must remain available when the database owner pauses new publication.
-- Turning off publishing blocks new content; it must not block reports or cleanup.
CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_report(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL,
  p_remove_comment boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_old_status text;
  v_comment_id uuid;
  v_note text := NULLIF(btrim(p_note), '');
  v_deleted integer := 0;
  v_action text;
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
    RAISE EXCEPTION 'Решение доступно только назначенному взрослому оператору';
  END IF;
  IF p_new_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус жалобы';
  END IF;
  IF p_remove_comment AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Удаление комментария должно закрывать жалобу как решённую';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Заметка слишком длинная';
  END IF;

  SELECT r.status, r.comment_id
    INTO v_old_status, v_comment_id
  FROM public.match_comment_reports r
  WHERE r.id = p_report_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;

  IF p_remove_comment AND v_comment_id IS NOT NULL THEN
    DELETE FROM public.match_comments mc WHERE mc.id = v_comment_id;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
  END IF;

  UPDATE public.match_comment_reports
  SET status = p_new_status,
      moderator_id = me,
      moderator_note = v_note,
      resolved_at = CASE
        WHEN p_new_status IN ('resolved', 'dismissed') THEN now()
        ELSE NULL
      END
  WHERE id = p_report_id;

  v_action := CASE
    WHEN p_remove_comment AND v_deleted > 0 THEN 'comment_removed'
    WHEN p_remove_comment THEN 'comment_already_removed'
    ELSE 'status_change'
  END;

  INSERT INTO public.match_comment_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (p_report_id, me, v_action, v_old_status, p_new_status, v_note);
END;
$function$;

-- Mark media cleanup only after the assigned operator has successfully called
-- the Storage API. This leaves an explicit retry path if Storage removal fails.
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

  UPDATE public.match_comment_reports r
  SET comment_image_cleaned_at = now()
  WHERE r.id = p_report_id
    AND r.comment_image_path IS NOT NULL
    AND r.status = 'resolved'
    AND EXISTS (
      SELECT 1 FROM public.match_comment_report_logs l
      WHERE l.report_id = r.id
        AND l.action = 'comment_removed'
        AND l.moderator_id = me
    );
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Нет подтверждённой очистки фото для этой жалобы';
  END IF;

  INSERT INTO public.match_comment_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (
    p_report_id, me, 'comment_image_cleaned', 'resolved', 'resolved',
    'Фото удалено из закрытого хранилища через Storage API'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_match_comment_report_image_cleaned(
  p_report_id uuid
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_mark_match_comment_report_image_cleaned(p_report_id);
$wrapper$;

-- A verified operator can inspect the comment-report audit history in-app.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_comment_report_logs()
RETURNS TABLE (
  report_id uuid,
  match_title text,
  moderator_id uuid,
  action text,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz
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
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1 FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'История доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT l.report_id, r.match_title, l.moderator_id, l.action,
         l.previous_status, l.new_status, l.note, l.created_at
  FROM public.match_comment_report_logs l
  JOIN public.match_comment_reports r ON r.id = l.report_id
  ORDER BY l.created_at DESC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_match_comment_report_logs()
RETURNS TABLE (
  report_id uuid,
  match_title text,
  moderator_id uuid,
  action text,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_comment_report_logs();
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_delete(text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.mark_match_comment_report_image_cleaned(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_match_comment_report_image_cleaned(uuid) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comment_report_logs() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comment_report_logs() TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_comment_report_logs() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_comment_report_logs() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comment_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comment_reports(text) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_comment_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_comment_reports(text) TO authenticated;

NOTIFY pgrst, 'reload schema';
