-- ISKRA SPORT: a privacy-minimized, per-user activity center.
-- Notifications contain event metadata only. Direct-message bodies are never copied
-- into this feed; unread DMs are represented as one aggregate row per conversation.

CREATE TABLE IF NOT EXISTS private.user_activity_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  category text NOT NULL CHECK (category IN ('communities', 'events', 'matches', 'reports')),
  kind text NOT NULL CHECK (kind IN (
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
  )),
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 120),
  body text NOT NULL CHECK (char_length(body) <= 240),
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  entity_type text NOT NULL CHECK (entity_type IN ('group', 'event', 'user', 'report')),
  entity_id uuid,
  dedupe_key text NOT NULL CHECK (char_length(btrim(dedupe_key)) BETWEEN 1 AND 180),
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz,
  CONSTRAINT user_activity_notifications_user_dedupe_key UNIQUE (user_id, dedupe_key)
);

ALTER TABLE private.user_activity_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.user_activity_notifications FROM PUBLIC, anon, authenticated, service_role;

CREATE INDEX IF NOT EXISTS user_activity_notifications_user_created_idx
  ON private.user_activity_notifications (user_id, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS user_activity_notifications_user_unread_idx
  ON private.user_activity_notifications (user_id, created_at DESC)
  WHERE read_at IS NULL;

COMMENT ON TABLE private.user_activity_notifications IS
  'Private per-user activity feed. Never stores direct-message bodies or moderator notes; exposed only through owner-scoped SECURITY DEFINER RPCs.';

CREATE OR REPLACE FUNCTION private.iskra_write_user_activity_notification(
  p_user_id uuid,
  p_category text,
  p_kind text,
  p_title text,
  p_body text,
  p_actor_id uuid,
  p_entity_type text,
  p_entity_id uuid,
  p_dedupe_key text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF p_user_id IS NULL
     OR p_category NOT IN ('communities', 'events', 'matches', 'reports')
     OR p_kind IS NULL
     OR p_title IS NULL
     OR p_body IS NULL
     OR p_entity_type NOT IN ('group', 'event', 'user', 'report')
     OR p_dedupe_key IS NULL THEN
    RETURN;
  END IF;

  INSERT INTO private.user_activity_notifications (
    user_id, category, kind, title, body, actor_id, entity_type, entity_id, dedupe_key
  )
  VALUES (
    p_user_id,
    p_category,
    p_kind,
    left(btrim(p_title), 120),
    left(btrim(p_body), 240),
    p_actor_id,
    p_entity_type,
    p_entity_id,
    left(btrim(p_dedupe_key), 180)
  )
  ON CONFLICT (user_id, dedupe_key) DO NOTHING;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_write_user_activity_notification(
  uuid, text, text, text, text, uuid, text, uuid, text
) FROM PUBLIC, anon, authenticated, service_role;

-- Invitations: notify the invitee, then notify the inviter when the invitation is answered.
CREATE OR REPLACE FUNCTION private.iskra_capture_group_invitation_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_group_name text;
BEGIN
  SELECT g.name INTO v_group_name
  FROM public.groups g
  WHERE g.id = NEW.group_id;

  IF TG_OP = 'INSERT' THEN
    IF NEW.status = 'pending' THEN
      PERFORM private.iskra_write_user_activity_notification(
        NEW.invitee_id,
        'communities',
        'group_invitation_received',
        'Приглашение в сообщество',
        COALESCE(v_group_name, 'Новое сообщество'),
        NEW.inviter_id,
        'group',
        NEW.group_id,
        'group-invitation:received:' || NEW.id::text
      );
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status
     AND NEW.status IN ('accepted', 'declined') THEN
    PERFORM private.iskra_write_user_activity_notification(
      NEW.inviter_id,
      'communities',
      CASE WHEN NEW.status = 'accepted'
        THEN 'group_invitation_accepted'
        ELSE 'group_invitation_declined'
      END,
      CASE WHEN NEW.status = 'accepted'
        THEN 'Приглашение принято'
        ELSE 'Приглашение отклонено'
      END,
      COALESCE(v_group_name, 'Сообщество'),
      NEW.invitee_id,
      'group',
      NEW.group_id,
      'group-invitation:response:' || NEW.id::text || ':' || NEW.status
    );
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_capture_group_invitation_activity()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER iskra_activity_group_invitation_created
AFTER INSERT ON public.group_invitations
FOR EACH ROW EXECUTE FUNCTION private.iskra_capture_group_invitation_activity();

CREATE TRIGGER iskra_activity_group_invitation_answered
AFTER UPDATE OF status ON public.group_invitations
FOR EACH ROW
WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION private.iskra_capture_group_invitation_activity();

-- A newly registered participant appears in the organizer's activity feed.
CREATE OR REPLACE FUNCTION private.iskra_capture_event_registration_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_created_by uuid;
  v_title text;
  v_event_type text;
  v_event_status text;
  v_category text;
  v_notification_title text;
BEGIN
  SELECT e.created_by, e.title, e.event_type, e.status
    INTO v_created_by, v_title, v_event_type, v_event_status
  FROM public.events e
  WHERE e.id = NEW.event_id;

  IF v_created_by IS NULL OR v_created_by = NEW.user_id THEN
    RETURN NEW;
  END IF;

  v_category := CASE WHEN v_event_type = 'match' THEN 'matches' ELSE 'events' END;

  IF TG_OP = 'INSERT' THEN
    IF NEW.status = 'registered' THEN
      v_notification_title := CASE
        WHEN v_event_type = 'match' THEN 'Новая запись на матч'
        ELSE 'Новая запись на тренировку'
      END;

      PERFORM private.iskra_write_user_activity_notification(
        v_created_by,
        v_category,
        'event_registration_created',
        v_notification_title,
        'Новый участник записался: «' || COALESCE(v_title, 'активность') || '»',
        NEW.user_id,
        'event',
        NEW.event_id,
        'event-registration:created:' || NEW.id::text
      );
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF OLD.status = 'registered'
       AND NEW.status = 'cancelled'
       AND v_event_status <> 'cancelled' THEN
      PERFORM private.iskra_write_user_activity_notification(
        v_created_by,
        v_category,
        'event_registration_cancelled',
        'Участник отменил запись',
        'Запись отменена: «' || COALESCE(v_title, 'активность') || '»',
        NEW.user_id,
        'event',
        NEW.event_id,
        'event-registration:cancelled:' || NEW.id::text
      );
    ELSIF OLD.status = 'cancelled' AND NEW.status = 'registered' THEN
      PERFORM private.iskra_write_user_activity_notification(
        v_created_by,
        v_category,
        'event_registration_created',
        CASE WHEN v_event_type = 'match' THEN 'Новая запись на матч' ELSE 'Новая запись на тренировку' END,
        'Новый участник записался: «' || COALESCE(v_title, 'активность') || '»',
        NEW.user_id,
        'event',
        NEW.event_id,
        'event-registration:reactivated:' || NEW.id::text || ':' || NEW.updated_at::text
      );
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_capture_event_registration_activity()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER iskra_activity_event_registration_created
AFTER INSERT ON public.event_registrations
FOR EACH ROW
EXECUTE FUNCTION private.iskra_capture_event_registration_activity();

CREATE TRIGGER iskra_activity_event_registration_reactivated
AFTER UPDATE OF status ON public.event_registrations
FOR EACH ROW
WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION private.iskra_capture_event_registration_activity();

-- Notify the proposal owner of moderation decisions and registered participants of
-- cancellations for public events. Match cancellations already use match_notifications.
CREATE OR REPLACE FUNCTION private.iskra_capture_event_status_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_category text;
  v_rec record;
BEGIN
  v_category := CASE WHEN NEW.event_type = 'match' THEN 'matches' ELSE 'events' END;

  IF OLD.status = 'pending' AND NEW.status IN ('approved', 'rejected') THEN
    PERFORM private.iskra_write_user_activity_notification(
      NEW.created_by,
      v_category,
      CASE WHEN NEW.status = 'approved'
        THEN 'event_submission_approved'
        ELSE 'event_submission_rejected'
      END,
      CASE
        WHEN NEW.event_type = 'match' AND NEW.status = 'approved' THEN 'Заявка на матч одобрена'
        WHEN NEW.event_type = 'match' THEN 'Заявка на матч отклонена'
        WHEN NEW.status = 'approved' THEN 'Заявка на мероприятие одобрена'
        ELSE 'Заявка на мероприятие отклонена'
      END,
      '«' || NEW.title || '»',
      NEW.reviewed_by,
      'event',
      NEW.id,
      'event-submission:' || NEW.id::text || ':' || NEW.status
    );
  END IF;

  IF NEW.event_type = 'event'
     AND OLD.cancelled_at IS NULL
     AND NEW.cancelled_at IS NOT NULL THEN
    FOR v_rec IN
      SELECT er.user_id
      FROM public.event_registrations er
      WHERE er.event_id = NEW.id
        AND er.status = 'registered'
        AND er.user_id <> NEW.created_by
    LOOP
      PERFORM private.iskra_write_user_activity_notification(
        v_rec.user_id,
        'events',
        'event_cancelled',
        'Тренировка отменена',
        '«' || NEW.title || '»',
        NEW.cancelled_by,
        'event',
        NEW.id,
        'event-cancelled:' || NEW.id::text
      );
    END LOOP;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_capture_event_status_activity()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER iskra_activity_event_status_changed
AFTER UPDATE OF status, cancelled_at ON public.events
FOR EACH ROW
WHEN (OLD.status IS DISTINCT FROM NEW.status OR OLD.cancelled_at IS DISTINCT FROM NEW.cancelled_at)
EXECUTE FUNCTION private.iskra_capture_event_status_activity();

-- A mutual sports-partner match is visible to both matched participants only.
CREATE OR REPLACE FUNCTION private.iskra_capture_mutual_match_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM private.iskra_write_user_activity_notification(
    NEW.user_a,
    'matches',
    'mutual_sports_match',
    'Вы нашли спортивного партнёра',
    'У вас взаимный интерес к совместным тренировкам.',
    NEW.user_b,
    'user',
    NEW.user_b,
    'mutual-match:' || NEW.id::text || ':' || NEW.user_a::text
  );

  PERFORM private.iskra_write_user_activity_notification(
    NEW.user_b,
    'matches',
    'mutual_sports_match',
    'Вы нашли спортивного партнёра',
    'У вас взаимный интерес к совместным тренировкам.',
    NEW.user_a,
    'user',
    NEW.user_a,
    'mutual-match:' || NEW.id::text || ':' || NEW.user_b::text
  );

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_capture_mutual_match_activity()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER iskra_activity_mutual_match_created
AFTER INSERT ON public.matches
FOR EACH ROW EXECUTE FUNCTION private.iskra_capture_mutual_match_activity();

-- Reporters receive status-only updates. Moderator notes and report evidence stay private.
CREATE OR REPLACE FUNCTION private.iskra_capture_report_status_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_reporter_id uuid;
  v_moderator_id uuid;
  v_status text;
  v_report_id uuid;
  v_title text;
  v_body text;
BEGIN
  IF OLD.status IS NOT DISTINCT FROM NEW.status THEN
    RETURN NEW;
  END IF;

  v_reporter_id := NEW.reporter_id;
  v_moderator_id := NEW.moderator_id;
  v_status := NEW.status;
  v_report_id := NEW.id;

  IF v_reporter_id IS NULL OR v_status NOT IN ('reviewing', 'resolved', 'dismissed') THEN
    RETURN NEW;
  END IF;

  v_title := CASE v_status
    WHEN 'reviewing' THEN 'Жалоба взята на проверку'
    WHEN 'resolved' THEN 'Жалоба рассмотрена'
    ELSE 'Жалоба закрыта'
  END;

  v_body := CASE v_status
    WHEN 'reviewing' THEN 'Обращение передано на проверку.'
    WHEN 'resolved' THEN 'Рассмотрение обращения завершено.'
    ELSE 'Обращение закрыто после проверки.'
  END;

  PERFORM private.iskra_write_user_activity_notification(
    v_reporter_id,
    'reports',
    'report_status_changed',
    v_title,
    v_body,
    v_moderator_id,
    'report',
    v_report_id,
    'report-status:' || TG_TABLE_NAME || ':' || v_report_id::text || ':' || v_status
  );

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_capture_report_status_activity()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER iskra_activity_message_report_status
AFTER UPDATE OF status ON public.message_reports
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION private.iskra_capture_report_status_activity();

CREATE TRIGGER iskra_activity_match_report_status
AFTER UPDATE OF status ON public.match_reports
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION private.iskra_capture_report_status_activity();

CREATE TRIGGER iskra_activity_match_comment_report_status
AFTER UPDATE OF status ON public.match_comment_reports
FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION private.iskra_capture_report_status_activity();

-- Aggregate unread direct messages by conversation. Message bodies are deliberately
-- omitted from the activity feed; opening the row takes the user to the existing chat.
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

  UPDATE public.direct_messages
  SET read_at = now()
  WHERE recipient_id = me
    AND read_at IS NULL
    AND deleted_at IS NULL
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = public.direct_messages.sender_id)
         OR (b.blocker_id = public.direct_messages.sender_id AND b.blocked_id = me)
    );
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  v_total := v_total + v_changed;

  RETURN v_total;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_activity_notifications(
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
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_my_activity_notifications(p_limit, p_category);
$wrapper$;

CREATE OR REPLACE FUNCTION public.count_my_unread_activity_notifications()
RETURNS bigint
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_count_my_unread_activity_notifications();
$wrapper$;

CREATE OR REPLACE FUNCTION public.mark_my_activity_notification_read(
  p_notification_id uuid,
  p_kind text
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_mark_my_activity_notification_read(p_notification_id, p_kind);
$wrapper$;

CREATE OR REPLACE FUNCTION public.mark_all_my_activity_notifications_read()
RETURNS integer
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_mark_all_my_activity_notifications_read();
$wrapper$;

GRANT USAGE ON SCHEMA private TO authenticated;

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
