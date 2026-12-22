-- Verify that only moderator sessions can retrieve the aggregate report count.
BEGIN;

DO $test$
DECLARE
  v_private oid := to_regprocedure('private.iskra_rpc_count_new_reports()');
  v_public oid := to_regprocedure('public.count_new_reports()');
  v_public_is_definer boolean;
  v_count bigint;
  v_failed boolean := false;
BEGIN
  IF v_private IS NULL OR v_public IS NULL THEN
    RAISE EXCEPTION 'Report counter RPCs are missing';
  END IF;

  IF NOT has_function_privilege('authenticated', v_private, 'EXECUTE')
     OR has_function_privilege('anon', v_private, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Report counter RPC grants are incorrect';
  END IF;

  SELECT p.prosecdef INTO v_public_is_definer
  FROM pg_proc p WHERE p.oid = v_public;
  IF v_public_is_definer IS TRUE THEN
    RAISE EXCEPTION 'Public report counter wrapper must remain SECURITY INVOKER';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private
      AND p.prosecdef IS TRUE
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Private counter implementation must be SECURITY DEFINER with empty search_path';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-000000000099',
      'role', 'authenticated',
      'app_metadata', json_build_object('role', 'moderator')
    )::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.count_new_reports() INTO v_count;
  IF v_count IS NULL OR v_count < 0 THEN
    RAISE EXCEPTION 'Moderator report count is invalid';
  END IF;

  EXECUTE 'RESET ROLE';
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-000000000099',
      'role', 'authenticated',
      'app_metadata', json_build_object('role', 'user')
    )::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.count_new_reports();
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'Non-moderator unexpectedly retrieved the report count';
  END IF;
END;
$test$;

ROLLBACK;
