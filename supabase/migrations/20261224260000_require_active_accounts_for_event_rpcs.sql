-- Ensure every event and match RPC rejects inactive accounts server-side.
-- Session tokens can outlive an account's active state; auth.uid() alone is not
-- sufficient authorization for writes, registrations, review queues or reports.

CREATE OR REPLACE FUNCTION private.iskra_rpc_create_event_submission(
  p_title text,
  p_description text,
  p_sport_key text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_organizer_name text,
  p_venue_name text,
  p_venue_area text,
  p_capacity integer,
  p_public_venue_confirmed boolean,
  p_adult_supervision_confirmed boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_id uuid;
  v_count integer;
  v_title text := btrim(COALESCE(p_title, ''));
  v_description text := btrim(COALESCE(p_description, ''));
  v_sport_key text := lower(btrim(COALESCE(p_sport_key, '')));
  v_organizer text := btrim(COALESCE(p_organizer_name, ''));
  v_venue text := btrim(COALESCE(p_venue_name, ''));
  v_area text := btrim(COALESCE(p_venue_area, ''));
  v_public_text text;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF char_length(v_title) NOT BETWEEN 5 AND 100
     OR char_length(v_description) NOT BETWEEN 10 AND 500 THEN
    RAISE EXCEPTION 'Проверь название и описание мероприятия';
  END IF;
  IF v_sport_key !~ '^[a-z0-9_]{2,40}$' THEN
    RAISE EXCEPTION 'Выбери корректный вид спорта';
  END IF;
  IF p_starts_at IS NULL OR p_ends_at IS NULL
     OR p_starts_at < now() + interval '12 hours'
     OR p_starts_at > now() + interval '90 days'
     OR p_ends_at <= p_starts_at
     OR p_ends_at > p_starts_at + interval '6 hours' THEN
    RAISE EXCEPTION 'Проверь дату и длительность мероприятия';
  END IF;
  IF char_length(v_organizer) NOT BETWEEN 2 AND 120
     OR char_length(v_venue) NOT BETWEEN 2 AND 120
     OR char_length(v_area) NOT BETWEEN 2 AND 100 THEN
    RAISE EXCEPTION 'Укажи спортивную секцию, публичную площадку и район';
  END IF;
  v_public_text := concat_ws(' ', v_title, v_description, v_organizer, v_venue, v_area);
  IF v_public_text ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com|@|улиц[[:alpha:]]*|проспект|пр-т|переулок|бульвар|шоссе|набережная|подъезд|корпус|(^|[[:space:],])ул[.]?[[:space:]]|(^|[[:space:],])д[.]?[[:space:]])'
     OR v_public_text ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Не добавляй точный адрес, телефон или личные контакты в публичные поля';
  END IF;
  IF p_capacity IS NULL OR p_capacity NOT BETWEEN 2 AND 30 THEN
    RAISE EXCEPTION 'Лимит мест должен быть от 2 до 30';
  END IF;
  IF p_public_venue_confirmed IS DISTINCT FROM true
     OR p_adult_supervision_confirmed IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Нужны публичная спортивная площадка и присмотр ответственного взрослого';
  END IF;

  -- Server-enforced proposal limit: no more than three submissions per account per day.
  PERFORM pg_advisory_xact_lock(hashtextextended(me::text || ':event_submission', 0));
  SELECT count(*)::integer INTO v_count
  FROM public.events e
  WHERE e.created_by = me
    AND e.created_at >= now() - interval '24 hours';
  IF v_count >= 3 THEN
    RAISE EXCEPTION 'Лимит заявок исчерпан. Попробуй завтра';
  END IF;

  INSERT INTO public.events (
    created_by, title, description, sport_key, starts_at, ends_at, city,
    organizer_name, venue_name, venue_area, capacity,
    public_venue_confirmed, adult_supervision_confirmed, status
  )
  VALUES (
    me, v_title, v_description, v_sport_key, p_starts_at, p_ends_at, 'Москва',
    v_organizer, v_venue, v_area, p_capacity,
    true, true, 'pending'
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_events(
  p_city text,
  p_sport_key text,
  p_limit integer
)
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
  registered_count integer,
  is_registered boolean,
  city text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_city text := COALESCE(NULLIF(btrim(p_city), ''), 'Москва');
  v_sport_key text := NULLIF(lower(btrim(p_sport_key)), '');
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 50);
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF lower(v_city) <> lower('Москва') THEN
    RAISE EXCEPTION 'Пока доступен только запуск в Москве';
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
  IF v_sport_key IS NOT NULL AND v_sport_key !~ '^[a-z0-9_]{2,40}$' THEN
    RAISE EXCEPTION 'Некорректный фильтр вида спорта';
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
    (
      SELECT count(*)::integer
      FROM public.event_registrations er
      WHERE er.event_id = e.id AND er.status = 'registered'
    ) AS registered_count,
    EXISTS (
      SELECT 1
      FROM public.event_registrations mine
      WHERE mine.event_id = e.id
        AND mine.user_id = me
        AND mine.status = 'registered'
    ) AS is_registered,
    e.city
  FROM public.events e
  WHERE e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now()
    AND (v_sport_key IS NULL OR e.sport_key = v_sport_key)
  ORDER BY e.starts_at ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_event_submissions()
