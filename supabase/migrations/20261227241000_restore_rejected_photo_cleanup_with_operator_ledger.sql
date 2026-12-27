-- ISKRA 02741000: retain rejected-photo cleanup queue while using the
-- current owner-controlled safety assignment and live-session authorization.
-- This restores the later 24250000 cleanup semantics after the legacy guard
-- consolidation, without reopening the old moderator-claim-only path.
BEGIN;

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

  IF p_decision = 'rejected' THEN
    INSERT INTO private.iskra_rejected_match_image_cleanup (
      image_path, comment_id, requested_by
    )
    VALUES (v_image_path, p_comment_id, me)
    ON CONFLICT (image_path) DO NOTHING;
  END IF;

  UPDATE public.match_comments
  SET image_status = p_decision,
      image_reviewed_by = me,
      image_reviewed_at = now(),
      image_moderator_note = v_note,
      image_path = CASE WHEN p_decision = 'rejected' THEN NULL ELSE image_path END
  WHERE id = p_comment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_rejected_match_image_cleanup()
RETURNS TABLE (
  image_path text,
  comment_id uuid,
  requested_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Очередь очистки доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT q.image_path, q.comment_id, q.requested_at
  FROM private.iskra_rejected_match_image_cleanup q
  WHERE q.cleaned_at IS NULL
  ORDER BY q.requested_at ASC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_rejected_match_image_cleaned(
  p_image_path text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Отметить очистку может только назначенный взрослый оператор';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'match-media'
      AND o.name = p_image_path
  ) THEN
    RAISE EXCEPTION 'Файл всё ещё присутствует в Storage; очистка не подтверждена';
  END IF;

  UPDATE private.iskra_rejected_match_image_cleanup q
  SET cleaned_by = me,
      cleaned_at = now()
  WHERE q.image_path = p_image_path
    AND q.cleaned_at IS NULL;

  IF NOT FOUND AND NOT EXISTS (
    SELECT 1
    FROM private.iskra_rejected_match_image_cleanup q
    WHERE q.image_path = p_image_path
      AND q.cleaned_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Файл не найден в очереди очистки';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_match_comment_images()
RETURNS TABLE (
  comment_id uuid,
  match_id uuid,
  match_title text,
  author_nickname text,
  body text,
  image_path text,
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
    RAISE EXCEPTION 'Доступ только для активных модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Очередь фото доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT mc.id, e.id, e.title, p.nickname, mc.body, mc.image_path, mc.created_at
  FROM public.match_comments mc
  JOIN public.events e ON e.id = mc.event_id
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.image_status = 'pending'
    AND mc.image_path IS NOT NULL
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
  ORDER BY mc.created_at ASC
  LIMIT 50;
END;
$function$;

NOTIFY pgrst, 'reload schema';
COMMIT;
