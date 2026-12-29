-- ISKRA SPORT remediation: photo review consistency, active-account Storage checks,
-- comment authorization, comment pagination and block-consistent counters.
-- Apply only to an isolated staging database after reviewing migration history.

-- A rejected image is intentionally detached from its comment after the file is
-- removed via Supabase Storage API. Preserve the rejected status for the author.
ALTER TABLE public.match_comments
  DROP CONSTRAINT IF EXISTS match_comments_image_status_check;

ALTER TABLE public.match_comments
  ADD CONSTRAINT match_comments_image_status_check
  CHECK (
    (image_path IS NULL AND (image_status IS NULL OR image_status = 'rejected'))
    OR (image_path IS NOT NULL AND image_status IN ('pending', 'approved'))
  );

-- Match-media reads must follow the same active-account and block boundaries as
-- the application RPCs. Existing signed URLs remain valid only until their short TTL.
CREATE OR REPLACE FUNCTION private.iskra_match_media_can_read(p_name text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  parts text[] := string_to_array(COALESCE(p_name, ''), '/');
  v_match_id uuid;
  v_role text := COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '');
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR cardinality(parts) <> 4 THEN
    RETURN false;
  END IF;

  BEGIN
    v_match_id := parts[2]::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  IF parts[3] = 'cover' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.image_path = p_name
        AND (
          e.created_by = me
          OR (
            v_role = 'moderator'
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id = me
                AND c.operator_verified = true
            )
          )
          OR (
            e.status = 'approved'
            AND NOT EXISTS (
              SELECT 1
              FROM public.blocks b
              WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
                 OR (b.blocker_id = e.created_by AND b.blocked_id = me)
            )
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id IS NOT NULL
                AND c.operator_verified = true
                AND c.publishing_enabled = true
            )
          )
        )
    );
  ELSIF parts[3] = 'comments' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.match_comments mc
      JOIN public.events e ON e.id = mc.event_id
      WHERE mc.event_id = v_match_id
        AND mc.image_path = p_name
        AND e.event_type = 'match'
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = mc.author_id)
             OR (b.blocker_id = mc.author_id AND b.blocked_id = me)
             OR (b.blocker_id = me AND b.blocked_id = e.created_by)
             OR (b.blocker_id = e.created_by AND b.blocked_id = me)
        )
        AND (
          mc.author_id = me
          OR (
            v_role = 'moderator'
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id = me
                AND c.operator_verified = true
            )
          )
          OR (
            mc.image_status = 'approved'
            AND e.status = 'approved'
            AND EXISTS (
              SELECT 1
              FROM private.event_safety_config c
              WHERE c.singleton = true
                AND c.operator_user_id IS NOT NULL
                AND c.operator_verified = true
                AND c.publishing_enabled = true
            )
          )
        )
    );
  END IF;

  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_match_media_can_insert(
  p_name text,
  p_mime text,
  p_size bigint
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  parts text[] := string_to_array(COALESCE(p_name, ''), '/');
  v_match_id uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR cardinality(parts) <> 4
     OR parts[1] <> me::text
     OR p_mime <> 'image/jpeg'
     OR COALESCE(p_size, 0) NOT BETWEEN 1 AND 2097152
     OR parts[4] !~ '^[0-9a-fA-F-]{36}[.]jpg$' THEN
    RETURN false;
  END IF;

  BEGIN
    v_match_id := parts[2]::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  IF parts[3] = 'cover' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.created_by = me
        AND e.status = 'pending'
    );
  ELSIF parts[3] = 'comments' THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.status = 'approved'
        AND EXISTS (
          SELECT 1
          FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id IS NOT NULL
            AND c.operator_verified = true
            AND c.publishing_enabled = true
        )
        AND NOT EXISTS (
          SELECT 1
          FROM public.blocks b
          WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
             OR (b.blocker_id = e.created_by AND b.blocked_id = me)
        )
    );
  END IF;

  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_match_media_can_delete(p_name text)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND private.is_current_user_active()
    AND (
      (
        split_part(COALESCE(p_name, ''), '/', 1) = auth.uid()::text
        AND NOT EXISTS (
          SELECT 1 FROM public.events e WHERE e.image_path = p_name
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.match_comments mc WHERE mc.image_path = p_name
        )
      )
      OR (
        COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
        AND EXISTS (
          SELECT 1
          FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id = auth.uid()
            AND c.operator_verified = true
        )
        AND EXISTS (
          SELECT 1
          FROM public.match_comment_image_moderation_logs l
          WHERE l.image_path = p_name
            AND l.decision = 'rejected'
        )
      )
    );
$function$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_read(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_read(text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_delete(text) TO authenticated, service_role;

-- Only the comment author or the designated, verified adult moderator operator
-- may delete a comment. A generic moderator claim is not sufficient.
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

  IF v_author_id <> me THEN
    IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
       OR NOT EXISTS (
         SELECT 1
         FROM private.event_safety_config c
         WHERE c.singleton = true
           AND c.operator_user_id = me
           AND c.operator_verified = true
       ) THEN
      RAISE EXCEPTION 'Удалить чужой комментарий может только назначенный взрослый оператор';
    END IF;
  END IF;

  DELETE FROM public.match_comments
  WHERE id = p_comment_id;
END;
$function$;

-- Count only comments visible under the same symmetric block rules as the list RPC.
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
    EXISTS (
      SELECT 1
      FROM public.event_registrations mine
      WHERE mine.event_id = e.id
        AND mine.user_id = me
        AND mine.status = 'registered'
    ),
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

-- Cursor pagination: fetch the newest 50 comments first, then request older pages
-- using the (created_at,id) composite cursor. Results are returned newest-first.
DROP FUNCTION IF EXISTS public.list_match_comments(uuid,integer);
DROP FUNCTION IF EXISTS private.iskra_rpc_list_match_comments(uuid,integer);

CREATE FUNCTION private.iskra_rpc_list_match_comments(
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
  v_role text := COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '');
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
        OR (
          v_role = 'moderator'
          AND EXISTS (
            SELECT 1
            FROM private.event_safety_config c
            WHERE c.singleton = true
              AND c.operator_user_id = me
              AND c.operator_verified = true
          )
        )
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

CREATE FUNCTION public.list_match_comments(
  p_match_id uuid,
  p_limit integer DEFAULT 40,
  p_before_created_at timestamptz DEFAULT NULL,
  p_before_id uuid DEFAULT NULL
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
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT *
  FROM private.iskra_rpc_list_match_comments(
    p_match_id, p_limit, p_before_created_at, p_before_id
  );
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comments(uuid,integer,timestamptz,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comments(uuid,integer,timestamptz,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_comments(uuid,integer,timestamptz,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_comments(uuid,integer,timestamptz,uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