RETURNS TABLE (
  id uuid,
  title text,
  status text,
  starts_at timestamptz,
  ends_at timestamptz,
  moderator_note text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT e.id, e.title, e.status, e.starts_at, e.ends_at, e.moderator_note, e.created_at
  FROM public.events e
  WHERE e.created_by = me
  ORDER BY e.created_at DESC
  LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_join_event(p_event_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_event public.events%ROWTYPE;
  v_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Запись на мероприятия пока отключена: взрослый оператор не назначен';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_event_id::text, 0));
  SELECT * INTO v_event
  FROM public.events e
  WHERE e.id = p_event_id
  FOR UPDATE;

  IF NOT FOUND OR v_event.status <> 'approved' OR v_event.starts_at <= now() THEN
    RAISE EXCEPTION 'Мероприятие недоступно для записи';
  END IF;
  IF v_event.created_by = me THEN
    RAISE EXCEPTION 'Организатор не может записаться как участник';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_event.created_by)
       OR (b.blocker_id = v_event.created_by AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Запись недоступна из-за настроек блокировки';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.event_registrations er
    WHERE er.event_id = p_event_id
      AND er.user_id = me
      AND er.status = 'registered'
  ) THEN
    RETURN;
  END IF;

  SELECT count(*)::integer INTO v_count
  FROM public.event_registrations er
  WHERE er.event_id = p_event_id AND er.status = 'registered';
  IF v_count >= v_event.capacity THEN
    RAISE EXCEPTION 'Свободных мест больше нет';
  END IF;

  INSERT INTO public.event_registrations (event_id, user_id, status)
  VALUES (p_event_id, me, 'registered')
  ON CONFLICT (event_id, user_id)
  DO UPDATE SET status = 'registered', updated_at = now();
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_leave_event(p_event_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  UPDATE public.event_registrations er
  SET status = 'cancelled', updated_at = now()
  WHERE er.event_id = p_event_id
    AND er.user_id = me
    AND er.status = 'registered';
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_events()
RETURNS TABLE (
  id uuid, title text, description text, sport_key text, starts_at timestamptz,
  ends_at timestamptz, organizer_name text, venue_name text, venue_area text,
  capacity integer, created_at timestamptz, created_by_nickname text, image_path text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id = me AND c.operator_verified = true
  ) THEN RAISE EXCEPTION 'Очередь доступна только назначенному взрослому оператору'; END IF;

  RETURN QUERY
  SELECT e.id, e.title, e.description, e.sport_key, e.starts_at, e.ends_at,
    e.organizer_name, e.venue_name, e.venue_area, e.capacity, e.created_at,
    p.nickname, e.image_path
  FROM public.events e
  LEFT JOIN public.profiles p ON p.id = e.created_by
  WHERE e.status = 'pending'
  ORDER BY e.created_at ASC LIMIT 50;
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
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Решение доступно только назначенному взрослому оператору';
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
     AND (p_public_venue_verified IS DISTINCT FROM true
       OR p_adult_supervision_verified IS DISTINCT FROM true) THEN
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
    event_id, moderator_id, previous_status, new_status, note,
    public_venue_verified, adult_supervision_verified
  )
  VALUES (
    p_event_id, me, v_old_status, p_decision, v_note,
    COALESCE(p_public_venue_verified, false),
    COALESCE(p_adult_supervision_verified, false)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_create_match_submission(
  p_title text,
  p_description text,
  p_sport_key text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_organizer_name text,
  p_venue_name text,
  p_venue_area text,
  p_capacity integer,
  p_public_venue_confirmed boolean,
  p_adult_supervision_confirmed boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_id uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  v_id := private.iskra_rpc_create_event_submission(
    p_title, p_description, p_sport_key, p_starts_at, p_ends_at,
    p_organizer_name, p_venue_name, p_venue_area, p_capacity,
    p_public_venue_confirmed, p_adult_supervision_confirmed
  );

  UPDATE public.events
  SET event_type = 'match', updated_at = now()
  WHERE id = v_id AND created_by = me AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Не удалось создать заявку на матч';
  END IF;

  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_match_submissions()
RETURNS TABLE (
  id uuid, title text, status text, starts_at timestamptz, ends_at timestamptz,
  moderator_note text, created_at timestamptz, image_path text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  RETURN QUERY
  SELECT e.id, e.title, e.status, e.starts_at, e.ends_at, e.moderator_note, e.created_at, e.image_path
  FROM public.events e
  WHERE e.created_by = me AND e.event_type = 'match'
  ORDER BY e.created_at DESC LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_attach_match_cover_image(p_match_id uuid, p_image_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF p_image_path !~ ('^' || me::text || '/' || p_match_id::text || '/cover/[0-9a-fA-F-]{36}[.]jpg$') THEN
    RAISE EXCEPTION 'Недопустимый путь изображения';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.events e
    WHERE e.id = p_match_id
      AND e.event_type = 'match'
      AND e.created_by = me
      AND e.status = 'pending'
  ) THEN
    RAISE EXCEPTION 'Матч не найден или уже опубликован';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM storage.objects o
    WHERE o.bucket_id = 'match-media' AND o.name = p_image_path
      AND o.owner_id = me::text
      AND o.metadata->>'mimetype' = 'image/jpeg'
      AND COALESCE((o.metadata->>'size')::bigint, 0) BETWEEN 1 AND 2097152
  ) THEN
    RAISE EXCEPTION 'Сначала загрузи корректное изображение';
  END IF;
  UPDATE public.events
  SET image_path = p_image_path, updated_at = now()
  WHERE id = p_match_id AND created_by = me AND status = 'pending';
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_add_match_comment_with_image(
  p_match_id uuid, p_body text, p_image_path text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_body text := btrim(COALESCE(p_body, ''));
  v_comment_id uuid;
  v_count integer;
  v_created_by uuid;
  v_photo_status text := CASE WHEN p_image_path IS NULL THEN NULL ELSE 'pending' END;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF char_length(v_body) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'Комментарий должен содержать от 1 до 500 символов';
  END IF;
  IF v_body ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com|@|[[:alnum:]._%+-]+@[[:alnum:].-]+[.][[:alpha:]]{2,}|улиц[[:alpha:]]*|проспект|пр-т|переулок|бульвар|шоссе|набережная|подъезд|корпус|(^|[[:space:],])ул[.]?[[:space:]]|(^|[[:space:],])д[.]?[[:space:]])'
     OR v_body ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Не публикуй адреса, номера телефонов, ссылки или личные контакты в комментариях';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true AND c.publishing_enabled = true
  ) THEN RAISE EXCEPTION 'Комментарии отключены до назначения взрослого оператора'; END IF;

  SELECT e.created_by INTO v_created_by
  FROM public.events e
  WHERE e.id = p_match_id AND e.event_type = 'match'
    AND e.status = 'approved' AND e.city = 'Москва';
  IF NOT FOUND THEN RAISE EXCEPTION 'Матч недоступен для комментариев'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_created_by)
       OR (b.blocker_id = v_created_by AND b.blocked_id = me)
  ) THEN RAISE EXCEPTION 'Нельзя комментировать матч из-за настроек блокировки'; END IF;

  IF p_image_path IS NOT NULL THEN
    IF p_image_path !~ ('^' || me::text || '/' || p_match_id::text || '/comments/[0-9a-fA-F-]{36}[.]jpg$')
       OR NOT EXISTS (
         SELECT 1 FROM storage.objects o
         WHERE o.bucket_id = 'match-media' AND o.name = p_image_path
           AND o.owner_id = me::text
           AND o.metadata->>'mimetype' = 'image/jpeg'
           AND COALESCE((o.metadata->>'size')::bigint, 0) BETWEEN 1 AND 2097152
       ) THEN
      RAISE EXCEPTION 'Не удалось проверить прикреплённое фото';
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(me::text || ':match_comments', 0));
  SELECT count(*)::integer INTO v_count
  FROM public.match_comments mc
  WHERE mc.author_id = me AND mc.created_at >= now() - interval '15 minutes';
  IF v_count >= 8 THEN RAISE EXCEPTION 'Слишком много комментариев. Попробуй позже'; END IF;

  INSERT INTO public.match_comments (event_id, author_id, body, image_path, image_status)
  VALUES (p_match_id, me, v_body, p_image_path, v_photo_status)
  RETURNING id INTO v_comment_id;
  RETURN v_comment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_count_new_reports()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_user_reports bigint;
  v_comment_reports bigint := 0;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;

  SELECT count(*) INTO v_user_reports
  FROM public.reports r
  WHERE r.status IN ('new', 'open');

  IF EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    SELECT count(*) INTO v_comment_reports
    FROM public.match_comment_reports r
    WHERE r.status = 'new';
  END IF;

  RETURN v_user_reports + v_comment_reports;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_new_reports() TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
