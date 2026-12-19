-- Regression checks for private helper oracle reduction.
-- Run against an isolated Supabase test project. Changes are rolled back.
BEGIN;

DO $$
DECLARE
  v_actor uuid;
  v_other uuid;
  v_policy text;
  v_definition text;
BEGIN
  SELECT id INTO v_actor FROM auth.users ORDER BY id LIMIT 1;
  SELECT id INTO v_other FROM auth.users WHERE id <> v_actor ORDER BY id LIMIT 1;
  IF v_actor IS NULL OR v_other IS NULL THEN
    RAISE EXCEPTION 'two disposable auth users are required';
  END IF;

  IF has_function_privilege('authenticated', 'private.get_dm_privacy(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.has_match(uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.has_prior_dm(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'direct client execution of cross-user helper oracles must be revoked';
  END IF;

  IF NOT has_function_privilege('authenticated', 'private.can_send_direct_message(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated users need the scoped direct-message policy helper';
  END IF;

  IF NOT has_function_privilege('authenticated', 'private.has_block(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated policies need the caller-scoped block helper';
  END IF;

  SELECT pg_get_functiondef('private.has_block(uuid,uuid)'::regprocedure)
  INTO v_definition;
  IF position('auth.uid()' in v_definition) = 0
     OR position('IS DISTINCT FROM' in v_definition) = 0 THEN
    RAISE EXCEPTION 'has_block must require at least one endpoint to be the caller';
  END IF;

  SELECT pg_get_functiondef('private.can_send_direct_message(uuid)'::regprocedure)
  INTO v_definition;
  IF position('auth.uid()' in v_definition) = 0
     OR position('private.has_block' in v_definition) = 0
     OR position('private.has_match' in v_definition) = 0
     OR position('private.has_prior_dm' in v_definition) = 0 THEN
    RAISE EXCEPTION 'scoped DM helper must enforce caller, block and recipient privacy checks';
  END IF;

  SELECT with_check INTO v_policy
  FROM pg_policies
  WHERE schemaname = 'public'
    AND tablename = 'direct_messages'
    AND policyname = 'dm_insert_own';
  IF v_policy IS NULL
     OR position('private.can_send_direct_message' in v_policy) = 0
     OR position('private.get_dm_privacy' in v_policy) > 0
     OR position('private.has_match' in v_policy) > 0
     OR position('private.has_prior_dm' in v_policy) > 0 THEN
    RAISE EXCEPTION 'DM insert policy must call only the scoped helper';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'private.has_block(uuid,uuid)'::regprocedure
      AND (NOT p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'has_block must be SECURITY DEFINER with empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'private.can_send_direct_message(uuid)'::regprocedure
      AND (NOT p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'can_send_direct_message must be SECURITY DEFINER with empty search_path';
  END IF;

  -- Direct probing of an unrelated pair must not return cross-user block state.
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_actor,'role','authenticated')::text,
    true
  );
  IF private.has_block(v_other, '00000000-0000-4000-8000-000000000099'::uuid) THEN
    RAISE EXCEPTION 'has_block returned a result for a pair unrelated to the caller';
  END IF;
END;
$$;

ROLLBACK;
