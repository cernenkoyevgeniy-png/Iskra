-- ISKRA 103: expose unread group conversations in the existing activity center.
-- Reuse per-message read receipts. The activity feed returns metadata and counts only;
-- it never copies group message bodies or creates one feed row per message.

CREATE INDEX IF NOT EXISTS group_message_reads_user_message_idx
  ON public.group_message_reads (user_id, message_id);

CREATE OR REPLACE FUNCTION private.iskra_mark_group_messages_read(p_group_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_marked integer := 0;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF p_group_id IS NOT NULL AND NOT private.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Сообщество недоступно';
  END IF;

  INSERT INTO public.group_message_reads (message_id, user_id)
  SELECT m.id, me
  FROM public.group_messages m
  JOIN public.group_members gm
    ON gm.group_id = m.group_id
   AND gm.user_id = me
  WHERE (p_group_id IS NULL OR m.group_id = p_group_id)
    AND m.sender_id <> me
    AND m.message_type = 'user'
    AND m.created_at >= gm.joined_at
    AND NOT EXISTS (
      SELECT 1
      FROM public.group_message_reads r
      WHERE r.message_id = m.id
        AND r.user_id = me
    )
  ON CONFLICT (message_id, user_id) DO NOTHING;

  GET DIAGNOSTICS v_marked = ROW_COUNT;
  RETURN v_marked;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_mark_group_messages_read(uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.iskra_mark_group_messages_read(uuid)
  TO authenticated;

-- One synthetic row per group with unread messages. As with direct conversations,
-- unread_count is the message count while the navbar/feed badge counts conversations.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_activity_notifications(
  p_limit integer DEFAULT 50,
  p_category text DEFAULT NULL
)
RETURNS TABLE (
  notification_id uuid,
  category text,
  kind text,
  title text,
  body text,
  actor_id uuid,
  entity_type text,
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz,
  unread_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
  v_category text := NULLIF(lower(btrim(p_category)), '');
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF v_category = 'all' THEN
    v_category := NULL;
  END IF;
  IF v_category IS NOT NULL
     AND v_category NOT IN ('messages', 'communities', 'matches', 'events', 'reports') THEN
    RAISE EXCEPTION 'Некорректный фильтр активности';
  END IF;

  RETURN QUERY
  WITH activity_rows AS (
    SELECT
      n.id AS notification_id,
      n.category,
      n.kind,
      n.title,
      n.body,
      n.actor_id,
      n.entity_type,
      n.entity_id,
      n.read_at,
      n.created_at,
      0::integer AS unread_count
    FROM private.user_activity_notifications n
    WHERE n.user_id = me

    UNION ALL

    SELECT
      mn.id AS notification_id,
      'matches'::text AS category,
      'match_notification'::text AS kind,
      COALESCE(NULLIF(btrim(mn.match_title), ''), 'Обновление матча') AS title,
      left(COALESCE(mn.message, 'Есть обновление по матчу.'), 240) AS body,
      NULL::uuid AS actor_id,
      'event'::text AS entity_type,
      mn.match_id AS entity_id,
      mn.read_at,
      mn.created_at,
      0::integer AS unread_count
    FROM public.match_notifications mn
    WHERE mn.user_id = me

    UNION ALL

    SELECT
      md5('dm:' || dm.sender_id::text)::uuid AS notification_id,
      'messages'::text AS category,
      'message_conversation'::text AS kind,
      COALESCE(NULLIF(btrim(p.nickname), ''), 'Новый диалог') AS title,
      count(*)::text || ' непрочитанных сообщений' AS body,
      dm.sender_id AS actor_id,
      'user'::text AS entity_type,
      dm.sender_id AS entity_id,
      NULL::timestamptz AS read_at,
      max(dm.created_at) AS created_at,
      count(*)::integer AS unread_count
    FROM public.direct_messages dm
    LEFT JOIN public.profiles p ON p.id = dm.sender_id
    WHERE dm.recipient_id = me
      AND dm.sender_id <> me
      AND dm.read_at IS NULL
      AND dm.deleted_at IS NULL
      AND NOT EXISTS (
        SELECT 1
        FROM public.blocks b
        WHERE (b.blocker_id = me AND b.blocked_id = dm.sender_id)
           OR (b.blocker_id = dm.sender_id AND b.blocked_id = me)
      )
    GROUP BY dm.sender_id, p.nickname

    UNION ALL

    SELECT
      md5('group:' || g.id::text)::uuid AS notification_id,
      'communities'::text AS category,
      'group_message_conversation'::text AS kind,
      left(COALESCE(NULLIF(btrim(g.name), ''), 'Сообщество'), 120) AS title,
      count(*)::text || ' непрочитанных сообщений' AS body,
      NULL::uuid AS actor_id,
      'group'::text AS entity_type,
      g.id AS entity_id,
      NULL::timestamptz AS read_at,
      max(m.created_at) AS created_at,
      count(*)::integer AS unread_count
    FROM public.group_members gm
    JOIN public.groups g ON g.id = gm.group_id
    JOIN public.group_messages m ON m.group_id = g.id
    WHERE gm.user_id = me
      AND m.sender_id <> me
      AND m.message_type = 'user'
      AND m.created_at >= gm.joined_at
      AND NOT EXISTS (
        SELECT 1
        FROM public.group_message_reads r
        WHERE r.message_id = m.id
          AND r.user_id = me
      )
    GROUP BY g.id, g.name
  )
  SELECT
    a.notification_id,
    a.category,
    a.kind,
    a.title,
    a.body,
    a.actor_id,
    a.entity_type,
    a.entity_id,
    a.read_at,
    a.created_at,
    a.unread_count
  FROM activity_rows a
  WHERE v_category IS NULL OR a.category = v_category
  ORDER BY a.created_at DESC, a.notification_id DESC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_count_my_unread_activity_notifications()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_count bigint := 0;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT
    (SELECT count(*) FROM private.user_activity_notifications n WHERE n.user_id = me AND n.read_at IS NULL)
    + (SELECT count(*) FROM public.match_notifications n WHERE n.user_id = me AND n.read_at IS NULL)
    + (SELECT count(DISTINCT dm.sender_id)
       FROM public.direct_messages dm
       WHERE dm.recipient_id = me
         AND dm.sender_id <> me
         AND dm.read_at IS NULL
         AND dm.deleted_at IS NULL
         AND NOT EXISTS (
           SELECT 1
           FROM public.blocks b
           WHERE (b.blocker_id = me AND b.blocked_id = dm.sender_id)
              OR (b.blocker_id = dm.sender_id AND b.blocked_id = me)
         ))
    + (SELECT count(*)
       FROM (
         SELECT gm.group_id
         FROM public.group_members gm
         JOIN public.group_messages m ON m.group_id = gm.group_id
         WHERE gm.user_id = me
           AND m.sender_id <> me
           AND m.message_type = 'user'
           AND m.created_at >= gm.joined_at
           AND NOT EXISTS (
             SELECT 1
             FROM public.group_message_reads r
             WHERE r.message_id = m.id
               AND r.user_id = me
           )
         GROUP BY gm.group_id
       ) unread_group_conversations)
  INTO v_count;

  RETURN COALESCE(v_count, 0);
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_my_activity_notification_read(
  p_notification_id uuid,
  p_kind text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_group_id uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF p_notification_id IS NULL OR p_kind IS NULL THEN
    RAISE EXCEPTION 'Некорректное уведомление';
  END IF;

  IF p_kind = 'message_conversation' THEN
    UPDATE public.direct_messages dm
    SET read_at = now()
    WHERE dm.recipient_id = me
      AND dm.read_at IS NULL
      AND dm.deleted_at IS NULL
      AND md5('dm:' || dm.sender_id::text)::uuid = p_notification_id
      AND NOT EXISTS (
        SELECT 1
        FROM public.blocks b
        WHERE (b.blocker_id = me AND b.blocked_id = dm.sender_id)
           OR (b.blocker_id = dm.sender_id AND b.blocked_id = me)
      );
  ELSIF p_kind = 'group_message_conversation' THEN
    SELECT g.id INTO v_group_id
    FROM public.groups g
    JOIN public.group_members gm
      ON gm.group_id = g.id
     AND gm.user_id = me
    WHERE md5('group:' || g.id::text)::uuid = p_notification_id
    LIMIT 1;

    IF v_group_id IS NOT NULL THEN
      PERFORM private.iskra_mark_group_messages_read(v_group_id);
    END IF;
  ELSIF p_kind = 'match_notification' THEN
    UPDATE public.match_notifications mn
    SET read_at = now()
    WHERE mn.id = p_notification_id
      AND mn.user_id = me
      AND mn.read_at IS NULL;
  ELSIF p_kind IN (
    'group_invitation_received',
    'group_invitation_accepted',
    'group_invitation_declined',
    'event_registration_created',
    'event_registration_cancelled',
    'event_submission_approved',
    'event_submission_rejected',
    'event_cancelled',
    'mutual_sports_match',
    'report_status_changed'
  ) THEN
    UPDATE private.user_activity_notifications n
    SET read_at = now()
    WHERE n.id = p_notification_id
      AND n.user_id = me
      AND n.kind = p_kind
      AND n.read_at IS NULL;
  ELSE
    RAISE EXCEPTION 'Некорректный тип уведомления';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_all_my_activity_notifications_read()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_total integer := 0;
  v_changed integer := 0;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  UPDATE private.user_activity_notifications
  SET read_at = now()
  WHERE user_id = me AND read_at IS NULL;
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  v_total := v_total + v_changed;

  UPDATE public.match_notifications
  SET read_at = now()
  WHERE user_id = me AND read_at IS NULL;
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  v_total := v_total + v_changed;

  UPDATE public.direct_messages AS dm
  SET read_at = now()
  WHERE dm.recipient_id = me
    AND dm.read_at IS NULL
    AND dm.deleted_at IS NULL
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = dm.sender_id)
         OR (b.blocker_id = dm.sender_id AND b.blocked_id = me)
    );
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  v_total := v_total + v_changed;

  v_changed := private.iskra_mark_group_messages_read(NULL);
  v_total := v_total + v_changed;

  RETURN v_total;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_my_group_messages_read(p_group_id uuid)
RETURNS integer
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_mark_group_messages_read(p_group_id);
$wrapper$;

GRANT USAGE ON SCHEMA private TO authenticated;

REVOKE ALL ON FUNCTION public.mark_my_group_messages_read(uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mark_my_group_messages_read(uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_activity_notifications(integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_activity_notifications(integer, text)
  TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_my_unread_activity_notifications()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_my_unread_activity_notifications()
  TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_mark_my_activity_notification_read(uuid, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_mark_my_activity_notification_read(uuid, text)
  TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_mark_all_my_activity_notifications_read()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_mark_all_my_activity_notifications_read()
  TO authenticated;

REVOKE ALL ON FUNCTION public.list_my_activity_notifications(integer, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_activity_notifications(integer, text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.count_my_unread_activity_notifications()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_my_unread_activity_notifications()
  TO authenticated;

REVOKE ALL ON FUNCTION public.mark_my_activity_notification_read(uuid, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_my_activity_notification_read(uuid, text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.mark_all_my_activity_notifications_read()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_all_my_activity_notifications_read()
  TO authenticated;

NOTIFY pgrst, 'reload schema';
