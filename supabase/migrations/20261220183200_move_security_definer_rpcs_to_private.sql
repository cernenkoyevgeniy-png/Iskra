-- Move the nine intentionally privileged RPC implementations out of the exposed public schema.
-- The public entry points become SECURITY INVOKER wrappers; all existing authorization and privacy checks
-- remain in the original implementation, now in the non-exposed private schema.
-- Keep the private schema out of Supabase Data API Exposed schemas (default Supabase configuration).

CREATE OR REPLACE FUNCTION private.iskra_rpc_accept_group_invitation(p_invitation_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_inv record;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;

  SELECT *
  INTO v_inv
  FROM public.group_invitations
  WHERE id = p_invitation_id
    AND invitee_id = me
    AND status = 'pending'
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Приглашение не найдено'; END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = v_inv.group_id
      AND gm.user_id = v_inv.inviter_id
      AND gm.is_admin = true
  ) THEN
    RAISE EXCEPTION 'Приглашение больше недействительно';
  END IF;

  IF private.has_block(me, v_inv.inviter_id)
     OR private.has_block(v_inv.inviter_id, me) THEN
    RAISE EXCEPTION 'Нельзя принять приглашение из-за настроек блокировки';
  END IF;

  UPDATE public.group_invitations
  SET status = 'accepted', responded_at = now()
  WHERE id = p_invitation_id;

  INSERT INTO public.group_members (group_id, user_id, is_admin)
  VALUES (v_inv.group_id, me, false)
  ON CONFLICT (group_id, user_id) DO NOTHING;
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
          'school', CASE WHEN p.show_school THEN p.school ELSE NULL END,
          'grade', CASE WHEN p.show_school THEN p.grade ELSE NULL END,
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_get_profile_visible(target_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  p record;
  can_see_school boolean;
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

  -- SECURITY DEFINER bypasses profile RLS, so enforce search privacy here too.
  IF target_id <> me AND p.hidden_from_search THEN
    RETURN NULL;
  END IF;

  can_see_school := (target_id = me) OR p.show_school;

  RETURN jsonb_build_object(
    'id', p.id,
    'nickname', p.nickname,
    'avatar_url', p.avatar_url,
    'bio', p.bio,
    'interests', p.interests,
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_reports(p_status text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, reporter_id uuid, reported_id uuid, reason text, status text, created_at timestamp with time zone, moderator_id uuid, resolved_at timestamp with time zone, moderator_note text, reporter_nick text, reported_nick text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  is_mod boolean;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;

  SELECT (auth.jwt() -> 'app_metadata' ->> 'role' = 'moderator') INTO is_mod;
  IF NOT is_mod THEN RAISE EXCEPTION 'Доступ только для модераторов'; END IF;

  RETURN QUERY
  SELECT
    r.id, r.reporter_id, r.reported_id, r.reason, r.status, r.created_at,
    r.moderator_id, r.resolved_at, r.moderator_note,
    reporter.nickname AS reporter_nick,
    reported.nickname AS reported_nick
  FROM public.reports r
  LEFT JOIN public.profiles reporter ON reporter.id = r.reporter_id
  LEFT JOIN public.profiles reported ON reported.id = r.reported_id
  WHERE (p_status IS NULL OR p_status = '' OR r.status = p_status)
  ORDER BY r.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_record_swipe(p_target_id uuid, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  recip_action text;
  new_match_id uuid;
  a uuid;
  b uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF p_target_id IS NULL OR me = p_target_id THEN RAISE EXCEPTION 'Недопустимый пользователь'; END IF;
  IF p_action IS NULL OR p_action NOT IN ('like', 'skip') THEN RAISE EXCEPTION 'Недопустимое действие'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = p_target_id
      AND p.hidden_from_search = false
      AND p.hidden_from_match = false
  ) THEN
    RAISE EXCEPTION 'Профиль больше недоступен для поиска';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = p_target_id)
       OR (b.blocker_id = p_target_id AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Нельзя взаимодействовать с заблокированным пользователем';
  END IF;

  INSERT INTO public.match_swipes (swiper_id, target_id, action)
  VALUES (me, p_target_id, p_action)
  ON CONFLICT (swiper_id, target_id) DO UPDATE
    SET action = excluded.action, created_at = now();

  IF p_action <> 'like' THEN
    RETURN jsonb_build_object('matched', false, 'match_id', null);
  END IF;

  SELECT ms.action INTO recip_action
  FROM public.match_swipes ms
  WHERE ms.swiper_id = p_target_id AND ms.target_id = me;

  IF recip_action = 'like' THEN
    IF me < p_target_id THEN a := me; b := p_target_id;
    ELSE a := p_target_id; b := me;
    END IF;

    INSERT INTO public.matches (user_a, user_b)
    VALUES (a, b)
    ON CONFLICT (user_a, user_b) DO NOTHING
    RETURNING id INTO new_match_id;

    IF new_match_id IS NULL THEN
      SELECT m.id INTO new_match_id
      FROM public.matches m
      WHERE m.user_a = a AND m.user_b = b;
    END IF;

    RETURN jsonb_build_object('matched', true, 'match_id', new_match_id);
  END IF;

  RETURN jsonb_build_object('matched', false, 'match_id', null);
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_by_school(school_query text, grade_query text, limit_count integer DEFAULT 50)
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
          'school', p.school,
          'grade', p.grade,
          'common_interests',
            CASE WHEN me_interests IS NOT NULL THEN
              (SELECT count(*) FROM unnest(me_interests) AS i WHERE i = ANY(p.interests))
            ELSE 0 END,
          'recommended_reason', ARRAY[]::text[]
        ) AS profile_json,
        p.created_at
      FROM public.profiles p
      WHERE p.id <> me
        AND p.hidden_from_search = false
        AND p.show_school = true
        AND (school_query IS NULL OR school_query = '' OR p.school ILIKE '%' || school_query || '%')
        AND (grade_query IS NULL OR grade_query = '' OR p.grade ILIKE '%' || grade_query || '%')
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_profiles(nick_query text, interest_filter text[], limit_count integer DEFAULT 50)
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

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_public_groups(p_query text, p_limit integer DEFAULT 20)
 RETURNS TABLE(id uuid, name text, avatar_url text, description text, member_count bigint, is_public boolean, is_member boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit int := LEAST(GREATEST(p_limit, 1), 100);
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;

  RETURN QUERY
  SELECT
    g.id,
    g.name,
    g.avatar_url,
    g.description,
    mc.cnt AS member_count,
    g.is_public,
    EXISTS(SELECT 1 FROM public.group_members gm WHERE gm.group_id = g.id AND gm.user_id = me) AS is_member
  FROM public.groups g
  LEFT JOIN LATERAL (
    SELECT count(*)::bigint AS cnt FROM public.group_members x WHERE x.group_id = g.id
  ) mc ON true
  WHERE g.is_public = true
  AND (p_query IS NULL OR p_query = '' OR g.name ILIKE '%' || p_query || '%')
  ORDER BY mc.cnt DESC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.accept_group_invitation(p_invitation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
BEGIN
  PERFORM private.iskra_rpc_accept_group_invitation(p_invitation_id);
END;
$wrapper$;

CREATE OR REPLACE FUNCTION public.get_match_cards(limit_count integer DEFAULT 10)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT private.iskra_rpc_get_match_cards(limit_count);
$wrapper$;

CREATE OR REPLACE FUNCTION public.get_profile_visible(target_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT private.iskra_rpc_get_profile_visible(target_id);
$wrapper$;

CREATE OR REPLACE FUNCTION public.list_recommended(limit_count integer DEFAULT 20)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT private.iskra_rpc_list_recommended(limit_count);
$wrapper$;

CREATE OR REPLACE FUNCTION public.list_reports(p_status text DEFAULT NULL)
RETURNS TABLE(id uuid, reporter_id uuid, reported_id uuid, reason text, status text, created_at timestamptz, moderator_id uuid, resolved_at timestamptz, moderator_note text, reporter_nick text, reported_nick text)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT * FROM private.iskra_rpc_list_reports(p_status);
$wrapper$;

CREATE OR REPLACE FUNCTION public.record_swipe(p_target_id uuid, p_action text)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT private.iskra_rpc_record_swipe(p_target_id, p_action);
$wrapper$;

CREATE OR REPLACE FUNCTION public.search_by_school(school_query text, grade_query text, limit_count integer DEFAULT 50)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT private.iskra_rpc_search_by_school(school_query, grade_query, limit_count);
$wrapper$;

CREATE OR REPLACE FUNCTION public.search_profiles(nick_query text, interest_filter text[], limit_count integer DEFAULT 50)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT private.iskra_rpc_search_profiles(nick_query, interest_filter, limit_count);
$wrapper$;

CREATE OR REPLACE FUNCTION public.search_public_groups(p_query text, p_limit integer DEFAULT 20)
RETURNS TABLE(id uuid, name text, avatar_url text, description text, member_count bigint, is_public boolean, is_member boolean)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
SELECT * FROM private.iskra_rpc_search_public_groups(p_query, p_limit);
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_accept_group_invitation(p_invitation_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_accept_group_invitation(p_invitation_id uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.accept_group_invitation(p_invitation_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_group_invitation(p_invitation_id uuid) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_get_match_cards(limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_get_match_cards(limit_count integer) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_match_cards(limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_match_cards(limit_count integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_get_profile_visible(target_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_get_profile_visible(target_id uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_profile_visible(target_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_profile_visible(target_id uuid) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_recommended(limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_recommended(limit_count integer) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.list_recommended(limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_recommended(limit_count integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_reports(p_status text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_reports(p_status text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.list_reports(p_status text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_reports(p_status text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_record_swipe(p_target_id uuid, p_action text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_record_swipe(p_target_id uuid, p_action text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.record_swipe(p_target_id uuid, p_action text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_swipe(p_target_id uuid, p_action text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_search_by_school(school_query text, grade_query text, limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_search_by_school(school_query text, grade_query text, limit_count integer) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.search_by_school(school_query text, grade_query text, limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_by_school(school_query text, grade_query text, limit_count integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_search_profiles(nick_query text, interest_filter text[], limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_search_profiles(nick_query text, interest_filter text[], limit_count integer) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.search_profiles(nick_query text, interest_filter text[], limit_count integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_profiles(nick_query text, interest_filter text[], limit_count integer) TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.iskra_rpc_search_public_groups(p_query text, p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_search_public_groups(p_query text, p_limit integer) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.search_public_groups(p_query text, p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_public_groups(p_query text, p_limit integer) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';