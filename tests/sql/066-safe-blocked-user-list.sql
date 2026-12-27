-- Regression coverage for the caller-scoped blocked-user display RPC.
BEGIN;

DO $test$
DECLARE
  v_actor uuid := '00000000-0000-4000-8000-000000000099'::uuid;
  v_private oid := to_regprocedure('private.iskra_rpc_list_my_blocked_users()');
  v_public oid := to_regprocedure('public.list_my_blocked_users()');
  v_public_is_definer boolean;
  v_count bigint;
BEGIN
  -- A signed-in synthetic JWT must always correspond to a real disposable
  -- Auth identity. The surrounding transaction removes the fixture.
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    '00000000-0000-4000-8000-000000000099'::uuid,
    'authenticated',
    'authenticated',
    'blocked-list-' || '00000000-0000-4000-8000-000000000099' || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'blocked_list_' || substr('00000000-0000-4000-8000-000000000099', 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(),
    now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (
    '00000000-0000-4000-8000-000000000199'::uuid,
    v_actor, now(), now()
  );

  IF v_private IS NULL OR v_public IS NULL THEN
    RAISE EXCEPTION 'Blocked-user RPCs are missing';
  END IF;

  IF NOT has_function_privilege('authenticated', v_private, 'EXECUTE')
     OR has_function_privilege('anon', v_private, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Blocked-user RPC grants are incorrect';
  END IF;

  SELECT p.prosecdef INTO v_public_is_definer
  FROM pg_proc p WHERE p.oid = v_public;

  IF v_public_is_definer IS TRUE THEN
    RAISE EXCEPTION 'Public blocked-user wrapper must remain SECURITY INVOKER';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private
      AND p.prosecdef IS TRUE
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Private blocked-user implementation must be SECURITY DEFINER with empty search_path';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', v_actor,
      'role', 'authenticated',
      'session_id', '00000000-0000-4000-8000-000000000199'::uuid,
      'app_metadata', '{}'::json
    )::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
  EXECUTE 'SELECT count(*) FROM public.list_my_blocked_users()' INTO v_count;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Synthetic caller unexpectedly received unrelated block rows';
  END IF;
END;
$test$;

ROLLBACK;
