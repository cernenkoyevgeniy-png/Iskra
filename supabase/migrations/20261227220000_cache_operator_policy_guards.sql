-- Cache stable active-session and appointed-operator checks as InitPlans.
-- Authorization semantics remain unchanged: only the verified operator can
-- use the legacy global report queue; ordinary users retain own-report access.
BEGIN;

DROP POLICY IF EXISTS "reports_select_own" ON public.reports;
CREATE POLICY "reports_select_own"
  ON public.reports
  FOR SELECT
  TO authenticated
  USING (
    (SELECT private.is_current_user_active())
    AND (
      reporter_id = (SELECT auth.uid())
      OR (SELECT private.is_verified_safety_operator())
    )
  );

DROP POLICY IF EXISTS "reports_update_moderator" ON public.reports;
CREATE POLICY "reports_update_moderator"
  ON public.reports
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT private.is_current_user_active())
    AND (SELECT private.is_verified_safety_operator())
  )
  WITH CHECK (
    (SELECT private.is_current_user_active())
    AND (SELECT private.is_verified_safety_operator())
  );

DROP POLICY IF EXISTS "rlog_select_moderator" ON public.report_logs;
CREATE POLICY "rlog_select_moderator"
  ON public.report_logs
  FOR SELECT
  TO authenticated
  USING (
    (SELECT private.is_current_user_active())
    AND (SELECT private.is_verified_safety_operator())
  );

DROP POLICY IF EXISTS "rlog_insert_moderator" ON public.report_logs;
CREATE POLICY "rlog_insert_moderator"
  ON public.report_logs
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT private.is_current_user_active())
    AND (SELECT private.is_verified_safety_operator())
  );

COMMENT ON POLICY "reports_select_own" ON public.reports IS
  'Reporters can read their own reports; only the assigned verified safety operator can read the global moderation queue. Stable guards are cached as InitPlans.';
COMMENT ON POLICY "reports_update_moderator" ON public.reports IS
  'Only the assigned verified adult Safety Operator may update reports; browser UPDATE column grants remain revoked. Stable guards are cached as InitPlans.';
COMMENT ON POLICY "rlog_select_moderator" ON public.report_logs IS
  'Only the assigned verified adult Safety Operator can read moderation audit history. Stable guards are cached as InitPlans.';
COMMENT ON POLICY "rlog_insert_moderator" ON public.report_logs IS
  'Only the assigned verified adult Safety Operator is allowed by RLS; direct browser INSERT privileges remain revoked. Stable guards are cached as InitPlans.';

NOTIFY pgrst, 'reload schema';
COMMIT;
