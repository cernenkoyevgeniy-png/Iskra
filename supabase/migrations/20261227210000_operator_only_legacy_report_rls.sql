-- ISKRA: legacy report tables must follow the appointed operator role,
-- not the broad moderator JWT claim shared with the independent appeal reviewer.
BEGIN;

DROP POLICY IF EXISTS "reports_select_own" ON public.reports;
CREATE POLICY "reports_select_own"
  ON public.reports
  FOR SELECT
  TO authenticated
  USING (
    private.is_current_user_active()
    AND (
      reporter_id = auth.uid()
      OR private.is_verified_safety_operator()
    )
  );

DROP POLICY IF EXISTS "reports_update_moderator" ON public.reports;
CREATE POLICY "reports_update_moderator"
  ON public.reports
  FOR UPDATE
  TO authenticated
  USING (private.is_current_user_active() AND private.is_verified_safety_operator())
  WITH CHECK (private.is_current_user_active() AND private.is_verified_safety_operator());

DROP POLICY IF EXISTS "rlog_select_moderator" ON public.report_logs;
CREATE POLICY "rlog_select_moderator"
  ON public.report_logs
  FOR SELECT
  TO authenticated
  USING (private.is_current_user_active() AND private.is_verified_safety_operator());

DROP POLICY IF EXISTS "rlog_insert_moderator" ON public.report_logs;
CREATE POLICY "rlog_insert_moderator"
  ON public.report_logs
  FOR INSERT
  TO authenticated
  WITH CHECK (private.is_current_user_active() AND private.is_verified_safety_operator());

COMMENT ON POLICY "reports_select_own" ON public.reports IS
  'Reporters can read their own reports; only the assigned verified safety operator can read the global moderation queue.';
COMMENT ON POLICY "reports_update_moderator" ON public.reports IS
  'Only the assigned verified adult Safety Operator may update reports; browser UPDATE column grants remain revoked.';
COMMENT ON POLICY "rlog_select_moderator" ON public.report_logs IS
  'Only the assigned verified adult Safety Operator can read moderation audit history.';
COMMENT ON POLICY "rlog_insert_moderator" ON public.report_logs IS
  'Only the assigned verified adult Safety Operator is allowed by RLS; direct browser INSERT privileges remain revoked.';

COMMIT;
