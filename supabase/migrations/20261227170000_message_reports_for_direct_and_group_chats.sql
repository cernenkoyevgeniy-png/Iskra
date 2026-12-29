-- Report individual direct and group chat messages.
-- Report snapshots are retained in a restricted table so a message can be
-- removed from a conversation without destroying the evidence for review.

CREATE TABLE IF NOT EXISTS public.message_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reporter_nickname text NOT NULL,
  message_type text NOT NULL CHECK (message_type IN ('direct', 'group')),
  message_id uuid NOT NULL,
  group_id uuid REFERENCES public.groups(id) ON DELETE SET NULL,
  message_author_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  author_nickname text NOT NULL,
  message_body_snapshot text NOT NULL,
  reason text NOT NULL CHECK (
    reason IN ('spam', 'harassment', 'personal_data', 'threat', 'inappropriate', 'other')
  ),
  details text,
  status text NOT NULL DEFAULT 'new' CHECK (
    status IN ('new', 'reviewing', 'resolved', 'dismissed')
  ),
  moderator_note text,
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT message_reports_conversation_shape CHECK (
    (message_type = 'direct' AND group_id IS NULL)
    OR message_type = 'group'
  ),
  CONSTRAINT message_reports_reporter_message_unique
    UNIQUE (reporter_id, message_type, message_id)
);

CREATE INDEX IF NOT EXISTS message_reports_status_created_idx
  ON public.message_reports (status, created_at DESC);
CREATE INDEX IF NOT EXISTS message_reports_reporter_created_idx
  ON public.message_reports (reporter_id, created_at DESC);

ALTER TABLE public.message_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.message_reports FROM PUBLIC, anon, authenticated;
COMMENT ON TABLE public.message_reports IS
  'Restricted snapshots for reports on individual direct/group messages. User access is through scoped RPCs only.';

