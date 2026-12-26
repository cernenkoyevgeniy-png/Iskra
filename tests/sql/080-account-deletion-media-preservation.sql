-- ISKRA 080: account deletion must retain all match-media awaiting moderation.
-- The service-role-only helper must not be callable by browser roles.
BEGIN;

DO $test$
DECLARE
  v_function oid := to_regprocedure('public.list_account_deletion_protected_media_paths()');
  v_definition text;
BEGIN
  IF v_function IS NULL THEN
    RAISE EXCEPTION 'Account-deletion media preservation RPC is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = v_function
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Media preservation RPC must be SECURITY DEFINER with an empty search_path';
  END IF;

  IF has_function_privilege('anon', v_function, 'EXECUTE')
     OR has_function_privilege('authenticated', v_function, 'EXECUTE')
     OR NOT has_function_privilege('service_role', v_function, 'EXECUTE') THEN
    RAISE EXCEPTION 'Media preservation RPC must be executable only by service_role';
  END IF;

  v_definition := lower(pg_get_functiondef(v_function));
  IF position('public.match_comment_reports' IN v_definition) = 0
     OR position('comment_image_cleaned_at is null' IN v_definition) = 0
     OR position('status <> ''dismissed''' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Active or uncleaned reported images must be retained';
  END IF;

  IF position('private.iskra_rejected_match_image_cleanup' IN v_definition) = 0
     OR position('cleaned_at is null' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Rejected images awaiting operator cleanup must be retained';
  END IF;

  IF position('union' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'All retention queues must be combined';
  END IF;
END;
$test$;

ROLLBACK;
