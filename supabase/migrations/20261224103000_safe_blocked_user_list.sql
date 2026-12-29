-- Return only the caller's own blocked accounts with minimal display fields.
-- This avoids exposing the profiles table while making the block list usable.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_blocked_users()
RETURNS TABLE (
  id uuid,
  nickname text,
  avatar_url text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT
    b.blocked_id,
    COALESCE(NULLIF(btrim(p.nickname), ''), 'Удалённый пользователь')::text,
    p.avatar_url,
    b.created_at
  FROM public.blocks b
  LEFT JOIN public.profiles p ON p.id = b.blocked_id
  WHERE b.blocker_id = me
  ORDER BY b.created_at DESC
  LIMIT 200;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_blocked_users()
RETURNS TABLE (
  id uuid,
  nickname text,
  avatar_url text,
  created_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_my_blocked_users();
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_blocked_users() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_blocked_users() TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.list_my_blocked_users() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_blocked_users() TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
