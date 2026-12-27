-- ISKRA 02740000: bind legacy staff-only moderation routes to the live
-- Auth session and owner-controlled active safety assignment predicate.
BEGIN;
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_match_comment_images()
RETURNS TABLE (
  comment_id uuid, match_id uuid, match_title text, author_nickname text,
  body text, image_path text, created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN RAISE EXCEPTION 'Очередь фото доступна только назначенному взрослому оператору'; END IF;

  RETURN QUERY
  SELECT mc.id, e.id, e.title, p.nickname, mc.body, mc.image_path, mc.created_at
  FROM public.match_comments mc
  JOIN public.events e ON e.id = mc.event_id
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.image_status = 'pending' AND mc.image_path IS NOT NULL
    AND e.event_type = 'match' AND e.status = 'approved'
  ORDER BY mc.created_at ASC LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_image(
  p_comment_id uuid,
  p_decision text,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_image_path text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Недопустимое решение';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Комментарий слишком длинный';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Модерация фото доступна только назначенному взрослому оператору';
  END IF;

  SELECT mc.image_path
    INTO v_image_path
  FROM public.match_comments mc
  WHERE mc.id = p_comment_id
    AND mc.image_status = 'pending'
  FOR UPDATE;
  IF NOT FOUND OR v_image_path IS NULL THEN
    RAISE EXCEPTION 'Фото не найдено или уже рассмотрено';
  END IF;

  INSERT INTO public.match_comment_image_moderation_logs (
    comment_id, moderator_id, decision, note, image_path
  )
  VALUES (p_comment_id, me, p_decision, v_note, v_image_path);

  UPDATE public.match_comments
  SET image_status = p_decision,
      image_reviewed_by = me,
      image_reviewed_at = now(),
      image_moderator_note = v_note,
      image_path = CASE WHEN p_decision = 'rejected' THEN NULL ELSE image_path END
  WHERE id = p_comment_id;
END;
$function$;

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
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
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
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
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
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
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
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  report_id uuid,
  match_id uuid,
  match_title text,
  organizer_name text,
  reporter_nickname text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text,
  match_status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Очередь жалоб на матчи доступна только назначенному взрослому оператору';
  END IF;
  IF p_status IS NOT NULL
     AND p_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый фильтр статуса';
  END IF;

  RETURN QUERY
  SELECT
    r.id, r.match_id, r.match_title, r.organizer_name,
    r.reporter_nickname, r.reason, r.details, r.status,
    r.created_at, r.moderator_note, e.status
  FROM public.match_reports r
  LEFT JOIN public.events e ON e.id = r.match_id
  WHERE p_status IS NULL OR r.status = p_status
  ORDER BY r.created_at ASC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_report(
  p_report_id uuid,
  p_new_status text,
  p_note text,
  p_unpublish_match boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_match_id uuid;
  v_old_status text;
  v_note text := NULLIF(btrim(p_note), '');
  v_action text := 'status_change';
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Рассматривать жалобы на матчи может только назначенный взрослый оператор';
  END IF;
  IF p_new_status NOT IN ('reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимое решение';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Заметка слишком длинная';
  END IF;
  IF p_unpublish_match IS TRUE AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Чтобы снять матч с публикации, сначала закрой жалобу решением';
  END IF;

  SELECT r.match_id, r.status
    INTO v_match_id, v_old_status
  FROM public.match_reports r
  WHERE r.id = p_report_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;

  IF p_unpublish_match THEN
    IF v_match_id IS NULL THEN
      RAISE EXCEPTION 'Исходный матч уже недоступен';
    END IF;
    PERFORM private.iskra_cancel_published_match_and_notify(
      v_match_id,
      me,
      'Матч снят с публикации после проверки жалобы.'
    );
    v_action := 'match_unpublished';
  END IF;

  UPDATE public.match_reports
  SET status = p_new_status,
      moderator_id = me,
      moderator_note = v_note,
      resolved_at = CASE WHEN p_new_status IN ('resolved', 'dismissed') THEN now() ELSE NULL END
  WHERE id = p_report_id;

  INSERT INTO public.match_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (
    p_report_id, me, v_action, v_old_status, p_new_status, v_note
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_report_logs()
RETURNS TABLE (
  report_id uuid,
  moderator_id uuid,
  action text,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz,
  match_title text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'История жалоб на матчи доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT l.report_id, l.moderator_id, l.action,
         l.previous_status, l.new_status, l.note, l.created_at,
         r.match_title
  FROM public.match_report_logs l
  JOIN public.match_reports r ON r.id = l.report_id
  ORDER BY l.created_at DESC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_message_reports(p_status text DEFAULT NULL)
RETURNS TABLE (
  report_id uuid,
  message_type text,
  message_id uuid,
  group_id uuid,
  author_nickname text,
  message_body text,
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
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Очередь сообщений доступна только назначенному взрослому оператору';
  END IF;

  IF p_status IS NOT NULL
     AND p_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус жалобы';
  END IF;

  RETURN QUERY
  SELECT
    r.id,
    r.message_type,
    r.message_id,
    r.group_id,
    r.author_nickname,
    r.message_body_snapshot,
    r.reason,
    r.details,
    r.status,
    r.created_at,
    r.moderator_note
  FROM public.message_reports r
  WHERE p_status IS NULL OR r.status = p_status
  ORDER BY r.created_at DESC
  LIMIT 200;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_message_report(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL,
  p_remove_message boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_type text;
  v_message_id uuid;
  v_status text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Решение может принять только назначенный взрослый оператор';
  END IF;

  IF p_new_status NOT IN ('reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус жалобы';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Заметка слишком длинная';
  END IF;
  IF p_remove_message AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Удалить сообщение можно только при решении жалобы';
  END IF;

  SELECT r.message_type, r.message_id, r.status
    INTO v_type, v_message_id, v_status
  FROM public.message_reports r
  WHERE r.id = p_report_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;
  IF v_status = 'dismissed' THEN
    RAISE EXCEPTION 'Отклонённая жалоба закрыта';
  END IF;

  IF p_remove_message THEN
    IF v_type = 'direct' THEN
      DELETE FROM public.direct_messages WHERE id = v_message_id;
    ELSE
      DELETE FROM public.group_messages WHERE id = v_message_id;
    END IF;
  END IF;

  UPDATE public.message_reports
  SET status = p_new_status,
      moderator_note = v_note,
      moderator_id = me,
      reviewed_at = now()
  WHERE id = p_report_id;
END;
$function$;
NOTIFY pgrst, 'reload schema';
COMMIT;
