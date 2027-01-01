-- ISKRA: private, participant-scoped full-text search across chat history.
-- Search is executed in Postgres; message bodies are never copied to an external index.

CREATE INDEX IF NOT EXISTS direct_messages_body_russian_fts_idx
  ON public.direct_messages
  USING gin (to_tsvector('russian'::regconfig, body))
  WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS group_messages_body_russian_fts_idx
  ON public.group_messages
  USING gin (to_tsvector('russian'::regconfig, body))
  WHERE message_type = 'user';

ALTER TABLE private.user_activity_rate_limits
  DROP CONSTRAINT IF EXISTS user_activity_rate_limits_action_check;

ALTER TABLE private.user_activity_rate_limits
  ADD CONSTRAINT user_activity_rate_limits_action_check
  CHECK (action = ANY (ARRAY[
    'direct_message',
    'group_message',
    'report',
    'group_create',
    'group_invitation',
    'group_join',
    'match_swipe',
    'message_search'
  ]::text[]));

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_messages(
  p_query text,
  p_scope text DEFAULT 'all',
  p_limit integer DEFAULT 20,
  p_before_created_at timestamptz DEFAULT NULL,
  p_before_message_id uuid DEFAULT NULL
)
RETURNS TABLE (
  message_id uuid,
  message_type text,
  group_id uuid,
  other_user_id uuid,
  conversation_title text,
  sender_id uuid,
  sender_nickname text,
  body_preview text,
  created_at timestamptz,
  has_more boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_query_text text := btrim(COALESCE(p_query, ''));
  v_scope text := COALESCE(p_scope, 'all');
  v_page_size integer := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
  v_tsquery tsquery;
  v_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Требуется активная авторизованная сессия';
  END IF;

  IF char_length(v_query_text) < 2 OR char_length(v_query_text) > 100 THEN
    RAISE EXCEPTION 'Поисковый запрос должен содержать от 2 до 100 символов';
  END IF;

  IF v_scope NOT IN ('all', 'direct', 'group') THEN
    RAISE EXCEPTION 'Недопустимый тип поиска';
  END IF;

  IF (p_before_created_at IS NULL) <> (p_before_message_id IS NULL) THEN
    RAISE EXCEPTION 'Некорректный курсор поиска';
  END IF;

  v_tsquery := websearch_to_tsquery('russian'::regconfig, v_query_text);
  IF numnode(v_tsquery) = 0 THEN
    RETURN;
  END IF;

  -- The search RPC has its own user-scoped limit, separate from message-send limits.
  PERFORM pg_advisory_xact_lock(
    hashtextextended(me::text || ':message_search', 0)
  );

  SELECT count(*)::integer
    INTO v_count
  FROM private.user_activity_rate_limits r
  WHERE r.user_id = me
    AND r.action = 'message_search'
    AND r.created_at >= now() - interval '1 minute';

  IF v_count >= 60 THEN
    RAISE EXCEPTION 'Слишком много поисковых запросов. Попробуйте позже.'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO private.user_activity_rate_limits (user_id, action)
  VALUES (me, 'message_search');

  DELETE FROM private.user_activity_rate_limits r
  WHERE r.user_id = me
    AND r.action = 'message_search'
    AND r.created_at < now() - interval '24 hours';

  RETURN QUERY
  WITH candidates AS (
    SELECT
      dm.id AS message_id,
      'direct'::text AS message_type,
      NULL::uuid AS group_id,
      CASE
        WHEN dm.sender_id = me THEN dm.recipient_id
        ELSE dm.sender_id
      END AS other_user_id,
      COALESCE(peer.nickname, 'Собеседник') AS conversation_title,
      dm.sender_id,
      COALESCE(sender_profile.nickname, 'Участник') AS sender_nickname,
      left(regexp_replace(dm.body, '[[:space:]]+', ' ', 'g'), 240) AS body_preview,
      dm.created_at
    FROM public.direct_messages dm
    JOIN public.profiles peer
      ON peer.id = CASE
        WHEN dm.sender_id = me THEN dm.recipient_id
        ELSE dm.sender_id
      END
    LEFT JOIN public.profiles sender_profile
      ON sender_profile.id = dm.sender_id
    WHERE v_scope IN ('all', 'direct')
      AND (dm.sender_id = me OR dm.recipient_id = me)
      AND dm.deleted_at IS NULL
      AND to_tsvector('russian'::regconfig, dm.body) @@ v_tsquery
      AND NOT private.has_block(
        me,
        CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END
      )
      AND NOT private.has_block(
        CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END,
        me
      )
      AND (
        p_before_created_at IS NULL
        OR (dm.created_at, dm.id) < (p_before_created_at, p_before_message_id)
      )

    UNION ALL

    SELECT
      msg.id AS message_id,
      'group'::text AS message_type,
      msg.group_id,
      NULL::uuid AS other_user_id,
      g.name AS conversation_title,
      msg.sender_id,
      COALESCE(sender_profile.nickname, 'Участник') AS sender_nickname,
      left(regexp_replace(msg.body, '[[:space:]]+', ' ', 'g'), 240) AS body_preview,
      msg.created_at
    FROM public.group_messages msg
    JOIN public.groups g ON g.id = msg.group_id
    LEFT JOIN public.profiles sender_profile ON sender_profile.id = msg.sender_id
    WHERE v_scope IN ('all', 'group')
      AND msg.message_type = 'user'
      AND to_tsvector('russian'::regconfig, msg.body) @@ v_tsquery
      AND EXISTS (
        SELECT 1
        FROM public.group_members membership
        WHERE membership.group_id = msg.group_id
          AND membership.user_id = me
      )
      AND (
        p_before_created_at IS NULL
        OR (msg.created_at, msg.id) < (p_before_created_at, p_before_message_id)
      )
  ),
  limited AS (
    SELECT candidates.*
    FROM candidates
    ORDER BY candidates.created_at DESC, candidates.message_id DESC
    LIMIT v_page_size + 1
  ),
  numbered AS (
    SELECT
      limited.*,
      (count(*) OVER () > v_page_size) AS page_has_more,
      row_number() OVER (ORDER BY limited.created_at DESC, limited.message_id DESC) AS row_number
    FROM limited
  )
  SELECT
    numbered.message_id,
    numbered.message_type,
    numbered.group_id,
    numbered.other_user_id,
    numbered.conversation_title,
    numbered.sender_id,
    numbered.sender_nickname,
    numbered.body_preview,
    numbered.created_at,
    numbered.page_has_more
  FROM numbered
  WHERE numbered.row_number <= v_page_size
  ORDER BY numbered.created_at DESC, numbered.message_id DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.search_my_messages(
  p_query text,
  p_scope text DEFAULT 'all',
  p_limit integer DEFAULT 20,
  p_before_created_at timestamptz DEFAULT NULL,
  p_before_message_id uuid DEFAULT NULL
)
RETURNS TABLE (
  message_id uuid,
  message_type text,
  group_id uuid,
  other_user_id uuid,
  conversation_title text,
  sender_id uuid,
  sender_nickname text,
  body_preview text,
  created_at timestamptz,
  has_more boolean
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT *
  FROM private.iskra_rpc_search_messages(
    p_query,
    p_scope,
    p_limit,
    p_before_created_at,
    p_before_message_id
  );
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_search_messages(text, text, integer, timestamptz, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_search_messages(text, text, integer, timestamptz, uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.search_my_messages(text, text, integer, timestamptz, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_my_messages(text, text, integer, timestamptz, uuid)
  TO authenticated;

NOTIFY pgrst, 'reload schema';
