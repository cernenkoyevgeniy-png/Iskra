-- ISKRA SPORT: introduce city-aware profiles, athlete discovery and communities.
-- This migration is additive. Existing rows are preserved; legacy rows with NULL
-- city are treated as Moscow during the initial city pilot without being rewritten.

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS city text;

ALTER TABLE public.profiles
  ALTER COLUMN city SET DEFAULT 'Москва';

ALTER TABLE public.groups
  ADD COLUMN IF NOT EXISTS city text,
  ADD COLUMN IF NOT EXISTS sport_key text;

ALTER TABLE public.groups
  ALTER COLUMN city SET DEFAULT 'Москва';

ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_city_length_check;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_city_length_check
  CHECK (city IS NULL OR char_length(btrim(city)) BETWEEN 2 AND 64);

ALTER TABLE public.groups
  DROP CONSTRAINT IF EXISTS groups_city_length_check;

ALTER TABLE public.groups
  ADD CONSTRAINT groups_city_length_check
  CHECK (city IS NULL OR char_length(btrim(city)) BETWEEN 2 AND 64);

ALTER TABLE public.groups
  DROP CONSTRAINT IF EXISTS groups_sport_key_format_check;

ALTER TABLE public.groups
  ADD CONSTRAINT groups_sport_key_format_check
  CHECK (sport_key IS NULL OR sport_key ~ '^[a-z0-9_]{2,40}$');

CREATE INDEX IF NOT EXISTS profiles_city_idx
  ON public.profiles (lower(city))
  WHERE city IS NOT NULL;

CREATE INDEX IF NOT EXISTS groups_public_city_sport_idx
  ON public.groups (lower(city), sport_key, created_at DESC)
  WHERE is_public = true;

-- Users may edit only their own city. City stays hidden from direct table reads;
-- the profile RPCs below decide when it is returned.
GRANT UPDATE (city) ON public.profiles TO authenticated;

-- Preserve the existing profile visibility rules, including existing DM/match/
-- invitation relationships, and expose city at city-level only.
CREATE OR REPLACE FUNCTION private.iskra_rpc_get_profile_visible(target_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  p record;
  can_see_school boolean;
  has_existing_relationship boolean := false;
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT *
  INTO p
  FROM public.profiles
  WHERE id = target_id;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = target_id AND b.blocked_id = me)
       OR (b.blocker_id = me AND b.blocked_id = target_id)
  ) THEN
    RETURN NULL;
  END IF;

  IF target_id <> me AND p.hidden_from_search THEN
    SELECT
      EXISTS (
        SELECT 1
        FROM public.direct_messages dm
        WHERE (dm.sender_id = me AND dm.recipient_id = target_id)
           OR (dm.sender_id = target_id AND dm.recipient_id = me)
      )
      OR EXISTS (
        SELECT 1
        FROM public.matches m
        WHERE (m.user_a = me AND m.user_b = target_id)
           OR (m.user_a = target_id AND m.user_b = me)
      )
      OR EXISTS (
        SELECT 1
        FROM public.group_invitations gi
        WHERE gi.inviter_id = target_id
          AND gi.invitee_id = me
          AND gi.status = 'pending'
      )
    INTO has_existing_relationship;

    IF NOT has_existing_relationship THEN
      RETURN NULL;
    END IF;
  END IF;

  can_see_school := (target_id = me) OR p.show_school;

  RETURN jsonb_build_object(
    'id', p.id,
    'nickname', p.nickname,
    'avatar_url', p.avatar_url,
    'bio', p.bio,
    'interests', p.interests,
    'city', COALESCE(p.city, 'Москва'),
    'school', CASE WHEN can_see_school THEN p.school ELSE NULL END,
    'grade', CASE WHEN can_see_school THEN p.grade ELSE NULL END,
    'show_school', CASE WHEN target_id = me THEN p.show_school ELSE false END,
    'dm_privacy', CASE WHEN target_id = me THEN p.dm_privacy ELSE 'all' END,
    'hidden_from_search', CASE WHEN target_id = me THEN p.hidden_from_search ELSE false END,
    'hidden_from_match', CASE WHEN target_id = me THEN p.hidden_from_match ELSE false END,
    'created_at', p.created_at,
    'updated_at', p.updated_at
  );
