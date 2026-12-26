-- Iskra Sport: report match listings, organizer cancellation, and private attendee notices.
-- Every client-facing function is a SECURITY INVOKER wrapper over a private,
-- SECURITY DEFINER implementation with an empty search_path.

ALTER TABLE public.events
  ADD COLUMN IF NOT EXISTS cancelled_at timestamptz,
  ADD COLUMN IF NOT EXISTS cancelled_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cancellation_note text;

ALTER TABLE public.events
  DROP CONSTRAINT IF EXISTS events_cancellation_note_length_check;
ALTER TABLE public.events
  ADD CONSTRAINT events_cancellation_note_length_check
  CHECK (cancellation_note IS NULL OR char_length(cancellation_note) <= 300);

CREATE TABLE IF NOT EXISTS public.match_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id uuid REFERENCES public.events(id) ON DELETE SET NULL,
  match_title text NOT NULL,
  organizer_name text NOT NULL,
  match_creator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reporter_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  reporter_nickname text NOT NULL,
  reason text NOT NULL CHECK (reason IN (
    'unsafe_location', 'misleading', 'personal_data', 'spam', 'inappropriate', 'other'
  )),
  details text,
  status text NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'reviewing', 'resolved', 'dismissed')),
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  moderator_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  CONSTRAINT match_reports_details_length_check
    CHECK (details IS NULL OR char_length(details) <= 500),
  CONSTRAINT match_reports_note_length_check
    CHECK (moderator_note IS NULL OR char_length(moderator_note) <= 500)
);

CREATE UNIQUE INDEX IF NOT EXISTS match_reports_reporter_match_uidx
  ON public.match_reports (reporter_id, match_id)
  WHERE match_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS match_reports_queue_idx
  ON public.match_reports (status, created_at ASC);

ALTER TABLE public.match_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_reports FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.match_report_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id uuid NOT NULL REFERENCES public.match_reports(id) ON DELETE CASCADE,
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  action text NOT NULL,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.match_report_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_report_logs FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.match_notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  match_id uuid REFERENCES public.events(id) ON DELETE SET NULL,
  match_title text NOT NULL,
  message text NOT NULL,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_notifications_message_length_check
    CHECK (char_length(message) <= 500)
);

CREATE UNIQUE INDEX IF NOT EXISTS match_notifications_user_match_uidx
  ON public.match_notifications (user_id, match_id)
  WHERE match_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS match_notifications_user_unread_idx
  ON public.match_notifications (user_id, created_at DESC)
  WHERE read_at IS NULL;

ALTER TABLE public.match_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_notifications FROM PUBLIC, anon, authenticated;

