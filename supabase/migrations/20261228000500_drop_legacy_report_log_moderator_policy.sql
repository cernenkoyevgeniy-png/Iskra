-- ISKRA 02744000: remove the original JWT-only report audit INSERT policy.
-- Migration 20261219204155 created this policy under the name
-- report_logs_insert_moderator. The later operator-ledger migration added a
-- replacement under rlog_insert_moderator but did not remove the old name.
-- Direct authenticated INSERT grants were already revoked; audit rows are
-- written atomically by the protected SECURITY DEFINER report RPC.
BEGIN;

DROP POLICY IF EXISTS report_logs_insert_moderator
  ON public.report_logs;

-- No direct browser INSERT policy is required: protected RPCs write the
-- immutable audit record after checking the live owner-controlled assignment.
COMMENT ON POLICY rlog_insert_moderator ON public.report_logs IS
  'Legacy direct INSERT policy has been removed. Browser INSERT privileges remain revoked; protected moderation RPCs write audit entries atomically.';

COMMIT;
