-- Iskra privacy hardening.
-- School and grade are no longer returned by profile, people-search, recommendations,
-- or Match RPCs. The legacy school-search RPC is disabled for client roles.
-- Existing stored values are not bulk-deleted by this migration.

CREATE OR REPLACE FUNCTION private.iskra_rpc_get_profile_visible(target_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  p record;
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
    RETURN NULL;
  END IF;

  RETURN jsonb_build_object(
    'id', p.id,
    'nickname', p.nickname,
    'avatar_url', p.avatar_url,
    'bio', p.bio,
    'interests', p.interests,
    'school', NULL::text,
    'grade', NULL::text,
    'show_school', false,
    'dm_privacy', CASE WHEN target_id = me THEN p.dm_privacy ELSE 'all' END,
    'hidden_from_search', CASE WHEN target_id = me THEN p.hidden_from_search ELSE false END,
    'hidden_from_match', CASE WHEN target_id = me THEN p.hidden_from_match ELSE false END,
    'created_at', p.created_at,
    'updated_at', p.updated_at
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_recommended(limit_count integer DEFAULT 20)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
  v_limit integer := LEAST(GREATEST(limit_count, 1), 100);
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests INTO me_interests
  FROM public.profiles p
  WHERE p.id = me;

  IF me_interests IS NULL OR array_length(me_interests, 1) IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(q.profile_json ORDER BY q.common_count DESC, q.nickname),
      '[]'::jsonb
    )
    FROM (
      SELECT
        jsonb_build_object(
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'school', NULL::text,
          'grade', NULL::text,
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_get_match_cards(limit_count integer DEFAULT 10)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
  v_limit integer := LEAST(GREATEST(limit_count, 1), 50);
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests INTO me_interests
  FROM public.profiles p
  WHERE p.id = me;

  IF me_interests IS NULL THEN
    me_interests := '{}'::text[];
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(q.profile_json ORDER BY q.common_count DESC, q.nickname),
      '[]'::jsonb
    )
    FROM (
      SELECT
        jsonb_build_object(
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'school', NULL::text,
          'grade', NULL::text,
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_profiles(
  nick_query text,
  interest_filter text[],
  limit_count integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
  v_limit integer := LEAST(GREATEST(limit_count, 1), 100);
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests INTO me_interests
  FROM public.profiles p
  WHERE p.id = me;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(q.profile_json ORDER BY q.created_at DESC),
      '[]'::jsonb
    )
    FROM (
      SELECT
        jsonb_build_object(
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'school', NULL::text,
          'grade', NULL::text,
          'common_interests',
            CASE WHEN me_interests IS NOT NULL THEN
              (SELECT count(*) FROM unnest(me_interests) AS i WHERE i = ANY(p.interests))
            ELSE 0 END
        ) AS profile_json,
        p.created_at
      FROM public.profiles p
      WHERE p.id <> me
        AND p.hidden_from_search = false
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

REVOKE EXECUTE ON FUNCTION public.search_by_school(text, text, integer)
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.iskra_rpc_search_by_school(text, text, integer)
  FROM PUBLIC, anon, authenticated;
