CREATE OR REPLACE FUNCTION public.verify_recent_account_deletion_session(
  p_user_id uuid,
  p_session_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  -- This helper is called only by the delete-account Edge Function using
  -- the service-role JWT. It must not become a general session-inspection API.
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'service_role' THEN
    RAISE EXCEPTION 'Недостаточно прав';
  END IF;

  IF p_user_id IS NULL OR p_session_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM auth.sessions s
    WHERE s.id = p_session_id
      AND s.user_id = p_user_id
      AND s.created_at >= now() - interval '10 minutes'
      AND s.created_at <= now() + interval '1 minute'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.verify_recent_account_deletion_session(uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_recent_account_deletion_session(uuid, uuid)
  TO service_role;
