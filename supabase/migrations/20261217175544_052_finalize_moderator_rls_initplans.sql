-- Iskra 052 — finish RLS initplan optimization for moderator checks.
-- Evaluate the JWT once as the initplan, then extract app_metadata.role from
-- the cached JWT value. This preserves the trusted app_metadata authorization.

ALTER POLICY reports_select_own ON public.reports
USING (
  reporter_id = (SELECT auth.uid())
  OR ((SELECT auth.jwt()) -> 'app_metadata' ->> 'role') = 'moderator'
);

ALTER POLICY rlog_select_moderator ON public.report_logs
USING (
  ((SELECT auth.jwt()) -> 'app_metadata' ->> 'role') = 'moderator'
);
