
-- Moderator report updates can use caller privileges when writes are restricted by RLS.
GRANT SELECT (id,status) ON public.reports TO authenticated;
GRANT UPDATE (status,moderator_id,resolved_at,moderator_note)
ON public.reports TO authenticated;
GRANT INSERT (report_id,moderator_id,action,previous_status,new_status,note)
ON public.report_logs TO authenticated;

DROP POLICY IF EXISTS reports_update_moderator ON public.reports;
CREATE POLICY reports_update_moderator
ON public.reports
FOR UPDATE
TO authenticated
USING ((SELECT auth.jwt() -> 'app_metadata' ->> 'role') = 'moderator')
WITH CHECK ((SELECT auth.jwt() -> 'app_metadata' ->> 'role') = 'moderator');

DROP POLICY IF EXISTS report_logs_insert_moderator ON public.report_logs;
CREATE POLICY report_logs_insert_moderator
ON public.report_logs
FOR INSERT
TO authenticated
WITH CHECK ((SELECT auth.jwt() -> 'app_metadata' ->> 'role') = 'moderator');

ALTER FUNCTION public.update_report_status(uuid, text, text) SECURITY INVOKER;
ALTER FUNCTION public.update_report_status(uuid, text, text) SET search_path = '';
