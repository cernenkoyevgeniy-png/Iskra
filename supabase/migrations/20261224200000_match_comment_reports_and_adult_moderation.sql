-- ISKRA SPORT: comment-specific reports with adult-operator moderation.
-- Apply only to an isolated staging database after reviewing migration history.
-- The client cannot read or mutate report tables directly; all access is via
-- narrow SECURITY DEFINER RPCs with an assigned, verified adult operator gate.

CREATE TABLE IF NOT EXISTS public.match_comment_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  comment_id uuid,
  match_id uuid NOT NULL,
  match_title text NOT NULL,
  comment_author_id uuid,
  author_nickname text NOT NULL,
  comment_body text NOT NULL,
  reporter_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  reporter_nickname text NOT NULL,
  reason text NOT NULL CHECK (reason IN (
    'spam', 'harassment', 'personal_data', 'inappropriate', 'other'
  )),
  details text,
  status text NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'reviewing', 'resolved', 'dismissed')),
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  moderator_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  CONSTRAINT match_comment_reports_details_length_check
    CHECK (details IS NULL OR char_length(details) <= 500),
  CONSTRAINT match_comment_reports_note_length_check
    CHECK (moderator_note IS NULL OR char_length(moderator_note) <= 500)
);

CREATE UNIQUE INDEX IF NOT EXISTS match_comment_reports_reporter_comment_uidx
  ON public.match_comment_reports (reporter_id, comment_id)
  WHERE comment_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS match_comment_reports_queue_idx
  ON public.match_comment_reports (status, created_at ASC);

