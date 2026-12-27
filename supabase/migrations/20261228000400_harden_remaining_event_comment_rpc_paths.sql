-- ISKRA 02743000: replace the remaining legacy moderator-claim
-- checks on event/comment moderation and hidden comment-image paths.
-- Every staff-only branch now requires the live owner-controlled assignment.
BEGIN;

CREATE OR REPLACE FUNCTION private.iskra_rpc_delete_match_comment(p_comment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_author_id uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT mc.author_id
    INTO v_author_id
  FROM public.match_comments mc
  WHERE mc.id = p_comment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Комментарий не найден или нет прав на удаление';
  END IF;

  IF v_author_id <> me AND NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Удалить чужой комментарий может только действующий взрослый оператор';
  END IF;

  DELETE FROM public.match_comments
  WHERE id = p_comment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_comments(
  p_match_id uuid,
  p_limit integer,
  p_before_created_at timestamptz,
  p_before_id uuid
)
RETURNS TABLE (
  id uuid,
  body text,
  created_at timestamptz,
  author_nickname text,
  is_mine boolean,
  image_path text,
  image_status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 50);
  v_is_verified_operator boolean;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF (p_before_created_at IS NULL) <> (p_before_id IS NULL) THEN
    RAISE EXCEPTION 'Некорректный курсор комментариев';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.events e
    WHERE e.id = p_match_id
      AND e.event_type = 'match'
      AND e.status = 'approved'
      AND e.city = 'Москва'
  ) THEN
    RAISE EXCEPTION 'Матч недоступен';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    JOIN public.events e ON e.id = p_match_id
    WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
       OR (b.blocker_id = e.created_by AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Комментарии недоступны из-за настроек блокировки';
  END IF;

  v_is_verified_operator := private.is_verified_safety_operator();

  RETURN QUERY
  SELECT
    mc.id,
    mc.body,
    mc.created_at,
    p.nickname,
    (mc.author_id = me),
    CASE
      WHEN mc.image_status = 'approved'
        OR mc.author_id = me
        OR v_is_verified_operator
      THEN mc.image_path
      ELSE NULL
    END,
    mc.image_status
  FROM public.match_comments mc
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.event_id = p_match_id
    AND (
      p_before_created_at IS NULL
      OR (mc.created_at, mc.id) < (p_before_created_at, p_before_id)
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = mc.author_id)
         OR (b.blocker_id = mc.author_id AND b.blocked_id = me)
    )
  ORDER BY mc.created_at DESC, mc.id DESC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_events()
RETURNS TABLE (
  id uuid,
  title text,
  description text,
  sport_key text,
  starts_at timestamptz,
  ends_at timestamptz,
  organizer_name text,
  venue_name text,
  venue_area text,
  capacity integer,
  created_at timestamptz,
  created_by_nickname text,
  image_path text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для назначенного взрослого оператора';
  END IF;

  RETURN QUERY
  SELECT
    e.id,
    e.title,
    e.description,
    e.sport_key,
    e.starts_at,
    e.ends_at,
    e.organizer_name,
    e.venue_name,
    e.venue_area,
    e.capacity,
    e.created_at,
    p.nickname,
    e.image_path
  FROM public.events e
  LEFT JOIN public.profiles p ON p.id = e.created_by
  WHERE e.status = 'pending'
  ORDER BY e.created_at ASC
  LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_event(
  p_event_id uuid,
  p_decision text,
  p_note text,
  p_public_venue_verified boolean,
  p_adult_supervision_verified boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_old_status text;
  v_starts_at timestamptz;
  v_created_by uuid;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для назначенного взрослого оператора';
  END IF;

  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Недопустимое решение';
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 500 THEN
    RAISE EXCEPTION 'Комментарий не должен превышать 500 символов';
  END IF;
  IF p_decision = 'rejected' AND char_length(COALESCE(v_note, '')) < 4 THEN
    RAISE EXCEPTION 'Укажи причину отклонения';
  END IF;
  IF p_decision = 'approved'
     AND (
       p_public_venue_verified IS DISTINCT FROM true
       OR p_adult_supervision_verified IS DISTINCT FROM true
     ) THEN
    RAISE EXCEPTION 'Перед одобрением проверь площадку и ответственного взрослого';
  END IF;
  IF p_decision = 'approved' AND NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Публикация отключена до назначения взрослого оператора администратором базы';
  END IF;

  SELECT e.status, e.starts_at, e.created_by
    INTO v_old_status, v_starts_at, v_created_by
  FROM public.events e
  WHERE e.id = p_event_id
  FOR UPDATE;

  IF NOT FOUND OR v_old_status <> 'pending' THEN
    RAISE EXCEPTION 'Заявка не найдена или уже рассмотрена';
  END IF;
  IF v_created_by = me THEN
    RAISE EXCEPTION 'Нельзя одобрить собственную заявку';
  END IF;
  IF p_decision = 'approved' AND v_starts_at <= now() + interval '12 hours' THEN
    RAISE EXCEPTION 'Слишком мало времени для безопасной проверки мероприятия';
  END IF;

  UPDATE public.events
  SET status = p_decision,
      moderator_note = v_note,
      reviewed_by = me,
      reviewed_at = now(),
      updated_at = now()
  WHERE id = p_event_id;

  INSERT INTO public.event_moderation_logs (
    event_id,
    moderator_id,
    previous_status,
    new_status,
    note,
    public_venue_verified,
    adult_supervision_verified
  )
  VALUES (
    p_event_id,
    me,
    v_old_status,
    p_decision,
    v_note,
    COALESCE(p_public_venue_verified, false),
    COALESCE(p_adult_supervision_verified, false)
  );
END;
$function$;

COMMENT ON FUNCTION private.iskra_rpc_delete_match_comment(uuid) IS
  'An account can delete its own comment; deleting another account comment requires a live owner-controlled Safety Operator appointment.';
COMMENT ON FUNCTION private.iskra_rpc_list_match_comments(uuid, integer, timestamptz, uuid) IS
  'Unapproved image paths are returned only to the comment author or a currently appointed Safety Operator.';
COMMENT ON FUNCTION private.iskra_rpc_list_pending_events() IS
  'Pending event moderation queue requires a live owner-controlled Safety Operator appointment.';
COMMENT ON FUNCTION private.iskra_rpc_review_event(uuid, text, text, boolean, boolean) IS
  'Event moderation decisions require a live owner-controlled Safety Operator appointment.';

NOTIFY pgrst, 'reload schema';
COMMIT;