CREATE OR REPLACE FUNCTION private.iskra_rpc_create_message_report(
  p_message_type text,
  p_message_id uuid,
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
  v_type text := lower(btrim(COALESCE(p_message_type, '')));
  v_reason text := lower(btrim(COALESCE(p_reason, '')));
  v_details text := NULLIF(btrim(p_details), '');
  v_body text;
  v_author_id uuid;
  v_group_id uuid;
  v_author_nickname text;
  v_reporter_nickname text;
  v_report_id uuid;
  v_report_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF v_type NOT IN ('direct', 'group') THEN
    RAISE EXCEPTION 'Неизвестный тип сообщения';
  END IF;
  IF v_reason NOT IN ('spam', 'harassment', 'personal_data', 'threat', 'inappropriate', 'other') THEN
    RAISE EXCEPTION 'Выбери корректную причину жалобы';
  END IF;
  IF char_length(COALESCE(v_details, '')) > 500
     OR COALESCE(v_details, '') ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com)'
     OR COALESCE(v_details, '') ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Пояснение слишком длинное или содержит ссылки/телефоны';
  END IF;

  IF v_type = 'direct' THEN
    SELECT dm.body, dm.sender_id
      INTO v_body, v_author_id
    FROM public.direct_messages dm
    WHERE dm.id = p_message_id
      AND dm.deleted_at IS NULL
      AND (dm.sender_id = me OR dm.recipient_id = me);
  ELSE
    SELECT gm.body, gm.sender_id, gm.group_id
      INTO v_body, v_author_id, v_group_id
    FROM public.group_messages gm
    WHERE gm.id = p_message_id
      AND gm.message_type = 'user'
      AND EXISTS (
        SELECT 1
        FROM public.group_members member
        WHERE member.group_id = gm.group_id
          AND member.user_id = me
      );
  END IF;

  IF NOT FOUND OR v_author_id IS NULL OR v_body IS NULL THEN
    RAISE EXCEPTION 'Сообщение недоступно для жалобы';
  END IF;
  IF v_author_id = me THEN
    RAISE EXCEPTION 'Нельзя пожаловаться на собственное сообщение';
  END IF;

  SELECT p.nickname INTO v_author_nickname
  FROM public.profiles p
  WHERE p.id = v_author_id;

  SELECT p.nickname INTO v_reporter_nickname
  FROM public.profiles p
  WHERE p.id = me;

  IF v_author_nickname IS NULL OR v_reporter_nickname IS NULL THEN
    RAISE EXCEPTION 'Профиль участника недоступен';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(me::text || ':message_reports', 0)
  );

  SELECT count(*)::integer INTO v_report_count
  FROM public.message_reports r
  WHERE r.reporter_id = me
    AND r.created_at >= now() - interval '24 hours';

  IF v_report_count >= 10 THEN
    RAISE EXCEPTION 'Достигнут дневной лимит жалоб';
  END IF;

  INSERT INTO public.message_reports (
    reporter_id, reporter_nickname, message_type, message_id, group_id,
    message_author_id, author_nickname, message_body_snapshot, reason, details
  )
  VALUES (
    me, v_reporter_nickname, v_type, p_message_id, v_group_id,
    v_author_id, v_author_nickname, v_body, v_reason, v_details
  )
  ON CONFLICT (reporter_id, message_type, message_id) DO NOTHING
  RETURNING id INTO v_report_id;

  IF v_report_id IS NULL THEN
    RAISE EXCEPTION 'Ты уже отправлял жалобу на это сообщение';
  END IF;

  RETURN v_report_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_message_report(
  p_message_type text,
  p_message_id uuid,
  p_reason text,
  p_details text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.iskra_rpc_create_message_report(
    p_message_type, p_message_id, p_reason, p_details
  );
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_message_reports(p_status text DEFAULT NULL)
RETURNS TABLE (
  report_id uuid,
  message_type text,
  message_id uuid,
  group_id uuid,
  author_nickname text,
  message_body text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text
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
       SELECT 1
       FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Очередь сообщений доступна только назначенному взрослому оператору';
  END IF;

  IF p_status IS NOT NULL
     AND p_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус жалобы';
  END IF;

  RETURN QUERY
  SELECT
    r.id,
    r.message_type,
    r.message_id,
    r.group_id,
    r.author_nickname,
    r.message_body_snapshot,
    r.reason,
    r.details,
    r.status,
    r.created_at,
    r.moderator_note
  FROM public.message_reports r
  WHERE p_status IS NULL OR r.status = p_status
  ORDER BY r.created_at DESC
  LIMIT 200;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_message_reports(p_status text DEFAULT NULL)
RETURNS TABLE (
  report_id uuid,
  message_type text,
  message_id uuid,
  group_id uuid,
  author_nickname text,
  message_body text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT * FROM private.iskra_rpc_list_message_reports(p_status);
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_message_report(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL,
  p_remove_message boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_type text;
  v_message_id uuid;
  v_status text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1
       FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Решение может принять только назначенный взрослый оператор';
  END IF;

  IF p_new_status NOT IN ('reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус жалобы';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Заметка слишком длинная';
  END IF;
  IF p_remove_message AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Удалить сообщение можно только при решении жалобы';
  END IF;

  SELECT r.message_type, r.message_id, r.status
    INTO v_type, v_message_id, v_status
  FROM public.message_reports r
  WHERE r.id = p_report_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;
  IF v_status = 'dismissed' THEN
    RAISE EXCEPTION 'Отклонённая жалоба закрыта';
  END IF;

  IF p_remove_message THEN
    IF v_type = 'direct' THEN
      DELETE FROM public.direct_messages WHERE id = v_message_id;
    ELSE
      DELETE FROM public.group_messages WHERE id = v_message_id;
    END IF;
  END IF;

  UPDATE public.message_reports
  SET status = p_new_status,
      moderator_note = v_note,
      moderator_id = me,
      reviewed_at = now()
  WHERE id = p_report_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_message_report(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL,
  p_remove_message boolean DEFAULT false
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.iskra_rpc_review_message_report(
    p_report_id, p_new_status, p_note, p_remove_message
  );
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_create_message_report(text, uuid, text, text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.iskra_rpc_list_message_reports(text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.iskra_rpc_review_message_report(uuid, text, text, boolean)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_create_message_report(text, uuid, text, text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_message_reports(text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_message_report(uuid, text, text, boolean)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_message_report(text, uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_message_reports(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.review_message_report(uuid, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_message_report(text, uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_message_reports(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_message_report(uuid, text, text, boolean) TO authenticated;

NOTIFY pgrst, 'reload schema';


-- Include message reports in the existing moderator badge count. Sports queues
-- remain restricted to the designated adult operator; user/message reports are
-- not exposed to an unverified moderator.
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
  v_message_reports bigint := 0;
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

    SELECT count(*) INTO v_message_reports
    FROM public.message_reports r
    WHERE r.status IN ('new', 'reviewing');
  END IF;

  RETURN v_user_reports + v_comment_reports + v_match_reports + v_message_reports;
END;
$function$;
