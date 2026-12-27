-- ISKRA 079: active session enforcement and NULL-safe RPC pagination.
-- The synthetic Auth rows and session are rolled back with this transaction.
BEGIN;

DO $test$
DECLARE
  v_user_id uuid := gen_random_uuid();
  v_session_id uuid := gen_random_uuid();
  v_helper oid := to_regprocedure('private.is_current_user_active()');
  v_unprotected_rpc integer;
  v_unprotected_policy integer;
  v_definition text;
  v_operator_helper text;
BEGIN
  IF v_helper IS NULL THEN
    RAISE EXCEPTION 'private.is_current_user_active() is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_helper
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Active-session helper must be SECURITY DEFINER with an empty search_path';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'private.is_current_auth_session_valid()'::regprocedure
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Restricted-access session helper must be SECURITY DEFINER with an empty search_path';
  END IF;

  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    v_user_id,
    'authenticated',
    'authenticated',
    'active-session-' || v_user_id::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'active_session_' || substr(v_user_id::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(),
    now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (v_session_id, v_user_id, now(), now());

  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', v_user_id,
      'role', 'authenticated',
      'session_id', v_session_id
    )::text,
    true
  );

  IF NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'A live, unbanned Auth session was rejected';
  END IF;
  IF NOT private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'A live Auth session must remain valid for restricted-account appeal paths';
  END IF;

  -- Missing session_id must never bypass the database-backed session check.
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_user_id, 'role', 'authenticated')::text,
    true
  );
  IF private.is_current_user_active() OR private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'A token without session_id must be rejected';
  END IF;
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_user_id, 'role', 'authenticated', 'session_id', v_session_id)::text,
    true
  );

  DELETE FROM auth.sessions WHERE id = v_session_id;
  IF private.is_current_user_active() THEN
    RAISE EXCEPTION 'A signed-out JWT was accepted after its Auth session was deleted';
  END IF;
  IF private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Restricted-access RPCs accepted a deleted Auth session';
  END IF;

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (v_session_id, v_user_id, now(), now());

  UPDATE auth.users
  SET banned_until = now() + interval '1 hour'
  WHERE id = v_user_id;

  IF private.is_current_user_active() THEN
    RAISE EXCEPTION 'A currently banned account was accepted';
  END IF;
  IF private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Restricted-access RPCs accepted an Auth-banned account';
  END IF;

  UPDATE auth.users
  SET banned_until = NULL, deleted_at = now()
  WHERE id = v_user_id;

  IF private.is_current_user_active() THEN
    RAISE EXCEPTION 'A deleted Auth identity was accepted';
  END IF;
  IF private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Restricted-access RPCs accepted a deleted Auth identity';
  END IF;

  v_operator_helper := pg_get_functiondef('private.is_verified_safety_operator()'::regprocedure);
  IF position('is_current_user_active' IN lower(v_operator_helper)) = 0
     OR position('safety_staff_assignments' IN lower(v_operator_helper)) = 0
     OR position('app_metadata' IN lower(v_operator_helper)) = 0
     OR position('operator_user_id' IN lower(v_operator_helper)) = 0
     OR position('operator_verified' IN lower(v_operator_helper)) = 0 THEN
    RAISE EXCEPTION 'Shared operator guard must enforce live sessions and owner-controlled safety assignments';
  END IF;

  SELECT count(*) INTO v_unprotected_rpc
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  JOIN pg_language l ON l.oid = p.prolang
  WHERE n.nspname = 'private'
    AND p.proname LIKE 'iskra_rpc_%'
    AND p.prosecdef
    AND l.lanname = 'plpgsql'
    -- These four user RPCs are deliberately available to restricted users,
    -- but must validate the live Auth identity/session independently.
    AND p.proname NOT IN (
      'iskra_rpc_get_my_account_enforcement_status',
      'iskra_rpc_create_account_enforcement_appeal',
      'iskra_rpc_list_my_account_enforcement_appeals',
      'iskra_rpc_report_client_error',
      -- Internal service-role RPCs and the trigger entrypoint have their own
      -- non-user authorization model and must not use the user active guard.
      'iskra_rpc_dispatch_moderation_alerts',
      'iskra_rpc_mark_moderation_alert_delivered',
      'iskra_rpc_mark_moderation_alert_failed',
      'iskra_rpc_triage_new_chat_message'
    )
    AND position('is_current_user_active' IN lower(p.prosrc)) = 0
    AND position('is_verified_safety_operator' IN lower(p.prosrc)) = 0;

  IF v_unprotected_rpc <> 0 THEN
    RAISE EXCEPTION '% private SECURITY DEFINER RPCs lack the active-session guard', v_unprotected_rpc;
  END IF;

  SELECT count(*) INTO v_unprotected_rpc
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'private'
    AND p.proname IN (
      'iskra_rpc_get_my_account_enforcement_status',
      'iskra_rpc_create_account_enforcement_appeal',
      'iskra_rpc_list_my_account_enforcement_appeals',
      'iskra_rpc_report_client_error'
    )
    AND position('is_current_auth_session_valid' IN lower(p.prosrc)) = 0;

  IF v_unprotected_rpc <> 0 THEN
    RAISE EXCEPTION '% restricted-access RPCs lack Auth session validation', v_unprotected_rpc;
  END IF;

  SELECT count(*) INTO v_unprotected_rpc
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'private'
    AND p.proname IN (
      'iskra_rpc_dispatch_moderation_alerts',
      'iskra_rpc_mark_moderation_alert_delivered',
      'iskra_rpc_mark_moderation_alert_failed'
    )
    AND (
      position('service_role' IN lower(p.prosrc)) = 0
      OR has_function_privilege('anon', p.oid, 'EXECUTE')
      OR has_function_privilege('authenticated', p.oid, 'EXECUTE')
    );

  IF v_unprotected_rpc <> 0 THEN
    RAISE EXCEPTION '% internal alert RPCs are not service-role-only', v_unprotected_rpc;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'private'
      AND p.proname = 'iskra_rpc_triage_new_chat_message'
      AND p.prorettype = 'trigger'::regtype
      AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
      AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
  ) THEN
    RAISE EXCEPTION 'Chat triage entrypoint must remain an internal trigger only';
  END IF;

  SELECT count(*) INTO v_unprotected_policy
  FROM pg_policies
  WHERE schemaname IN ('public', 'storage')
    AND 'authenticated'::name = ANY(roles)
    AND NOT ('anon'::name = ANY(roles))
    AND NOT ('service_role'::name = ANY(roles))
    AND (
      (qual IS NOT NULL AND position('private.is_current_user_active' IN qual) = 0)
      OR
      (with_check IS NOT NULL AND position('private.is_current_user_active' IN with_check) = 0)
    );

  IF v_unprotected_policy <> 0 THEN
    RAISE EXCEPTION '% authenticated RLS policies lack the active-session guard', v_unprotected_policy;
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_search_profiles(text,text[],integer,text)'::regprocedure
  );
  IF position('COALESCE(limit_count, 50)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Search profiles must use a safe default for NULL limits';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_list_recommended(integer,text)'::regprocedure
  );
  IF position('COALESCE(limit_count, 20)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Recommendations must use a safe default for NULL limits';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_get_match_cards(integer,text)'::regprocedure
  );
  IF position('COALESCE(limit_count, 10)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Match cards must use a safe default for NULL limits';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_search_sport_communities(text,integer,text,text)'::regprocedure
  );
  IF position('COALESCE(p_limit, 20)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Community search must use a safe default for NULL limits';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_search_public_groups(text,integer)'::regprocedure
  );
  IF position('COALESCE(p_limit, 20)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Legacy public group search must use a safe default for NULL limits';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_search_by_school(text,text,integer)'::regprocedure
  );
  IF position('COALESCE(limit_count, 20)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Legacy school search must use a safe default for NULL limits';
  END IF;
END;
$test$;

ROLLBACK;
