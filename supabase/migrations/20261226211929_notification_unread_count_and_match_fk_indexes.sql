-- Iskra: exact unread notification counts and missing foreign-key indexes.
-- Keep counts server-side and scope every result to auth.uid().

CREATE INDEX IF NOT EXISTS events_cancelled_by_idx
  ON public.events (cancelled_by);
CREATE INDEX IF NOT EXISTS match_notifications_match_id_idx
  ON public.match_notifications (match_id);
CREATE INDEX IF NOT EXISTS match_report_logs_moderator_id_idx
  ON public.match_report_logs (moderator_id);
CREATE INDEX IF NOT EXISTS match_report_logs_report_id_idx
  ON public.match_report_logs (report_id);
CREATE INDEX IF NOT EXISTS match_reports_match_creator_id_idx
  ON public.match_reports (match_creator_id);
CREATE INDEX IF NOT EXISTS match_reports_match_id_idx
  ON public.match_reports (match_id);
CREATE INDEX IF NOT EXISTS match_reports_moderator_id_idx
  ON public.match_reports (moderator_id);

CREATE OR REPLACE FUNCTION private.iskra_rpc_count_my_unread_match_notifications()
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

  SELECT count(*)::bigint
    INTO v_count
  FROM public.match_notifications n
  WHERE n.user_id = me
    AND n.read_at IS NULL;

  RETURN COALESCE(v_count, 0);
END;
$function$;

CREATE OR REPLACE FUNCTION public.count_my_unread_match_notifications()
RETURNS bigint
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_count_my_unread_match_notifications();
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_my_unread_match_notifications()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_my_unread_match_notifications()
  TO authenticated;

REVOKE ALL ON FUNCTION public.count_my_unread_match_notifications()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_my_unread_match_notifications()
  TO authenticated;

NOTIFY pgrst, 'reload schema';
