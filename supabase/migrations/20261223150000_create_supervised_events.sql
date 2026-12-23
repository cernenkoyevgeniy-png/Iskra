-- ISKRA SPORT: supervised, moderated public sports events for the Moscow pilot.
-- Event proposals remain private until a moderator independently verifies the public
-- sports venue and the responsible adult/coach. Participant identities are never
-- exposed through the public event API; only aggregate registration counts are returned.

CREATE TABLE IF NOT EXISTS public.events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  title text NOT NULL,
  description text NOT NULL,
  sport_key text NOT NULL,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  city text NOT NULL DEFAULT 'Москва',
  organizer_name text NOT NULL,
  venue_name text NOT NULL,
  venue_area text NOT NULL,
  capacity integer NOT NULL,
  public_venue_confirmed boolean NOT NULL DEFAULT false,
  adult_supervision_confirmed boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'pending',
  moderator_note text,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT events_title_length_check CHECK (char_length(btrim(title)) BETWEEN 5 AND 100),
  CONSTRAINT events_description_length_check CHECK (char_length(btrim(description)) BETWEEN 10 AND 500),
  CONSTRAINT events_sport_key_check CHECK (sport_key ~ '^[a-z0-9_]{2,40}$'),
  CONSTRAINT events_city_check CHECK (city = 'Москва'),
  CONSTRAINT events_organizer_length_check CHECK (char_length(btrim(organizer_name)) BETWEEN 2 AND 120),
  CONSTRAINT events_venue_length_check CHECK (char_length(btrim(venue_name)) BETWEEN 2 AND 120),
  CONSTRAINT events_area_length_check CHECK (char_length(btrim(venue_area)) BETWEEN 2 AND 100),
  CONSTRAINT events_capacity_check CHECK (capacity BETWEEN 2 AND 30),
  CONSTRAINT events_time_order_check CHECK (ends_at > starts_at AND ends_at <= starts_at + interval '6 hours'),
  CONSTRAINT events_status_check CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
  CONSTRAINT events_moderator_note_length_check CHECK (moderator_note IS NULL OR char_length(moderator_note) <= 500)
);

CREATE TABLE IF NOT EXISTS public.event_registrations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'registered',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT event_registrations_status_check CHECK (status IN ('registered', 'cancelled')),
  CONSTRAINT event_registrations_unique_user UNIQUE (event_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.event_moderation_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  previous_status text NOT NULL,
  new_status text NOT NULL,
  note text,
  public_venue_verified boolean NOT NULL DEFAULT false,
  adult_supervision_verified boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Default-closed safety gate. No moderator can enable publication from the client.
-- A trusted adult operator must be assigned and verified by a database owner.
CREATE TABLE IF NOT EXISTS private.event_safety_config (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton = true),
  operator_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
  operator_verified boolean NOT NULL DEFAULT false,
  publishing_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT event_safety_config_verified_operator_check
    CHECK (NOT operator_verified OR operator_user_id IS NOT NULL),
  CONSTRAINT event_safety_config_publication_check
    CHECK (NOT publishing_enabled OR (operator_user_id IS NOT NULL AND operator_verified))
);

ALTER TABLE private.event_safety_config ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.event_safety_config FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO private.event_safety_config (
  singleton, operator_user_id, operator_verified, publishing_enabled
)
VALUES (true, NULL, false, false)
ON CONFLICT (singleton) DO NOTHING;

COMMENT ON TABLE private.event_safety_config IS
  'Private control: only the database owner may designate and verify the adult event-safety operator and enable public event publication. Client roles have no access.';

CREATE INDEX IF NOT EXISTS events_public_upcoming_idx
  ON public.events (city, starts_at)
  WHERE status = 'approved';

CREATE INDEX IF NOT EXISTS events_pending_created_idx
  ON public.events (created_at DESC)
  WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS event_registrations_count_idx
  ON public.event_registrations (event_id, status);

