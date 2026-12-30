-- ISKRA 02742000: close the remaining legacy user-report RPC paths.
-- Moderator metadata is not an authorization source. Every global report
-- read, decision and badge count requires the active owner-controlled operator
-- appointment and the current Auth session.
BEGIN;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_reports(
  p_status text DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  reporter_id uuid,
  reported_id uuid,
  reason text,
  status text,
  created_at timestamptz,
  moderator_id uuid,
  resolved_at timestamptz,
  moderator_note text,
  reporter_nick text,
  reported_nick text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для назначенного взрослого оператора';
  END IF;

  RETURN QUERY
  SELECT
    r.id,
    r.reporter_id,
    r.reported_id,
    r.reason,
    r.status,
    r.created_at,
    r.moderator_id,
    r.resolved_at,
    r.moderator_note,
    reporter.nickname AS reporter_nick,
    reported.nickname AS reported_nick
  FROM public.reports r
  LEFT JOIN public.profiles reporter ON reporter.id = r.reporter_id
  LEFT JOIN public.profiles reported ON reported.id = r.reported_id
  WHERE (p_status IS NULL OR p_status = '' OR r.status = p_status)
  ORDER BY r.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_update_report_status(
  p_report_id uuid,
  p_new_status text,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_old_status text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для назначенного взрослого оператора';
  END IF;

  IF p_new_status IS NULL
     OR p_new_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус';
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 1000 THEN
    RAISE EXCEPTION 'Заметка не должна превышать 1000 символов';
  END IF;

  SELECT r.status
    INTO v_old_status
  FROM public.reports r
  WHERE r.id = p_report_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;

  UPDATE public.reports
  SET status = p_new_status,
      moderator_id = me,
      moderator_note = v_note,
      resolved_at = CASE
        WHEN p_new_status IN ('resolved', 'dismissed') THEN now()
        ELSE NULL
      END
  WHERE id = p_report_id;

  INSERT INTO public.report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  ) VALUES (
    p_report_id, me, 'status_change', v_old_status, p_new_status, v_note
  );
END;
$function$;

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
  IF me IS NULL OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Доступ только для назначенного взрослого оператора';
  END IF;

  SELECT count(*) INTO v_user_reports
  FROM public.reports r
  WHERE r.status IN ('new', 'open');

  SELECT count(*) INTO v_comment_reports
  FROM public.match_comment_reports r
  WHERE r.status = 'new';

  SELECT count(*) INTO v_match_reports
  FROM public.match_reports r
  WHERE r.status = 'new';

  RETURN v_user_reports + v_comment_reports + v_match_reports;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_reports(text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_reports(text)
  TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_update_report_status(uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_update_report_status(uuid, text, text)
  TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_new_reports()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_new_reports()
  TO authenticated;

COMMENT ON FUNCTION private.iskra_rpc_list_reports(text) IS
  'Global user-report queue requires a live, owner-controlled Safety Operator appointment; moderator JWT metadata alone is never sufficient.';
COMMENT ON FUNCTION private.iskra_rpc_update_report_status(uuid, text, text) IS
  'User-report decisions require a live, owner-controlled Safety Operator appointment and retain an audit-log entry.';
COMMENT ON FUNCTION private.iskra_rpc_count_new_reports() IS
  'Global moderation badge count is visible only to the currently appointed Safety Operator.';

NOTIFY pgrst, 'reload schema';
COMMIT;
