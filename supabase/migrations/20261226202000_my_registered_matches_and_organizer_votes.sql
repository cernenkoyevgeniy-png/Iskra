-- Iskra Sport: list a user's own upcoming match registrations without
-- exposing any other participant identities. Match creators may also express
-- a vote on their own listing; the board still exposes only aggregate totals.

CREATE OR REPLACE FUNCTION private.iskra_rpc_set_match_interest_vote(
  p_match_id uuid,
  p_vote smallint
)
RETURNS TABLE (
  match_id uuid,
  positive_count integer,
  negative_count integer,
  my_vote smallint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_created_by uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF p_vote IS NOT NULL AND p_vote NOT IN (-1, 1) THEN
    RAISE EXCEPTION 'Допустимы только реакции +1, -1 или снятие реакции';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Голосование отключено до назначения взрослого оператора';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(me::text || ':match_vote:' || COALESCE(p_match_id::text, ''), 0)
  );

  SELECT e.created_by
  INTO v_created_by
  FROM public.events e
  WHERE e.id = p_match_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Матч недоступен для голосования';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_created_by)
       OR (b.blocker_id = v_created_by AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Голосование недоступно из-за настроек блокировки';
  END IF;

  IF p_vote IS NULL THEN
    DELETE FROM public.match_interest_votes
    WHERE public.match_interest_votes.match_id = p_match_id
      AND public.match_interest_votes.user_id = me;
  ELSE
    INSERT INTO public.match_interest_votes AS existing_vote (
      match_id, user_id, vote
    )
    VALUES (p_match_id, me, p_vote)
    ON CONFLICT (match_id, user_id)
    DO UPDATE SET
      vote = EXCLUDED.vote,
      updated_at = now()
    WHERE existing_vote.vote IS DISTINCT FROM EXCLUDED.vote;
  END IF;

  RETURN QUERY
  SELECT
    p_match_id,
    (
      SELECT count(*)::integer
      FROM public.match_interest_votes v
      WHERE v.match_id = p_match_id AND v.vote = 1
    ),
    (
      SELECT count(*)::integer
      FROM public.match_interest_votes v
      WHERE v.match_id = p_match_id AND v.vote = -1
    ),
    (
      SELECT v.vote
      FROM public.match_interest_votes v
      WHERE v.match_id = p_match_id AND v.user_id = me
    );
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_registered_matches(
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
  comment_count integer,
  image_path text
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
      WHERE er.event_id = e.id
        AND er.status = 'registered'
    ),
    true,
    e.city,
    (
      SELECT count(*)::integer
      FROM public.match_comments mc
      WHERE mc.event_id = e.id
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = mc.author_id)
             OR (b.blocker_id = mc.author_id AND b.blocked_id = me)
        )
    ),
    e.image_path
  FROM public.events e
  JOIN public.event_registrations mine
    ON mine.event_id = e.id
   AND mine.user_id = me
   AND mine.status = 'registered'
  WHERE e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now()
    AND (v_sport_key IS NULL OR e.sport_key = v_sport_key)
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
         OR (b.blocker_id = e.created_by AND b.blocked_id = me)
    )
  ORDER BY e.starts_at ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_registered_matches(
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
  comment_count integer,
  image_path text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT *
  FROM private.iskra_rpc_list_my_registered_matches(p_city, p_sport_key, p_limit);
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_registered_matches(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_registered_matches(text,text,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_my_registered_matches(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_registered_matches(text,text,integer) TO authenticated;

NOTIFY pgrst, 'reload schema';