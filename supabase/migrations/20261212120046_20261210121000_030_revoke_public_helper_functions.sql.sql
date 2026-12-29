/*
# Revoke PUBLIC execute on RLS helper functions

1. Security changes
- The four SECURITY DEFINER helpers used inside RLS policies still had the
  default PUBLIC grant, which kept them callable by anonymous visitors.
- Revoke EXECUTE FROM PUBLIC, then grant EXECUTE explicitly to authenticated
  (policies run with the querying role's privileges, so authenticated must
  retain execute).

2. Note
- `check_nickname_available` intentionally stays callable by anon: it is used
  during sign-up, before a user exists. It only returns a boolean.
*/

REVOKE EXECUTE ON FUNCTION public.has_block(uuid, uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.has_match(uuid, uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.has_prior_dm(uuid, uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_dm_privacy(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.has_block(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_match(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_prior_dm(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_dm_privacy(uuid) TO authenticated;
