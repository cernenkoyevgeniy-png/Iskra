-- Regression coverage for hardened table grants and moderation audit writes.
-- The script uses a synthetic JWT identity and writes no persistent fixtures.
BEGIN;

DO $test$
DECLARE
  v_actor uuid := gen_random_uuid();
  v_session_id uuid := gen_random_uuid();
  v_failed boolean;
  v_message text;
  v_function record;
BEGIN
  -- Supply a real Auth identity for the synthetic moderator JWT. The test
  -- transaction rolls this account and its profile/consent rows back.
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    v_actor,
    'authenticated',
    'authenticated',
    'moderator-audit-' || v_actor::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'moderator_audit_' || substr(v_actor::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(),
    now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (v_session_id, v_actor, now(), now());

  UPDATE private.event_safety_config
  SET operator_user_id = v_actor, operator_verified = true
  WHERE singleton = true;

  INSERT INTO private.safety_staff_assignments (
    staff_role, user_id, verification_note, appointed_by_db_role
  ) VALUES (
    'operator', v_actor,
    'SQL fixture: verified adult operator for moderation audit tests.',
    'postgres'
  );

  IF EXISTS (
    SELECT 1
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')
      AND (
        has_table_privilege('authenticated', c.oid, 'TRUNCATE')
        OR has_table_privilege('authenticated', c.oid, 'REFERENCES')
        OR has_table_privilege('authenticated', c.oid, 'TRIGGER')
        OR has_table_privilege('authenticated', c.oid, 'MAINTAIN')
      )
  ) THEN
    RAISE EXCEPTION 'authenticated retains an unnecessary public-table privilege';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND privilege_type = 'REFERENCES'
  ) THEN
    RAISE EXCEPTION 'authenticated retains column-level REFERENCES privileges';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.column_privileges
    WHERE table_schema = 'public' AND table_name = 'reports'
      AND grantee = 'authenticated' AND privilege_type = 'UPDATE'
  ) THEN
    RAISE EXCEPTION 'authenticated can still directly update moderation reports';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.column_privileges
    WHERE table_schema = 'public' AND table_name = 'report_logs'
      AND grantee = 'authenticated' AND privilege_type = 'INSERT'
  ) OR has_table_privilege('authenticated', 'public.report_logs', 'INSERT') THEN
    RAISE EXCEPTION 'authenticated can still directly append moderation audit rows';
  END IF;

  SELECT p.prosecdef, p.proconfig
    INTO v_function
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'private'
      AND p.proname = 'iskra_rpc_update_report_status'
      AND pg_get_function_identity_arguments(p.oid) = 'p_report_id uuid, p_new_status text, p_note text';

  IF v_function IS NULL
     OR v_function.prosecdef IS NOT TRUE
     OR NOT (v_function.proconfig @> ARRAY['search_path=""']) THEN
    RAISE EXCEPTION 'Protected moderation implementation must be SECURITY DEFINER with an empty search_path';
  END IF;

  IF has_function_privilege('anon', 'private.iskra_rpc_update_report_status(uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'private.iskra_rpc_update_report_status(uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.update_report_status(uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.update_report_status(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Moderation RPC execution grants are incorrect';
  END IF;

  SELECT p.prosecdef INTO v_function
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'update_report_status';

  IF v_function.prosecdef IS NOT FALSE THEN
    RAISE EXCEPTION 'Public moderation wrapper must remain SECURITY INVOKER';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', v_actor,
      'role', 'authenticated',
      'session_id', v_session_id,
      'app_metadata', json_build_object('role', 'moderator')
    )::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';

  v_failed := false;
  BEGIN
    UPDATE public.reports
    SET status = 'resolved'
    WHERE id = '00000000-0000-4000-8000-000000000098'::uuid;
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'Direct report status UPDATE unexpectedly succeeded';
  END IF;

  v_failed := false;
  BEGIN
    INSERT INTO public.report_logs (
      report_id, moderator_id, action, previous_status, new_status
    ) VALUES (
      '00000000-0000-4000-8000-000000000098'::uuid,
      v_actor,
      'status_change',
      'new',
      'resolved'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'Direct report_logs INSERT unexpectedly succeeded';
  END IF;

  v_failed := false;
  BEGIN
    PERFORM public.update_report_status(
      '00000000-0000-4000-8000-000000000098'::uuid,
      'reviewing',
      NULL
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    IF v_message = 'Жалоба не найдена' THEN
      v_failed := true;
    ELSE
      RAISE;
    END IF;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'Moderation wrapper did not reach the protected report lookup';
  END IF;
END;
$test$;

ROLLBACK;