ALTER TABLE public.match_comment_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_comment_reports FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.match_comment_report_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id uuid NOT NULL REFERENCES public.match_comment_reports(id) ON DELETE CASCADE,
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  action text NOT NULL,
  previous_status text,
  new_status text,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.match_comment_report_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_comment_report_logs FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.iskra_rpc_create_match_comment_report(
  p_comment_id uuid,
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
  v_comment_body text;
  v_author_id uuid;
  v_event_id uuid;
  v_match_title text;
  v_author_nickname text;
  v_reporter_nickname text;
  v_report_id uuid;
  v_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF v_reason NOT IN ('spam', 'harassment', 'personal_data', 'inappropriate', 'other') THEN
    RAISE EXCEPTION 'Выбери причину жалобы';
  END IF;
  IF char_length(COALESCE(v_details, '')) > 500 THEN
    RAISE EXCEPTION 'Пояснение слишком длинное';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Жалобы на комментарии временно недоступны: оператор не активирован';
  END IF;

  SELECT mc.body, mc.author_id, mc.event_id, e.title, author.nickname, reporter.nickname
    INTO v_comment_body, v_author_id, v_event_id, v_match_title,
         v_author_nickname, v_reporter_nickname
  FROM public.match_comments mc
  JOIN public.events e ON e.id = mc.event_id
  JOIN public.profiles author ON author.id = mc.author_id
  JOIN public.profiles reporter ON reporter.id = me
  WHERE mc.id = p_comment_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Комментарий недоступен для жалобы';
  END IF;
  IF v_author_id = me THEN
    RAISE EXCEPTION 'Нельзя пожаловаться на собственный комментарий';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_author_id)
       OR (b.blocker_id = v_author_id AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Нельзя отправить жалобу из-за настроек блокировки';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(me::text || ':match_comment_reports', 0));
  SELECT count(*)::integer INTO v_count
  FROM public.match_comment_reports r
  WHERE r.reporter_id = me
    AND r.created_at >= now() - interval '24 hours';
  IF v_count >= 10 THEN
    RAISE EXCEPTION 'Лимит жалоб достигнут. Попробуй завтра';
  END IF;

  INSERT INTO public.match_comment_reports (
    comment_id, match_id, match_title, comment_author_id, author_nickname,
    comment_body, reporter_id, reporter_nickname, reason, details
  )
  VALUES (
    p_comment_id, v_event_id, v_match_title, v_author_id, v_author_nickname,
    v_comment_body, me, v_reporter_nickname, v_reason, v_details
  )
  ON CONFLICT (reporter_id, comment_id) WHERE comment_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_report_id;

  IF v_report_id IS NULL THEN
    RAISE EXCEPTION 'Ты уже отправлял жалобу на этот комментарий';
  END IF;

  RETURN v_report_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_match_comment_report(
  p_comment_id uuid,
  p_reason text,
  p_details text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_create_match_comment_report(
    p_comment_id, p_reason, p_details
  );
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_comment_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  report_id uuid,
  comment_id uuid,
  comment_exists boolean,
  match_id uuid,
  match_title text,
  comment_author_id uuid,
  author_nickname text,
  comment_body text,
  reporter_nickname text,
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
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Очередь доступна только назначенному взрослому оператору';
  END IF;
  IF p_status IS NOT NULL
     AND p_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый фильтр статуса';
  END IF;

  RETURN QUERY
  SELECT r.id, r.comment_id,
         (r.comment_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.match_comments mc WHERE mc.id = r.comment_id
         )),
         r.match_id, r.match_title, r.comment_author_id,
         r.author_nickname, r.comment_body, r.reporter_nickname, r.reason,
         r.details, r.status, r.created_at, r.moderator_note
  FROM public.match_comment_reports r
  WHERE p_status IS NULL OR r.status = p_status
  ORDER BY r.created_at ASC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_match_comment_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  report_id uuid,
  comment_id uuid,
  comment_exists boolean,
  match_id uuid,
  match_title text,
  comment_author_id uuid,
  author_nickname text,
  comment_body text,
  reporter_nickname text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  moderator_note text
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_match_comment_reports(p_status);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_report(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL,
  p_remove_comment boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_old_status text;
  v_comment_id uuid;
  v_note text := NULLIF(btrim(p_note), '');
  v_deleted integer := 0;
  v_action text;
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Решение доступно только назначенному взрослому оператору';
  END IF;
  IF p_new_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус жалобы';
  END IF;
  IF p_remove_comment AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Удаление комментария должно закрывать жалобу как решённую';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Заметка слишком длинная';
  END IF;

  SELECT r.status, r.comment_id
    INTO v_old_status, v_comment_id
  FROM public.match_comment_reports r
  WHERE r.id = p_report_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;

  IF p_remove_comment AND v_comment_id IS NOT NULL THEN
    DELETE FROM public.match_comments mc WHERE mc.id = v_comment_id;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
  END IF;

  UPDATE public.match_comment_reports
  SET status = p_new_status,
      moderator_id = me,
      moderator_note = v_note,
      resolved_at = CASE
        WHEN p_new_status IN ('resolved', 'dismissed') THEN now()
        ELSE NULL
      END
  WHERE id = p_report_id;

  v_action := CASE
    WHEN p_remove_comment AND v_deleted > 0 THEN 'comment_removed'
    WHEN p_remove_comment THEN 'comment_already_removed'
    ELSE 'status_change'
  END;

  INSERT INTO public.match_comment_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (p_report_id, me, v_action, v_old_status, p_new_status, v_note);
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_match_comment_report(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL,
  p_remove_comment boolean DEFAULT false
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_review_match_comment_report(
    p_report_id, p_new_status, p_note, p_remove_comment
  );
$wrapper$;

-- Include new comment reports in the existing moderator navigation count.
CREATE OR REPLACE FUNCTION private.iskra_rpc_count_new_reports()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_user_reports bigint;
  v_comment_reports bigint := 0;
BEGIN
  IF me IS NULL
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
  END IF;

  RETURN v_user_reports + v_comment_reports;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_create_match_comment_report(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_create_match_comment_report(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.create_match_comment_report(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_match_comment_report(uuid,text,text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_comment_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_comment_reports(text) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_comment_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_comment_reports(text) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_review_match_comment_report(uuid,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_match_comment_report(uuid,text,text,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.review_match_comment_report(uuid,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_match_comment_report(uuid,text,text,boolean) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_new_reports() TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_new_reports() TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
