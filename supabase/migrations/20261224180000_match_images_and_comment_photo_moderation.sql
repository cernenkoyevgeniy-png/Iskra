-- ISKRA SPORT: private photos for Moscow matches and comment attachments.
-- Cover images are visible only to the owner/moderator while a proposal is pending,
-- and to signed-in users after the match is approved. Comment photos are hidden
-- until a moderator approves each image.

ALTER TABLE public.events
  ADD COLUMN IF NOT EXISTS image_path text;

ALTER TABLE public.match_comments
  ADD COLUMN IF NOT EXISTS image_path text,
  ADD COLUMN IF NOT EXISTS image_status text,
  ADD COLUMN IF NOT EXISTS image_reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS image_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS image_moderator_note text;

ALTER TABLE public.match_comments
  DROP CONSTRAINT IF EXISTS match_comments_image_status_check;
ALTER TABLE public.match_comments
  ADD CONSTRAINT match_comments_image_status_check
  CHECK (
    (image_path IS NULL AND image_status IS NULL)
    OR (image_path IS NOT NULL AND image_status IN ('pending', 'approved', 'rejected'))
  );

CREATE TABLE IF NOT EXISTS public.match_comment_image_moderation_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  comment_id uuid NOT NULL REFERENCES public.match_comments(id) ON DELETE CASCADE,
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  decision text NOT NULL CHECK (decision IN ('approved', 'rejected')),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.match_comment_image_moderation_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_comment_image_moderation_logs FROM PUBLIC, anon, authenticated;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('match-media', 'match-media', false, 2097152, ARRAY['image/jpeg'])
ON CONFLICT (id) DO UPDATE
SET public = false,
    file_size_limit = 2097152,
    allowed_mime_types = ARRAY['image/jpeg'];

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
  IF me IS NULL OR cardinality(parts) <> 4 THEN RETURN false; END IF;
  BEGIN
    v_match_id := parts[2]::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  IF parts[3] = 'cover' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.image_path = p_name
        AND (
          e.created_by = me
          OR v_role = 'moderator'
          OR (e.status = 'approved' AND EXISTS (
            SELECT 1 FROM private.event_safety_config c
            WHERE c.singleton = true
              AND c.operator_user_id IS NOT NULL
              AND c.operator_verified = true
              AND c.publishing_enabled = true
          ))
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
        AND (
          mc.author_id = me
          OR v_role = 'moderator'
          OR (mc.image_status = 'approved' AND e.status = 'approved' AND EXISTS (
            SELECT 1 FROM private.event_safety_config c
            WHERE c.singleton = true
              AND c.operator_user_id IS NOT NULL
              AND c.operator_verified = true
              AND c.publishing_enabled = true
          ))
        )
    );
  END IF;
  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_match_media_can_insert(p_name text, p_mime text, p_size bigint)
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
  IF me IS NULL OR cardinality(parts) <> 4 OR parts[1] <> me::text
     OR p_mime <> 'image/jpeg' OR COALESCE(p_size, 0) NOT BETWEEN 1 AND 2097152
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
      SELECT 1 FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.created_by = me
        AND e.status = 'pending'
    );
  ELSIF parts[3] = 'comments' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.events e
      WHERE e.id = v_match_id
        AND e.event_type = 'match'
        AND e.status = 'approved'
        AND EXISTS (
          SELECT 1 FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id IS NOT NULL
            AND c.operator_verified = true
            AND c.publishing_enabled = true
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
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
    AND split_part(COALESCE(p_name, ''), '/', 1) = auth.uid()::text
    AND NOT EXISTS (
      SELECT 1 FROM public.events e WHERE e.image_path = p_name
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.match_comments mc WHERE mc.image_path = p_name
    );
$function$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_read(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_read(text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_insert(text,text,bigint) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_delete(text) TO authenticated, service_role;

DROP POLICY IF EXISTS "match_media_read_scoped" ON storage.objects;
CREATE POLICY "match_media_read_scoped"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'match-media'
  AND private.iskra_match_media_can_read(name)
);

DROP POLICY IF EXISTS "match_media_insert_scoped" ON storage.objects;
CREATE POLICY "match_media_insert_scoped"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'match-media'
  AND private.iskra_match_media_can_insert(name, metadata->>'mimetype', (metadata->>'size')::bigint)
);

DROP POLICY IF EXISTS "match_media_delete_own" ON storage.objects;
CREATE POLICY "match_media_delete_own"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'match-media'
  AND private.iskra_match_media_can_delete(name)
);

