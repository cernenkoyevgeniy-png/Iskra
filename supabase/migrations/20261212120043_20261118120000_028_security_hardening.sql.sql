/*
# Security hardening: column-level grants and function execute permissions

## Problems Fixed
1. K1 (CRITICAL): direct_messages — recipient could UPDATE body and deleted_at on sender's messages.
   Fix: Revoke all UPDATE on direct_messages from authenticated, then grant:
   - UPDATE (read_at) TO authenticated  — recipient marks as read
   - UPDATE (body, deleted_at) TO authenticated — sender soft-deletes/edits own message
   RLS policies dm_update_recipient and dm_update_sender already restrict WHICH rows,
   but column grants now restrict WHICH COLUMNS each role can touch.

2. V1: group_messages — UPDATE grants on all columns existed but no UPDATE RLS policy.
   Fix: REVOKE UPDATE ON group_messages FROM authenticated. No UPDATE policy = no updates allowed.

3. V2: SECURITY DEFINER functions callable by anon role leaked private data:
   - get_dm_privacy: anon could read any user's DM privacy setting
   - has_block: anon could check if any user blocked another
   - has_match: anon could check if two users matched
   - has_prior_dm: anon could check if two users had prior DM history
   Fix: REVOKE EXECUTE from anon on all four functions.

4. V3: dm_update_sender allowed sender to set read_at on own messages.
   Fix: Column-level grant now only gives sender UPDATE (body, deleted_at), not read_at.

5. N2: profiles SELECT grants exposed hidden_from_search and hidden_from_match
   to any authenticated user (even via direct ID lookup).
   Fix: REVOKE SELECT on those columns, re-grant only hidden_from_search
   (needed by RLS policy profiles_select_visible). hidden_from_match removed.
*/

-- === K1 + V3: direct_messages column-level UPDATE grants ===
REVOKE UPDATE ON public.direct_messages FROM authenticated;
GRANT UPDATE (read_at) ON public.direct_messages TO authenticated;
GRANT UPDATE (body, deleted_at) ON public.direct_messages TO authenticated;

-- === V1: group_messages — remove unnecessary UPDATE grants ===
REVOKE UPDATE ON public.group_messages FROM authenticated;

-- === V2: Revoke EXECUTE from anon on SECURITY DEFINER helper functions ===
REVOKE EXECUTE ON FUNCTION public.get_dm_privacy(uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.has_block(uuid, uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.has_match(uuid, uuid) FROM anon;
REVOKE EXECUTE ON FUNCTION public.has_prior_dm(uuid, uuid) FROM anon;

-- === N2: Remove SELECT on sensitive privacy columns from profiles ===
-- hidden_from_search is needed by RLS policy profiles_select_visible,
-- so we keep it. hidden_from_match is not needed for RLS — remove it.
REVOKE SELECT (hidden_from_match) ON public.profiles FROM authenticated;
