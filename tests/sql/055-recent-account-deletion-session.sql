-- Regression checks for session-bound account deletion reauthentication.
-- Run against an isolated Supabase test project. The test is read-only and rolls back.
BEGIN;

DO $$
DECLARE
  v_function regprocedure :=
    'public.verify_recent_account_deletion_session(uuid,uuid)'::regprocedure;
  v_user_id uuid;
  v_session_id uuid;
  v_denied boolean := false;
BEGIN
  IF has_function_privilege('anon', v_function, 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must not execute the recent-session verifier';
  END IF;

  IF has_function_privilege('authenticated', v_function, 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated must not execute the recent-session verifier';
  END IF;

  IF NOT has_function_privilege('service_role', v_function, 'EXECUTE') THEN
    RAISE EXCEPTION 'service_role must execute the recent-session verifier';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = v_function
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'the verifier must be SECURITY DEFINER with an empty search_path';
  END IF;

  -- A non-existent session must never authorize deletion.
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);
  IF public.verify_recent_account_deletion_session(
    '00000000-0000-4000-8000-000000000001'::uuid,
    '00000000-0000-4000-8000-000000000002'::uuid
  ) THEN
    RAISE EXCEPTION 'a non-existent session was accepted';
  END IF;

  -- Where a genuinely recent session exists, the exact user/session pair must pass.
  SELECT s.user_id, s.id
    INTO v_user_id, v_session_id
  FROM auth.sessions s
  WHERE s.created_at >= now() - interval '10 minutes'
    AND s.created_at <= now() + interval '1 minute'
  ORDER BY s.created_at DESC
  LIMIT 1;

  IF FOUND AND NOT public.verify_recent_account_deletion_session(v_user_id, v_session_id) THEN
    RAISE EXCEPTION 'a recent matching session was rejected';
  END IF;

  -- The function must reject calls whose request JWT is not service_role.
  PERFORM set_config('request.jwt.claims', '{"role":"authenticated"}', true);
  BEGIN
    PERFORM public.verify_recent_account_deletion_session(
      '00000000-0000-4000-8000-000000000001'::uuid,
      '00000000-0000-4000-8000-000000000002'::uuid
    );
  EXCEPTION WHEN OTHERS THEN
    v_denied := true;
  END;

  IF NOT v_denied THEN
    RAISE EXCEPTION 'non-service role call was not rejected';
  END IF;
END;
$$;

ROLLBACK;