-- A proposal owner can attach exactly one cover photo while their match is pending.
CREATE OR REPLACE FUNCTION private.iskra_rpc_attach_match_cover_image(p_match_id uuid, p_image_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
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

CREATE OR REPLACE FUNCTION public.attach_match_cover_image(p_match_id uuid, p_image_path text)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_attach_match_cover_image(p_match_id, p_image_path);
$wrapper$;

-- Replace the match list RPC with the same safe projection plus a private image path.
DROP FUNCTION IF EXISTS public.list_matches(text,text,integer);
DROP FUNCTION IF EXISTS private.iskra_rpc_list_matches(text,text,integer);

CREATE FUNCTION private.iskra_rpc_list_matches(p_city text, p_sport_key text, p_limit integer)
RETURNS TABLE (
  id uuid, title text, description text, sport_key text, starts_at timestamptz,
  ends_at timestamptz, organizer_name text, venue_name text, venue_area text,
  capacity integer, registered_count integer, is_registered boolean,
  city text, comment_count integer, image_path text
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
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF lower(v_city) <> lower('Москва') THEN RAISE EXCEPTION 'Пока доступен только запуск в Москве'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true AND c.publishing_enabled = true
  ) THEN RETURN; END IF;
  IF v_sport_key IS NOT NULL AND v_sport_key !~ '^[a-z0-9_]{2,40}$' THEN
    RAISE EXCEPTION 'Некорректный фильтр вида спорта';
  END IF;

  RETURN QUERY
  SELECT
    e.id, e.title, e.description, e.sport_key, e.starts_at, e.ends_at,
    e.organizer_name, e.venue_name, e.venue_area, e.capacity,
    (SELECT count(*)::integer FROM public.event_registrations er
     WHERE er.event_id = e.id AND er.status = 'registered'),
    EXISTS (SELECT 1 FROM public.event_registrations mine
      WHERE mine.event_id = e.id AND mine.user_id = me AND mine.status = 'registered'),
    e.city, (SELECT count(*)::integer FROM public.match_comments mc WHERE mc.event_id = e.id),
    e.image_path
  FROM public.events e
  WHERE e.event_type = 'match' AND e.status = 'approved'
    AND e.city = 'Москва' AND e.starts_at > now()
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

CREATE FUNCTION public.list_matches(
  p_city text DEFAULT 'Москва', p_sport_key text DEFAULT NULL, p_limit integer DEFAULT 40
)
RETURNS TABLE (
  id uuid, title text, description text, sport_key text, starts_at timestamptz,
  ends_at timestamptz, organizer_name text, venue_name text, venue_area text,
  capacity integer, registered_count integer, is_registered boolean,
  city text, comment_count integer, image_path text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_matches(p_city, p_sport_key, p_limit);
$wrapper$;

DROP FUNCTION IF EXISTS public.list_my_match_submissions();
DROP FUNCTION IF EXISTS private.iskra_rpc_list_my_match_submissions();

CREATE FUNCTION private.iskra_rpc_list_my_match_submissions()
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
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  RETURN QUERY
  SELECT e.id, e.title, e.status, e.starts_at, e.ends_at, e.moderator_note, e.created_at, e.image_path
  FROM public.events e
  WHERE e.created_by = me AND e.event_type = 'match'
  ORDER BY e.created_at DESC LIMIT 50;
END;
$function$;

DROP FUNCTION IF EXISTS public.list_my_match_submissions();
CREATE FUNCTION public.list_my_match_submissions()
RETURNS TABLE (
  id uuid, title text, status text, starts_at timestamptz, ends_at timestamptz,
  moderator_note text, created_at timestamptz, image_path text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_my_match_submissions();
$wrapper$;

-- Comment photos remain private until a moderator approves them.
DROP FUNCTION IF EXISTS public.list_match_comments(uuid,integer);
DROP FUNCTION IF EXISTS private.iskra_rpc_list_match_comments(uuid,integer);

CREATE FUNCTION private.iskra_rpc_list_match_comments(p_match_id uuid, p_limit integer)
RETURNS TABLE (
  id uuid, body text, created_at timestamptz, author_nickname text,
  is_mine boolean, image_path text, image_status text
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
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true AND c.publishing_enabled = true
  ) THEN RETURN; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.events e
    WHERE e.id = p_match_id AND e.event_type = 'match'
      AND e.status = 'approved' AND e.city = 'Москва'
  ) THEN RAISE EXCEPTION 'Матч недоступен'; END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b JOIN public.events e ON e.id = p_match_id
    WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
       OR (b.blocker_id = e.created_by AND b.blocked_id = me)
  ) THEN RAISE EXCEPTION 'Комментарии недоступны из-за настроек блокировки'; END IF;

  RETURN QUERY
  SELECT mc.id, mc.body, mc.created_at, p.nickname, (mc.author_id = me),
    CASE WHEN mc.image_status = 'approved' OR mc.author_id = me OR v_role = 'moderator'
      THEN mc.image_path ELSE NULL END,
    mc.image_status
  FROM public.match_comments mc
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.event_id = p_match_id
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = mc.author_id)
         OR (b.blocker_id = mc.author_id AND b.blocked_id = me)
    )
  ORDER BY mc.created_at ASC LIMIT v_limit;
END;
$function$;

