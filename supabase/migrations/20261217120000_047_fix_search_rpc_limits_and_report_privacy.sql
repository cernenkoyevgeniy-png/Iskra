-- Iskra 047 — enforce search result caps before aggregation and keep
-- moderator-only report details out of reporter-facing table reads.
-- This migration is intended for the isolated release/test project first.

-- 1) search_profiles: LIMIT must apply to source rows, not to the single
-- jsonb_agg result row. The previous LIMIT after jsonb_agg did not cap output.
CREATE OR REPLACE FUNCTION public.search_profiles(
  nick_query text,
  interest_filter text[],
  limit_count integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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

-- 2) list_recommended: apply the cap to candidate profiles before JSON aggregation.
CREATE OR REPLACE FUNCTION public.list_recommended(limit_count integer DEFAULT 20)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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

-- 3) search_by_school: cap source rows before aggregation.
CREATE OR REPLACE FUNCTION public.search_by_school(
  school_query text,
  grade_query text,
  limit_count integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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

-- 4) get_match_cards: cap source rows before aggregation.
CREATE OR REPLACE FUNCTION public.get_match_cards(limit_count integer DEFAULT 10)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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

-- 5) Reporter-facing direct reads should not include internal moderation fields.
-- Moderators continue to retrieve those fields through the role-checked
-- SECURITY DEFINER public.list_reports(...) RPC.
REVOKE SELECT ON TABLE public.reports FROM authenticated;
REVOKE SELECT (
  id, reporter_id, reported_id, reason, status, created_at,
  moderator_id, resolved_at, moderator_note
) ON TABLE public.reports FROM authenticated;
GRANT SELECT (
  id, reporter_id, reported_id, reason, status, created_at
) ON TABLE public.reports TO authenticated;

-- 6) The current avatar uploader normalizes every upload to JPEG. Enforce the
-- same bound and MIME type at Storage, not only in the browser/RLS metadata.
UPDATE storage.buckets
SET file_size_limit = 2097152,
    allowed_mime_types = ARRAY['image/jpeg']::text[]
WHERE id = 'avatars';

ALTER POLICY avatars_insert_own ON storage.objects
  WITH CHECK (
    bucket_id = 'avatars'
    AND path_tokens[1] = auth.uid()::text
    AND metadata->>'mimetype' = 'image/jpeg'
    AND COALESCE((metadata->>'size')::bigint, 0) <= 2097152
    AND private.is_current_user_active()
  );

ALTER POLICY avatars_update_own ON storage.objects
  USING (
    bucket_id = 'avatars'
    AND path_tokens[1] = auth.uid()::text
    AND private.is_current_user_active()
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND path_tokens[1] = auth.uid()::text
    AND metadata->>'mimetype' = 'image/jpeg'
    AND COALESCE((metadata->>'size')::bigint, 0) <= 2097152
    AND private.is_current_user_active()
  );

NOTIFY pgrst, 'reload schema';
