REVOKE INSERT ON TABLE public.direct_messages FROM authenticated;
REVOKE INSERT (id, sender_id, recipient_id, body, read_at, created_at, deleted_at) ON TABLE public.direct_messages FROM authenticated;
GRANT INSERT (sender_id, recipient_id, body) ON TABLE public.direct_messages TO authenticated;

REVOKE INSERT, DELETE ON TABLE public.group_messages FROM authenticated;
REVOKE INSERT (id, group_id, sender_id, body, created_at) ON TABLE public.group_messages FROM authenticated;
GRANT INSERT (group_id, sender_id, body) ON TABLE public.group_messages TO authenticated;
DROP POLICY IF EXISTS gmsg_delete_sender ON public.group_messages;

REVOKE UPDATE ON TABLE public.blocks FROM authenticated;
REVOKE INSERT ON TABLE public.blocks FROM authenticated;
REVOKE INSERT (blocker_id, blocked_id, created_at) ON TABLE public.blocks FROM authenticated;
GRANT INSERT (blocker_id, blocked_id) ON TABLE public.blocks TO authenticated;
DROP POLICY IF EXISTS blocks_update_own ON public.blocks;
ALTER POLICY blocks_insert_own ON public.blocks
  WITH CHECK (blocker_id = (select auth.uid()) AND blocked_id <> (select auth.uid()));

REVOKE INSERT ON TABLE public.profiles FROM authenticated;
REVOKE INSERT (id, nickname, avatar_url, bio, interests, hidden_from_search, created_at, updated_at, school, grade, show_school, hidden_from_match, dm_privacy) ON TABLE public.profiles FROM authenticated;
DROP POLICY IF EXISTS profiles_insert_own ON public.profiles;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.matches FROM authenticated;

REVOKE UPDATE, DELETE ON TABLE public.group_message_reads FROM authenticated;
REVOKE INSERT ON TABLE public.group_message_reads FROM authenticated;
REVOKE INSERT (message_id, user_id, read_at) ON TABLE public.group_message_reads FROM authenticated;
GRANT INSERT (message_id, user_id) ON TABLE public.group_message_reads TO authenticated;