CREATE FUNCTION public.list_match_comments(p_match_id uuid, p_limit integer DEFAULT 40)
RETURNS TABLE (
  id uuid, body text, created_at timestamptz, author_nickname text,
  is_mine boolean, image_path text, image_status text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_comments(p_match_id, p_limit);
$wrapper$;

-- Keep the existing text-only endpoint and add a separate image-aware version.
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
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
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

CREATE OR REPLACE FUNCTION public.add_match_comment_with_image(
  p_match_id uuid, p_body text, p_image_path text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_add_match_comment_with_image(p_match_id, p_body, p_image_path);
$wrapper$;

-- Moderator-only queue for comment images. Approval requires the verified adult operator.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_match_comment_images()
RETURNS TABLE (
  comment_id uuid, match_id uuid, match_title text, author_nickname text,
  body text, image_path text, created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE me uuid := auth.uid();
BEGIN
  IF me IS NULL OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN RAISE EXCEPTION 'Очередь фото доступна только назначенному взрослому оператору'; END IF;

  RETURN QUERY
  SELECT mc.id, e.id, e.title, p.nickname, mc.body, mc.image_path, mc.created_at
  FROM public.match_comments mc
  JOIN public.events e ON e.id = mc.event_id
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.image_status = 'pending' AND mc.image_path IS NOT NULL
    AND e.event_type = 'match' AND e.status = 'approved'
  ORDER BY mc.created_at ASC LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_pending_match_comment_images()
RETURNS TABLE (
  comment_id uuid, match_id uuid, match_title text, author_nickname text,
  body text, image_path text, created_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_pending_match_comment_images();
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_image(
  p_comment_id uuid, p_decision text, p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_image_path text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF p_decision NOT IN ('approved', 'rejected') THEN RAISE EXCEPTION 'Недопустимое решение'; END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN RAISE EXCEPTION 'Комментарий слишком длинный'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id = me
      AND c.operator_verified = true AND c.publishing_enabled = true
  ) THEN RAISE EXCEPTION 'Модерация фото отключена: взрослый оператор не активирован'; END IF;

  SELECT mc.image_path INTO v_image_path
  FROM public.match_comments mc
  WHERE mc.id = p_comment_id AND mc.image_status = 'pending'
  FOR UPDATE;
  IF NOT FOUND OR v_image_path IS NULL THEN RAISE EXCEPTION 'Фото не найдено или уже рассмотрено'; END IF;

  INSERT INTO public.match_comment_image_moderation_logs (comment_id, moderator_id, decision, note)
  VALUES (p_comment_id, me, p_decision, v_note);

  UPDATE public.match_comments
  SET image_status = p_decision,
      image_reviewed_by = me,
      image_reviewed_at = now(),
      image_moderator_note = v_note,
      image_path = CASE WHEN p_decision = 'rejected' THEN NULL ELSE image_path END
  WHERE id = p_comment_id;

  IF p_decision = 'rejected' THEN
    DELETE FROM storage.objects WHERE bucket_id = 'match-media' AND name = v_image_path;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_match_comment_image(
  p_comment_id uuid, p_decision text, p_note text DEFAULT NULL
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_review_match_comment_image(p_comment_id, p_decision, p_note);
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_attach_match_cover_image(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_attach_match_cover_image(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.attach_match_cover_image(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.attach_match_cover_image(uuid,text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_matches(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_matches(text,text,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_matches(text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_matches(text,text,integer) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comments(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comments(uuid,integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_comments(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_comments(uuid,integer) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_add_match_comment_with_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_add_match_comment_with_image(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.add_match_comment_with_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_match_comment_with_image(uuid,text,text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_pending_match_comment_images() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_pending_match_comment_images() TO authenticated;
REVOKE ALL ON FUNCTION public.list_pending_match_comment_images() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_pending_match_comment_images() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_review_match_comment_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_match_comment_image(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.review_match_comment_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_match_comment_image(uuid,text,text) TO authenticated;



-- Pending event review includes the attached cover image so moderators can inspect it
-- before approving a match.
DROP FUNCTION IF EXISTS public.list_pending_events();
DROP FUNCTION IF EXISTS private.iskra_rpc_list_pending_events();

CREATE FUNCTION private.iskra_rpc_list_pending_events()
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
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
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

CREATE FUNCTION public.list_pending_events()
RETURNS TABLE (
  id uuid, title text, description text, sport_key text, starts_at timestamptz,
  ends_at timestamptz, organizer_name text, venue_name text, venue_area text,
  capacity integer, created_at timestamptz, created_by_nickname text, image_path text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_pending_events();
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_delete_match_comment(p_comment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_image_path text;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  SELECT mc.image_path INTO v_image_path
  FROM public.match_comments mc
  WHERE mc.id = p_comment_id
    AND (mc.author_id = me OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator')
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Комментарий не найден или нет прав на удаление'; END IF;

  DELETE FROM public.match_comments WHERE id = p_comment_id;
  IF v_image_path IS NOT NULL THEN
    DELETE FROM storage.objects WHERE bucket_id = 'match-media' AND name = v_image_path;
  END IF;
END;
$function$;



REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_match_submissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_match_submissions() TO authenticated;
REVOKE ALL ON FUNCTION public.list_my_match_submissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_match_submissions() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_pending_events() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_pending_events() TO authenticated;
REVOKE ALL ON FUNCTION public.list_pending_events() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_pending_events() TO authenticated;

NOTIFY pgrst, 'reload schema';
