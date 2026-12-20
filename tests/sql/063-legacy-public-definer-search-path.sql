-- Verify that public SECURITY DEFINER functions have pinned empty search_path
-- and are not directly executable by client roles.
BEGIN;

DO $test$
DECLARE
  v record;
  v_trigger_count integer;
  v_expected text[] := ARRAY[
    'check_nickname_available',
    'get_dm_privacy',
    'handle_new_user',
    'has_block',
    'has_match',
    'has_prior_dm',
    'is_group_admin',
    'is_group_member'
  ];
  v_seen text[];
BEGIN
  FOR v IN
    SELECT p.oid,p.proname,p.proconfig,
      has_function_privilege('anon',p.oid,'EXECUTE') anon_exec,
      has_function_privilege('authenticated',p.oid,'EXECUTE') auth_exec,
      has_function_privilege('service_role',p.oid,'EXECUTE') service_exec
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.prosecdef
  LOOP
    IF NOT (COALESCE(v.proconfig,ARRAY[]::text[]) @> ARRAY['search_path=""']) THEN
      RAISE EXCEPTION 'Public SECURITY DEFINER function % has unsafe search_path: %',v.proname,v.proconfig;
    END IF;
    IF v.anon_exec OR v.auth_exec OR NOT v.service_exec THEN
      RAISE EXCEPTION 'Public SECURITY DEFINER function % has unexpected ACL (anon %, authenticated %, service_role %)',v.proname,v.anon_exec,v.auth_exec,v.service_exec;
    END IF;
  END LOOP;

  SELECT array_agg(p.proname ORDER BY p.proname)
    INTO v_seen
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname=ANY(v_expected)
    AND p.prosecdef;

  IF COALESCE(array_length(v_seen,1),0) <> array_length(v_expected,1) THEN
    RAISE EXCEPTION 'Expected all eight legacy SECURITY DEFINER helpers to exist; found %',v_seen;
  END IF;

  SELECT count(*) INTO v_trigger_count
  FROM pg_trigger t
  WHERE NOT t.tgisinternal
    AND t.tgfoid='public.handle_new_user()'::regprocedure
    AND t.tgrelid='auth.users'::regclass;

  IF v_trigger_count <> 1 THEN
    RAISE EXCEPTION 'Auth user creation trigger no longer points to public.handle_new_user()';
  END IF;
END;
$test$;

ROLLBACK;