END;
$function$;

-- City-aware athlete discovery. The default/current pilot city is resolved
-- from the signed-in profile, with Moscow as the safe launch fallback.
CREATE OR REPLACE FUNCTION private.iskra_rpc_search_profiles(
  nick_query text,
  interest_filter text[],
  limit_count integer,
  city_filter text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
  me_city text;
  v_city text := NULLIF(btrim(city_filter), '');
  v_limit integer := LEAST(GREATEST(limit_count, 1), 100);
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests, COALESCE(NULLIF(btrim(p.city), ''), 'Москва')
  INTO me_interests, me_city
  FROM public.profiles p
  WHERE p.id = me;

  v_city := COALESCE(v_city, me_city, 'Москва');

  RETURN (
    SELECT COALESCE(jsonb_agg(q.profile_json ORDER BY q.created_at DESC), '[]'::jsonb)
    FROM (
      SELECT
        jsonb_build_object(
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'city', COALESCE(p.city, 'Москва'),
          'school', CASE WHEN p.show_school THEN p.school ELSE NULL END,
          'grade', CASE WHEN p.show_school THEN p.grade ELSE NULL END,
          'common_interests',
            CASE WHEN me_interests IS NOT NULL THEN
              (SELECT count(*) FROM unnest(me_interests) AS i WHERE i = ANY(p.interests))
            ELSE 0 END
        ) AS profile_json,
        p.created_at
      FROM public.profiles p
      WHERE p.id <> me
        AND p.hidden_from_search = false
        AND lower(COALESCE(NULLIF(btrim(p.city), ''), 'Москва')) = lower(v_city)
        AND (nick_query IS NULL OR nick_query = '' OR p.nickname ILIKE '%' || nick_query || '%')
        AND (
          interest_filter IS NULL
          OR array_length(interest_filter, 1) IS NULL
          OR p.interests && interest_filter
        )
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = p.id)
             OR (b.blocker_id = p.id AND b.blocked_id = me)
        )
      ORDER BY p.created_at DESC
      LIMIT v_limit
    ) q
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.search_profiles(
  nick_query text,
  interest_filter text[],
  limit_count integer,
  city_filter text
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_search_profiles(nick_query, interest_filter, limit_count, city_filter);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_recommended(
  limit_count integer,
  city_filter text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
  me_city text;
  v_city text := NULLIF(btrim(city_filter), '');
  v_limit integer := LEAST(GREATEST(limit_count, 1), 100);
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests, COALESCE(NULLIF(btrim(p.city), ''), 'Москва')
  INTO me_interests, me_city
  FROM public.profiles p
  WHERE p.id = me;

  v_city := COALESCE(v_city, me_city, 'Москва');

  IF me_interests IS NULL OR array_length(me_interests, 1) IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(q.profile_json ORDER BY q.common_count DESC, q.nickname), '[]'::jsonb)
    FROM (
      SELECT
        jsonb_build_object(
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'city', COALESCE(p.city, 'Москва'),
          'school', CASE WHEN p.show_school THEN p.school ELSE NULL END,
          'grade', CASE WHEN p.show_school THEN p.grade ELSE NULL END,
          'common_interests', common.cnt,
          'recommended_reason', common.shared
        ) AS profile_json,
        common.cnt AS common_count,
        p.nickname
      FROM public.profiles p
      JOIN LATERAL (
        SELECT count(*) AS cnt, array_agg(i) AS shared
        FROM unnest(me_interests) AS i
        WHERE i = ANY(p.interests)
      ) AS common ON common.cnt > 0
      WHERE p.id <> me
        AND p.hidden_from_search = false
        AND p.hidden_from_match = false
        AND COALESCE(NULLIF(btrim(p.city), ''), 'Москва') = v_city
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = p.id)
             OR (b.blocker_id = p.id AND b.blocked_id = me)
        )
      ORDER BY common.cnt DESC, p.nickname
      LIMIT v_limit
    ) q
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_recommended(limit_count integer, city_filter text)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_list_recommended(limit_count, city_filter);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_get_match_cards(
  limit_count integer,
  city_filter text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
  me_city text;
  v_city text := NULLIF(btrim(city_filter), '');
  v_limit integer := LEAST(GREATEST(limit_count, 1), 50);
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests, COALESCE(NULLIF(btrim(p.city), ''), 'Москва')
  INTO me_interests, me_city
  FROM public.profiles p
  WHERE p.id = me;

  IF me_interests IS NULL THEN
    me_interests := '{}'::text[];
  END IF;

  v_city := COALESCE(v_city, me_city, 'Москва');

  RETURN (
    SELECT COALESCE(jsonb_agg(q.profile_json ORDER BY q.common_count DESC, q.nickname), '[]'::jsonb)
    FROM (
      SELECT
        jsonb_build_object(
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'city', COALESCE(p.city, 'Москва'),
          'common_interests', COALESCE(common.cnt, 0),
          'recommended_reason', COALESCE(common.shared, '{}'::text[]),
          'match_percent', CASE
            WHEN COALESCE(array_length(me_interests, 1), 0) = 0
             AND COALESCE(array_length(p.interests, 1), 0) = 0 THEN 0
            ELSE round(
              COALESCE(common.cnt, 0)::numeric /
              GREATEST(
                COALESCE(array_length(me_interests, 1), 0),
                COALESCE(array_length(p.interests, 1), 0)
              ) * 100
            )
          END
        ) AS profile_json,
        COALESCE(common.cnt, 0) AS common_count,
        p.nickname
      FROM public.profiles p
      LEFT JOIN LATERAL (
        SELECT count(*) AS cnt, array_agg(i) AS shared
        FROM unnest(me_interests) AS i
        WHERE i = ANY(p.interests)
      ) AS common ON true
      WHERE p.id <> me
        AND p.hidden_from_search = false
        AND p.hidden_from_match = false
        AND COALESCE(NULLIF(btrim(p.city), ''), 'Москва') = v_city
        AND NOT EXISTS (
          SELECT 1
          FROM public.match_swipes s
          WHERE s.swiper_id = me AND s.target_id = p.id
        )
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = p.id)
             OR (b.blocker_id = p.id AND b.blocked_id = me)
        )
      ORDER BY COALESCE(common.cnt, 0) DESC, p.nickname
      LIMIT v_limit
    ) q
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_match_cards(limit_count integer, city_filter text)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_get_match_cards(limit_count, city_filter);
$wrapper$;

