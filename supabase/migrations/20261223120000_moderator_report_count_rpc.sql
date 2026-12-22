-- Return only a count, not the full moderator report queue.
-- This keeps the navigation badge small and independently role-checked.
CREATE OR REPLACE FUNCTION private.iskra_rpc_count_new_reports()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  is_mod boolean;
  report_count bigint;
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT (auth.jwt() -> 'app_metadata' ->> 'role' = 'moderator')
    INTO is_mod;
  IF NOT COALESCE(is_mod, false) THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;

  SELECT count(*) INTO report_count
  FROM public.reports
  WHERE status IN ('new', 'open');

  RETURN report_count;
END;
$function$;

CREATE OR REPLACE FUNCTION public.count_new_reports()
RETURNS bigint
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_count_new_reports();
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_new_reports() TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.count_new_reports() TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
