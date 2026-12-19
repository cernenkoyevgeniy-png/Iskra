-- Regression checks for server-side abuse throttling.
-- Run against an isolated Supabase test project. This test is read-only and rolls back.
BEGIN;

DO $$
DECLARE
  v_constraint text;
  v_function text;
  v_trigger_count integer;
BEGIN
  SELECT pg_get_constraintdef(oid)
  INTO v_constraint
  FROM pg_constraint
  WHERE conrelid = 'private.user_activity_rate_limits'::regclass
    AND conname = 'user_activity_rate_limits_action_check';

  IF v_constraint IS NULL
     OR position('group_create' in v_constraint) = 0
     OR position('group_invitation' in v_constraint) = 0
     OR position('group_join' in v_constraint) = 0
     OR position('match_swipe' in v_constraint) = 0 THEN
    RAISE EXCEPTION 'rate-limit action constraint is missing new action types';
  END IF;

  SELECT pg_get_functiondef(
    'private.enforce_user_activity_rate_limit()'::regprocedure
  ) INTO v_function;

  IF position('group_create' in v_function) = 0
     OR position('group_invitation' in v_function) = 0
     OR position('group_join' in v_function) = 0
     OR position('match_swipe' in v_function) = 0
     OR position('pg_advisory_xact_lock' in v_function) = 0
     OR position('auth.uid()' in v_function) = 0 THEN
    RAISE EXCEPTION 'rate-limit function is missing actor checks or serialized counting';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = 'private.enforce_user_activity_rate_limit()'::regprocedure
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'rate-limit trigger function must be SECURITY DEFINER with empty search_path';
  END IF;

  SELECT count(*)::integer INTO v_trigger_count
  FROM pg_trigger t
  JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE NOT t.tgisinternal
    AND n.nspname = 'public'
    AND t.tgname IN (
      'limit_group_creation_rate',
      'limit_group_invitation_rate',
      'limit_group_join_rate',
      'limit_match_swipe_rate'
    );

  IF v_trigger_count <> 4 THEN
    RAISE EXCEPTION 'expected all four additional abuse-rate triggers';
  END IF;

  IF has_function_privilege('anon', 'private.enforce_user_activity_rate_limit()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.enforce_user_activity_rate_limit()', 'EXECUTE') THEN
    RAISE EXCEPTION 'clients must not call the trigger function directly';
  END IF;
END;
$$;

ROLLBACK;