-- Sport-aware communities use separate RPCs so existing group RPC clients keep
-- working while the mobile app moves to structured city/sport fields.
CREATE OR REPLACE FUNCTION private.iskra_rpc_create_sport_community(
  p_name text,
  p_description text,
  p_is_public boolean,
  p_sport_key text,
  p_city text
)
RETURNS public.groups
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_group public.groups%ROWTYPE;
  v_name text := btrim(COALESCE(p_name, ''));
  v_description text := btrim(COALESCE(p_description, ''));
  v_city text := btrim(COALESCE(p_city, ''));
  v_sport_key text := lower(btrim(COALESCE(p_sport_key, '')));
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF v_name = '' OR char_length(v_name) > 100 THEN
    RAISE EXCEPTION 'Название сообщества должно содержать от 1 до 100 символов';
  END IF;
  IF char_length(v_description) > 500 THEN
    RAISE EXCEPTION 'Описание сообщества не должно превышать 500 символов';
  END IF;
  IF char_length(v_city) < 2 OR char_length(v_city) > 64 THEN
    RAISE EXCEPTION 'Укажи название города';
  END IF;
  IF v_sport_key !~ '^[a-z0-9_]{2,40}$' THEN
    RAISE EXCEPTION 'Выбери вид спорта';
  END IF;

  INSERT INTO public.groups (name, description, created_by, is_public, city, sport_key)
  VALUES (v_name, v_description, v_user, COALESCE(p_is_public, true), v_city, v_sport_key)
  RETURNING * INTO v_group;

  INSERT INTO public.group_members (group_id, user_id, is_admin)
  VALUES (v_group.id, v_user, true);

  RETURN v_group;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_sport_community(
  p_name text,
  p_description text,
  p_is_public boolean,
  p_sport_key text,
  p_city text
)
RETURNS public.groups
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_create_sport_community(
    p_name, p_description, p_is_public, p_sport_key, p_city
  );
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_sport_communities()
RETURNS TABLE (
  id uuid,
  name text,
  avatar_url text,
  description text,
  created_by uuid,
  created_at timestamptz,
  member_count bigint,
  is_public boolean,
  city text,
  sport_key text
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
  SELECT
    g.id,
    g.name,
    g.avatar_url,
    g.description,
    g.created_by,
    g.created_at,
    mc.cnt AS member_count,
    g.is_public,
    g.city,
    g.sport_key
  FROM public.groups g
  JOIN public.group_members gm ON gm.group_id = g.id AND gm.user_id = me
  LEFT JOIN LATERAL (
    SELECT count(*)::bigint AS cnt
    FROM public.group_members x
    WHERE x.group_id = g.id
  ) mc ON true
  ORDER BY g.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_sport_communities()
RETURNS TABLE (
  id uuid,
  name text,
  avatar_url text,
  description text,
  created_by uuid,
  created_at timestamptz,
  member_count bigint,
  is_public boolean,
  city text,
  sport_key text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_sport_communities();
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_sport_communities(
  p_query text,
  p_limit integer,
  p_city text,
  p_sport_key text
)
RETURNS TABLE (
  id uuid,
  name text,
  avatar_url text,
  description text,
  created_by uuid,
  created_at timestamptz,
  member_count bigint,
  is_public boolean,
  is_member boolean,
  city text,
  sport_key text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(p_limit, 1), 100);
  v_city text := NULLIF(btrim(p_city), '');
  v_sport_key text := NULLIF(lower(btrim(p_sport_key)), '');
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT
    g.id,
    g.name,
    g.avatar_url,
    g.description,
    g.created_by,
    g.created_at,
    mc.cnt AS member_count,
    g.is_public,
    EXISTS (
      SELECT 1 FROM public.group_members gm
      WHERE gm.group_id = g.id AND gm.user_id = me
    ) AS is_member,
    g.city,
    g.sport_key
  FROM public.groups g
  LEFT JOIN LATERAL (
    SELECT count(*)::bigint AS cnt
    FROM public.group_members x
    WHERE x.group_id = g.id
  ) mc ON true
  WHERE g.is_public = true
    AND (v_city IS NULL OR lower(g.city) = lower(v_city))
    AND (v_sport_key IS NULL OR g.sport_key = v_sport_key)
    AND (
      p_query IS NULL OR btrim(p_query) = ''
      OR g.name ILIKE '%' || btrim(p_query) || '%'
      OR g.description ILIKE '%' || btrim(p_query) || '%'
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = g.created_by)
         OR (b.blocker_id = g.created_by AND b.blocked_id = me)
    )
  ORDER BY mc.cnt DESC, g.name ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.search_sport_communities(
  p_query text,
  p_limit integer,
  p_city text,
  p_sport_key text
)
RETURNS TABLE (
  id uuid,
  name text,
  avatar_url text,
  description text,
  created_by uuid,
  created_at timestamptz,
  member_count bigint,
  is_public boolean,
  is_member boolean,
  city text,
  sport_key text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_search_sport_communities(
    p_query, p_limit, p_city, p_sport_key
  );
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_search_profiles(text, text[], integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_search_profiles(text, text[], integer, text)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.search_profiles(text, text[], integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_profiles(text, text[], integer, text)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_recommended(integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_recommended(integer, text)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.list_recommended(integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_recommended(integer, text)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_get_match_cards(integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_get_match_cards(integer, text)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_match_cards(integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_match_cards(integer, text)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_get_profile_visible(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_get_profile_visible(uuid)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_create_sport_community(text, text, boolean, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_create_sport_community(text, text, boolean, text, text)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.create_sport_community(text, text, boolean, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_sport_community(text, text, boolean, text, text)
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_sport_communities()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_sport_communities()
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.list_sport_communities()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_sport_communities()
  TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_search_sport_communities(text, integer, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_search_sport_communities(text, integer, text, text)
  TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.search_sport_communities(text, integer, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_sport_communities(text, integer, text, text)
  TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