-- One transactional cancellation path is shared by organizers and the assigned
-- adult operator. Registered users get a private in-app notice before their
-- registration is marked cancelled.
CREATE OR REPLACE FUNCTION private.iskra_cancel_published_match_and_notify(
  p_match_id uuid,
  p_cancelled_by uuid,
  p_reason text
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_title text;
  v_message text;
  v_notified integer := 0;
BEGIN
  SELECT e.title
    INTO v_title
  FROM public.events e
  WHERE e.id = p_match_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Опубликованный матч уже недоступен или отменён';
  END IF;

  UPDATE public.events
  SET status = 'cancelled',
      cancelled_at = now(),
      cancelled_by = p_cancelled_by,
      cancellation_note = NULLIF(btrim(p_reason), ''),
      updated_at = now()
  WHERE id = p_match_id
    AND event_type = 'match'
    AND status = 'approved';

  v_message := 'Матч отменён организатором или модератором.';
  IF NULLIF(btrim(p_reason), '') IS NOT NULL THEN
    v_message := v_message || ' Причина: ' || btrim(p_reason);
  END IF;

  INSERT INTO public.match_notifications (
    user_id, match_id, match_title, message
  )
  SELECT
    registration.user_id,
    p_match_id,
    v_title,
    v_message
  FROM public.event_registrations registration
  WHERE registration.event_id = p_match_id
    AND registration.status = 'registered'
    AND registration.user_id <> p_cancelled_by
  ON CONFLICT (user_id, match_id) WHERE match_id IS NOT NULL DO NOTHING;

  GET DIAGNOSTICS v_notified = ROW_COUNT;

  UPDATE public.event_registrations
  SET status = 'cancelled'
  WHERE event_id = p_match_id
    AND status = 'registered';

  RETURN v_notified;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_cancel_my_published_match(
  p_match_id uuid,
  p_reason text
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_created_by uuid;
  v_status text;
  v_starts_at timestamptz;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF char_length(COALESCE(v_reason, '')) NOT BETWEEN 5 AND 300
     OR v_reason ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com|@)'
     OR v_reason ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Укажи краткую причину отмены без ссылок и личных контактов (5–300 символов)';
  END IF;

  SELECT e.created_by, e.status, e.starts_at
    INTO v_created_by, v_status, v_starts_at
  FROM public.events e
  WHERE e.id = p_match_id
    AND e.event_type = 'match'
  FOR UPDATE;

  IF NOT FOUND OR v_created_by <> me THEN
    RAISE EXCEPTION 'Отменить этот матч может только его организатор';
  END IF;
  IF v_status <> 'approved' OR v_starts_at <= now() THEN
    RAISE EXCEPTION 'Можно отменить только опубликованный матч до его начала';
  END IF;

  RETURN private.iskra_cancel_published_match_and_notify(
    p_match_id, me, v_reason
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_my_published_match(
  p_match_id uuid,
  p_reason text
)
RETURNS integer
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_cancel_my_published_match(p_match_id, p_reason);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_create_match_report(
  p_match_id uuid,
  p_reason text,
  p_details text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_reason text := lower(btrim(COALESCE(p_reason, '')));
  v_details text := NULLIF(btrim(p_details), '');
  v_match_title text;
  v_organizer_name text;
  v_creator_id uuid;
  v_reporter_nickname text;
  v_report_id uuid;
  v_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF v_reason NOT IN (
    'unsafe_location', 'misleading', 'personal_data', 'spam', 'inappropriate', 'other'
  ) THEN
    RAISE EXCEPTION 'Выбери корректную причину жалобы';
  END IF;
  IF char_length(COALESCE(v_details, '')) > 500
     OR COALESCE(v_details, '') ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com)'
     OR COALESCE(v_details, '') ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Пояснение слишком длинное или содержит ссылки/телефоны';
  END IF;

  SELECT e.title, e.organizer_name, e.created_by
    INTO v_match_title, v_organizer_name, v_creator_id
  FROM public.events e
  WHERE e.id = p_match_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Матч недоступен для жалобы';
  END IF;
  IF v_creator_id = me THEN
    RAISE EXCEPTION 'Нельзя отправить жалобу на собственный матч';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_creator_id)
       OR (b.blocker_id = v_creator_id AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Жалоба недоступна из-за настроек блокировки';
  END IF;

  SELECT p.nickname INTO v_reporter_nickname
  FROM public.profiles p
  WHERE p.id = me;
  IF v_reporter_nickname IS NULL THEN
    RAISE EXCEPTION 'Профиль недоступен';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(me::text || ':match_reports', 0)
  );
  SELECT count(*)::integer INTO v_count
  FROM public.match_reports r
  WHERE r.reporter_id = me
    AND r.created_at >= now() - interval '24 hours';
  IF v_count >= 10 THEN
    RAISE EXCEPTION 'Достигнут лимит жалоб. Повтори попытку позже';
  END IF;

  INSERT INTO public.match_reports (
    match_id, match_title, organizer_name, match_creator_id,
    reporter_id, reporter_nickname, reason, details
  )
  VALUES (
    p_match_id, v_match_title, v_organizer_name, v_creator_id,
    me, v_reporter_nickname, v_reason, v_details
  )
  ON CONFLICT (reporter_id, match_id) WHERE match_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_report_id;

  IF v_report_id IS NULL THEN
    RAISE EXCEPTION 'Ты уже отправлял жалобу на этот матч';
  END IF;

  RETURN v_report_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_match_report(
  p_match_id uuid,
  p_reason text,
  p_details text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_create_match_report(
    p_match_id, p_reason, p_details
  );
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  report_id uuid,
  match_id uuid,
  match_title text,
  organizer_name text,
  reporter_nickname text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text,
  match_status text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1 FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Очередь жалоб на матчи доступна только назначенному взрослому оператору';
  END IF;
  IF p_status IS NOT NULL
     AND p_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый фильтр статуса';
  END IF;

  RETURN QUERY
  SELECT
    r.id, r.match_id, r.match_title, r.organizer_name,
    r.reporter_nickname, r.reason, r.details, r.status,
    r.created_at, r.moderator_note, e.status
  FROM public.match_reports r
  LEFT JOIN public.events e ON e.id = r.match_id
  WHERE p_status IS NULL OR r.status = p_status
  ORDER BY r.created_at ASC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_match_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  report_id uuid,
  match_id uuid,
  match_title text,
  organizer_name text,
  reporter_nickname text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text,
  match_status text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_reports(p_status);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_report(
  p_report_id uuid,
  p_new_status text,
  p_note text,
  p_unpublish_match boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_match_id uuid;
  v_old_status text;
  v_note text := NULLIF(btrim(p_note), '');
  v_action text := 'status_change';
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1 FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Рассматривать жалобы на матчи может только назначенный взрослый оператор';
  END IF;
  IF p_new_status NOT IN ('reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимое решение';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Заметка слишком длинная';
  END IF;
  IF p_unpublish_match IS TRUE AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Чтобы снять матч с публикации, сначала закрой жалобу решением';
  END IF;

  SELECT r.match_id, r.status
    INTO v_match_id, v_old_status
  FROM public.match_reports r
  WHERE r.id = p_report_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;

  IF p_unpublish_match THEN
    IF v_match_id IS NULL THEN
      RAISE EXCEPTION 'Исходный матч уже недоступен';
    END IF;
    PERFORM private.iskra_cancel_published_match_and_notify(
      v_match_id,
      me,
      'Матч снят с публикации после проверки жалобы.'
    );
    v_action := 'match_unpublished';
  END IF;

  UPDATE public.match_reports
  SET status = p_new_status,
      moderator_id = me,
      moderator_note = v_note,
      resolved_at = CASE WHEN p_new_status IN ('resolved', 'dismissed') THEN now() ELSE NULL END
  WHERE id = p_report_id;

  INSERT INTO public.match_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (
    p_report_id, me, v_action, v_old_status, p_new_status, v_note
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_match_report(
  p_report_id uuid,
  p_new_status text,
  p_note text,
  p_unpublish_match boolean DEFAULT false
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_review_match_report(
    p_report_id, p_new_status, p_note, p_unpublish_match
  );
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_report_logs()
RETURNS TABLE (
  report_id uuid,
  moderator_id uuid,
  action text,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz,
  match_title text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1 FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'История жалоб на матчи доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT l.report_id, l.moderator_id, l.action,
         l.previous_status, l.new_status, l.note, l.created_at,
         r.match_title
  FROM public.match_report_logs l
  JOIN public.match_reports r ON r.id = l.report_id
  ORDER BY l.created_at DESC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_match_report_logs()
RETURNS TABLE (
  report_id uuid,
  moderator_id uuid,
  action text,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz,
  match_title text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_report_logs();
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_match_notifications(
  p_limit integer DEFAULT 30
)
RETURNS TABLE (
  notification_id uuid,
  match_id uuid,
  match_title text,
  message text,
  read_at timestamptz,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 30), 1), 50);
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT n.id, n.match_id, n.match_title, n.message, n.read_at, n.created_at
  FROM public.match_notifications n
  WHERE n.user_id = me
  ORDER BY n.created_at DESC, n.id DESC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_match_notifications(
  p_limit integer DEFAULT 30
)
RETURNS TABLE (
  notification_id uuid,
  match_id uuid,
  match_title text,
  message text,
  read_at timestamptz,
  created_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_my_match_notifications(p_limit);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_my_match_notification_read(
  p_notification_id uuid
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

  UPDATE public.match_notifications
  SET read_at = COALESCE(read_at, now())
  WHERE id = p_notification_id
    AND user_id = me;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Уведомление не найдено';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_my_match_notification_read(
  p_notification_id uuid
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_mark_my_match_notification_read(p_notification_id);
$wrapper$;

-- Include listing reports in the existing moderator badge. Comment and match
-- reports are counted only for the designated, verified adult operator.
CREATE OR REPLACE FUNCTION private.iskra_rpc_count_new_reports()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_user_reports bigint := 0;
  v_comment_reports bigint := 0;
  v_match_reports bigint := 0;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;

  SELECT count(*) INTO v_user_reports
  FROM public.reports r
  WHERE r.status IN ('new', 'open');

  IF EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    SELECT count(*) INTO v_comment_reports
    FROM public.match_comment_reports r
    WHERE r.status = 'new';

    SELECT count(*) INTO v_match_reports
    FROM public.match_reports r
    WHERE r.status = 'new';
  END IF;

  RETURN v_user_reports + v_comment_reports + v_match_reports;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_cancel_published_match_and_notify(uuid,uuid,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.iskra_rpc_cancel_my_published_match(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_cancel_my_published_match(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.cancel_my_published_match(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_published_match(uuid,text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_create_match_report(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_create_match_report(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.create_match_report(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_match_report(uuid,text,text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_reports(text) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_reports(text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_review_match_report(uuid,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_match_report(uuid,text,text,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.review_match_report(uuid,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_match_report(uuid,text,text,boolean) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_report_logs() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_report_logs() TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_report_logs() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_report_logs() TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_match_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_match_notifications(integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_my_match_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_match_notifications(integer) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_mark_my_match_notification_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_mark_my_match_notification_read(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.mark_my_match_notification_read(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_my_match_notification_read(uuid) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_new_reports() TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_new_reports() TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
