/*
# Audit fixes: realtime chat publication, function hardening, missing indexes

1. Realtime (critical bug fix)
- Both realtime publications existed but contained NO tables, so `postgres_changes`
  subscriptions in the app never received events and live chat did not update.
- Add `public.direct_messages` and `public.group_messages` to the standard
  `supabase_realtime` publication. RLS is enabled on both tables, so realtime
  delivers rows only to participants (Supabase enforces RLS on realtime).

2. Security hardening (functions)
- Revoke EXECUTE from `anon` on helper SECURITY DEFINER functions that are only
  meant to run inside RLS policies for signed-in users (prevents anonymous
  probing of relationships: "did A match B", "did A message B"):
  has_block, has_match, has_prior_dm, get_dm_privacy.
- Revoke EXECUTE on `handle_new_user` (auth signup trigger) from PUBLIC, anon and
  authenticated — it must only fire from the trigger, never be callable via RPC.
- Keep EXECUTE for `authenticated` on the four helper functions (required for
  RLS policy evaluation) and on `check_nickname_available` (called during signup).

3. Security hardening (privileges)
- Revoke the erroneous table-level DELETE grant on `profiles` from authenticated
  (profiles are never deleted by users; policy set already forbids it, this
  removes the misleading grant).

4. Performance (indexes)
- Add indexes for all foreign keys reported missing them by the linter:
  blocks(blocked_id), group_invitations(invitee_id/inviter_id),
  group_members(user_id), group_message_reads(user_id),
  group_messages(sender_id), groups(created_by),
  report_logs(report_id/moderator_id), reports(reporter_id/reported_id/moderator_id).

Nothing is dropped or destroyed; all changes are additive or privilege revocations.
*/

-- 1. Realtime publication
ALTER PUBLICATION supabase_realtime ADD TABLE public.direct_messages;
ALTER PUBLICATION supabase_realtime ADD TABLE public.group_messages;

-- 2. Function hardening
REVOKE EXECUTE ON FUNCTION public.has_block(uuid, uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.has_match(uuid, uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.has_prior_dm(uuid, uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.get_dm_privacy(uuid) FROM anon;

REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- 3. Privileges
REVOKE DELETE ON public.profiles FROM authenticated;

-- 4. Indexes
CREATE INDEX IF NOT EXISTS idx_blocks_blocked ON public.blocks(blocked_id);
CREATE INDEX IF NOT EXISTS idx_group_invitations_invitee ON public.group_invitations(invitee_id);
CREATE INDEX IF NOT EXISTS idx_group_invitations_inviter ON public.group_invitations(inviter_id);
CREATE INDEX IF NOT EXISTS idx_group_members_user ON public.group_members(user_id);
CREATE INDEX IF NOT EXISTS idx_group_message_reads_user ON public.group_message_reads(user_id);
CREATE INDEX IF NOT EXISTS idx_group_messages_sender ON public.group_messages(sender_id);
CREATE INDEX IF NOT EXISTS idx_groups_created_by ON public.groups(created_by);
CREATE INDEX IF NOT EXISTS idx_report_logs_report ON public.report_logs(report_id);
CREATE INDEX IF NOT EXISTS idx_report_logs_moderator ON public.report_logs(moderator_id);
CREATE INDEX IF NOT EXISTS idx_reports_reporter ON public.reports(reporter_id);
CREATE INDEX IF NOT EXISTS idx_reports_reported ON public.reports(reported_id);
CREATE INDEX IF NOT EXISTS idx_reports_moderator ON public.reports(moderator_id);
