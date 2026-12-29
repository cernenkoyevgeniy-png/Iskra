-- ISKRA SPORT: Moscow match board with moderated comments.
-- New match proposals reuse the existing supervised-event pipeline. Public
-- discovery, registration and comments remain closed until the database owner
-- verifies an adult safety operator and enables publication.

ALTER TABLE public.events
  ADD COLUMN IF NOT EXISTS event_type text NOT NULL DEFAULT 'event';

ALTER TABLE public.events
  DROP CONSTRAINT IF EXISTS events_event_type_check;
ALTER TABLE public.events
  ADD CONSTRAINT events_event_type_check
  CHECK (event_type IN ('event', 'match'));

CREATE INDEX IF NOT EXISTS events_public_matches_idx
  ON public.events (city, starts_at)
  WHERE status = 'approved' AND event_type = 'match';

CREATE TABLE IF NOT EXISTS public.match_comments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  body text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_comments_body_length_check
    CHECK (char_length(btrim(body)) BETWEEN 1 AND 500)
);

CREATE INDEX IF NOT EXISTS match_comments_event_created_idx
  ON public.match_comments (event_id, created_at ASC);

CREATE INDEX IF NOT EXISTS match_comments_author_created_idx
  ON public.match_comments (author_id, created_at DESC);

ALTER TABLE public.match_comments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_comments FROM PUBLIC, anon, authenticated;

-- Existing sports events keep using the events board; match proposals use a
-- dedicated type but the same trusted validation and pending-review process.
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
  IF me IS NULL THEN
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

CREATE OR REPLACE FUNCTION public.create_match_submission(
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
  SELECT private.iskra_rpc_create_match_submission(
    p_title, p_description, p_sport_key, p_starts_at, p_ends_at,
    p_organizer_name, p_venue_name, p_venue_area, p_capacity,
    p_public_venue_confirmed, p_adult_supervision_confirmed
  );
$wrapper$;

-- Keep the existing events screen free of match cards.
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
    AND e.event_type = 'event'
    AND e.city = 'Москва'
    AND e.starts_at > now()
    AND (v_sport_key IS NULL OR e.sport_key = v_sport_key)
  ORDER BY e.starts_at ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_matches(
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
  city text,
  comment_count integer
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
      SELECT 1 FROM public.event_registrations mine
      WHERE mine.event_id = e.id
        AND mine.user_id = me
        AND mine.status = 'registered'
    ) AS is_registered,
    e.city,
    (
      SELECT count(*)::integer
      FROM public.match_comments mc
      WHERE mc.event_id = e.id
    ) AS comment_count
  FROM public.events e
  WHERE e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now()
    AND (v_sport_key IS NULL OR e.sport_key = v_sport_key)
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
         OR (b.blocker_id = e.created_by AND b.blocked_id = me)
    )
  ORDER BY e.starts_at ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_matches(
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
  city text,
  comment_count integer
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_matches(p_city, p_sport_key, p_limit);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_match_submissions()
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
    AND e.event_type = 'match'
  ORDER BY e.created_at DESC
  LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_match_submissions()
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
  SELECT * FROM private.iskra_rpc_list_my_match_submissions();
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_comments(
  p_match_id uuid,
  p_limit integer
)
RETURNS TABLE (
  id uuid,
  body text,
  created_at timestamptz,
  author_nickname text,
  is_mine boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 50);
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
    RETURN;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.events e
    WHERE e.id = p_match_id
      AND e.event_type = 'match'
      AND e.status = 'approved'
      AND e.city = 'Москва'
  ) THEN
    RAISE EXCEPTION 'Матч недоступен';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b
    JOIN public.events e ON e.id = p_match_id
    WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
       OR (b.blocker_id = e.created_by AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Комментарии недоступны из-за настроек блокировки';
  END IF;

  RETURN QUERY
  SELECT mc.id, mc.body, mc.created_at, p.nickname, (mc.author_id = me)
  FROM public.match_comments mc
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.event_id = p_match_id
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = mc.author_id)
         OR (b.blocker_id = mc.author_id AND b.blocked_id = me)
    )
  ORDER BY mc.created_at ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_match_comments(
  p_match_id uuid,
  p_limit integer DEFAULT 40
)
RETURNS TABLE (
  id uuid,
  body text,
  created_at timestamptz,
  author_nickname text,
  is_mine boolean
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_comments(p_match_id, p_limit);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_add_match_comment(
  p_match_id uuid,
  p_body text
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
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF char_length(v_body) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'Комментарий должен содержать от 1 до 500 символов';
  END IF;
  IF v_body ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com|@|[[:alnum:]._%+-]+@[[:alnum:].-]+[.][[:alpha:]]{2,}|улиц[[:alpha:]]*|проспект|пр-т|переулок|бульвар|шоссе|набережная|подъезд|корпус|(^|[[:space:],])ул[.]?[[:space:]]|(^|[[:space:],])д[.]?[[:space:]])'
     OR v_body ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Не публикуй адреса, номера телефонов, ссылки или личные контакты в комментариях';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Комментарии отключены до назначения взрослого оператора';
  END IF;

  SELECT e.created_by INTO v_created_by
  FROM public.events e
  WHERE e.id = p_match_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Матч недоступен для комментариев';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_created_by)
       OR (b.blocker_id = v_created_by AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Нельзя комментировать матч из-за настроек блокировки';
  END IF;

  -- Protect the comment endpoint against flooding: 8 comments per account per 15 min.
  PERFORM pg_advisory_xact_lock(hashtextextended(me::text || ':match_comments', 0));
  SELECT count(*)::integer INTO v_count
  FROM public.match_comments mc
  WHERE mc.author_id = me
    AND mc.created_at >= now() - interval '15 minutes';
  IF v_count >= 8 THEN
    RAISE EXCEPTION 'Слишком много комментариев. Попробуй позже';
  END IF;

  INSERT INTO public.match_comments (event_id, author_id, body)
  VALUES (p_match_id, me, v_body)
  RETURNING id INTO v_comment_id;

  RETURN v_comment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.add_match_comment(
  p_match_id uuid,
  p_body text
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_add_match_comment(p_match_id, p_body);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_delete_match_comment(p_comment_id uuid)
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
  DELETE FROM public.match_comments mc
  WHERE mc.id = p_comment_id
    AND (
      mc.author_id = me
      OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
    );
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Комментарий не найден или нет прав на удаление';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.delete_match_comment(p_comment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
BEGIN
  PERFORM private.iskra_rpc_delete_match_comment(p_comment_id);
END;
$wrapper$;

-- Only authenticated users can call the narrow public RPC wrappers.
REVOKE ALL ON FUNCTION private.iskra_rpc_create_match_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_create_match_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.create_match_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_match_submission(text,text,text,timestamptz,timestamptz,text,text,text,integer,boolean,boolean) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_matches(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_matches(text,text,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_matches(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_matches(text,text,integer) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_match_submissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_match_submissions() TO authenticated;
REVOKE ALL ON FUNCTION public.list_my_match_submissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_match_submissions() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comments(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comments(uuid,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_comments(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_comments(uuid,integer) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_add_match_comment(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_add_match_comment(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.add_match_comment(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_match_comment(uuid,text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_delete_match_comment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_delete_match_comment(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.delete_match_comment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_match_comment(uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