ALTER TABLE public.events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_moderation_logs ENABLE ROW LEVEL SECURITY;

-- No direct table reads or writes from anon/authenticated. The only client access
-- is through narrowly scoped RPCs below.
REVOKE ALL ON TABLE public.events FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.event_registrations FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.event_moderation_logs FROM PUBLIC, anon, authenticated;

GRANT USAGE ON SCHEMA private TO authenticated;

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
  IF me IS NULL THEN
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
     OR v_public_text ~ '([+]?[0-9]([[:space:]()-]?[0-9]){8,})' THEN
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

CREATE OR REPLACE FUNCTION public.create_event_submission(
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
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_create_event_submission(
    p_title, p_description, p_sport_key, p_starts_at, p_ends_at,
    p_organizer_name, p_venue_name, p_venue_area, p_capacity,
    p_public_venue_confirmed, p_adult_supervision_confirmed
  );
$wrapper$;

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
  IF me IS NULL THEN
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

CREATE OR REPLACE FUNCTION public.list_events(
  p_city text DEFAULT 'Москва',
  p_sport_key text DEFAULT NULL,
  p_limit integer DEFAULT 40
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
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_events(p_city, p_sport_key, p_limit);
$wrapper$;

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
  IF me IS NULL THEN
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

CREATE OR REPLACE FUNCTION public.list_my_event_submissions()
RETURNS TABLE (
  id uuid,
  title text,
  status text,
  starts_at timestamptz,
  ends_at timestamptz,
  moderator_note text,
  created_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_my_event_submissions();
$wrapper$;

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
  IF me IS NULL THEN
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

CREATE OR REPLACE FUNCTION public.join_event(p_event_id uuid)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_join_event(p_event_id);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_leave_event(p_event_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  UPDATE public.event_registrations er
  SET status = 'cancelled', updated_at = now()
  WHERE er.event_id = p_event_id
    AND er.user_id = me
    AND er.status = 'registered';
END;
$function$;

CREATE OR REPLACE FUNCTION public.leave_event(p_event_id uuid)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_leave_event(p_event_id);
$wrapper$;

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
  created_by_nickname text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN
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
    RAISE EXCEPTION 'Очередь доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT
    e.id, e.title, e.description, e.sport_key, e.starts_at, e.ends_at,
    e.organizer_name, e.venue_name, e.venue_area, e.capacity, e.created_at,
    p.nickname
  FROM public.events e
  LEFT JOIN public.profiles p ON p.id = e.created_by
  WHERE e.status = 'pending'
  ORDER BY e.created_at ASC
  LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_pending_events()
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
  created_by_nickname text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_pending_events();
$wrapper$;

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
  IF me IS NULL THEN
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

CREATE OR REPLACE FUNCTION public.review_event(
  p_event_id uuid,
  p_decision text,
  p_note text DEFAULT NULL,
  p_public_venue_verified boolean DEFAULT false,
  p_adult_supervision_verified boolean DEFAULT false
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_review_event(
    p_event_id, p_decision, p_note,
    p_public_venue_verified, p_adult_supervision_verified
  );
$wrapper$;

-- Explicit function grants: authenticated users can call public wrappers;
-- privileged implementations are callable only from authenticated sessions.
REVOKE ALL ON FUNCTION private.iskra_rpc_create_event_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_create_event_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.create_event_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_event_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_events(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_events(text,text,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_events(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_events(text,text,integer) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_event_submissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_event_submissions() TO authenticated;
REVOKE ALL ON FUNCTION public.list_my_event_submissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_event_submissions() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_join_event(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_join_event(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.join_event(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.join_event(uuid) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_leave_event(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_leave_event(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.leave_event(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_event(uuid) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_pending_events() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_pending_events() TO authenticated;
REVOKE ALL ON FUNCTION public.list_pending_events() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_pending_events() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_review_event(uuid,text,text,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_event(uuid,text,text,boolean,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.review_event(uuid,text,text,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_event(uuid,text,text,boolean,boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';