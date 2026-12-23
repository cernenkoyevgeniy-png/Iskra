-- Supabase access tokens can remain cryptographically valid until expiry
-- after an Auth user is deleted. Do not let such a stale JWT create, mutate,
-- or remove avatar objects for an account that no longer exists.

CREATE OR REPLACE FUNCTION private.is_current_user_active()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
     AND EXISTS (
       SELECT 1
       FROM auth.users u
       WHERE u.id = auth.uid()
     );
$function$;

REVOKE ALL ON FUNCTION private.is_current_user_active() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_user_active() TO authenticated;

ALTER POLICY avatars_insert_own ON storage.objects
  WITH CHECK (
    bucket_id = 'avatars'
    AND path_tokens[1] = (select auth.uid())::text
    AND ((metadata ->> 'mimetype') ~~ 'image/%'::text)
    AND COALESCE((metadata ->> 'size')::bigint, 0::bigint) <= 2097152
    AND (select private.is_current_user_active())
  );

ALTER POLICY avatars_update_own ON storage.objects
  USING (
    bucket_id = 'avatars'
    AND path_tokens[1] = (select auth.uid())::text
    AND (select private.is_current_user_active())
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND path_tokens[1] = (select auth.uid())::text
    AND ((metadata ->> 'mimetype') ~~ 'image/%'::text)
    AND COALESCE((metadata ->> 'size')::bigint, 0::bigint) <= 2097152
    AND (select private.is_current_user_active())
  );

ALTER POLICY avatars_delete_own ON storage.objects
  USING (
    bucket_id = 'avatars'
    AND path_tokens[1] = (select auth.uid())::text
    AND (select private.is_current_user_active())
  );
