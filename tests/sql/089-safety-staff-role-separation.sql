-- ISKRA 089: owner-only adult safety-team appointment, least privilege and revocation.
-- Synthetic Auth users are rolled back; no real user or remote project is changed.
BEGIN;

DO $test$
DECLARE
  v_operator uuid := gen_random_uuid();
  v_reviewer uuid := gen_random_uuid();
  v_regular uuid := gen_random_uuid();
  v_operator_session uuid := gen_random_uuid();
  v_reviewer_session uuid := gen_random_uuid();
  v_regular_session uuid := gen_random_uuid();
  v_role text;
  v_denied boolean := false;
  v_role_active boolean;
  v_operator_meta jsonb;
  v_reviewer_meta jsonb;
  v_report_id uuid;
  v_count bigint;
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_operator, 'authenticated', 'authenticated',
    'operator-' || v_operator::text || '@example.invalid',
    '{"role":"member","theme":"dark"}'::jsonb,
    jsonb_build_object(
      'nickname', 'operator_' || substr(v_operator::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  ),
  (
    v_reviewer, 'authenticated', 'authenticated',
    'reviewer-' || v_reviewer::text || '@example.invalid',
    '{"theme":"light"}'::jsonb,
    jsonb_build_object(
      'nickname', 'reviewer_' || substr(v_reviewer::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  ),
  (
    v_regular, 'authenticated', 'authenticated',
    'regular-' || v_regular::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'regular_' || substr(v_regular::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_operator_session, v_operator, now(), now()),
    (v_reviewer_session, v_reviewer, now(), now()),
    (v_regular_session, v_regular, now(), now());

  -- Same-person appointments and incomplete verification notes fail closed.
  BEGIN
    PERFORM private.iskra_admin_assign_safety_team(
      v_operator, v_operator,
      'Verified adult identity, age and consent offline.',
      'Verified adult identity, age and consent offline.'
    );
  EXCEPTION WHEN OTHERS THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'One account was accepted for both adult safety roles';
  END IF;

  v_denied := false;
  BEGIN
    PERFORM private.iskra_admin_assign_safety_team(
      v_operator, v_reviewer,
      'Too short',
      'Reviewer identity, age, consent and availability verified offline.'
    );
  EXCEPTION WHEN OTHERS THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'Appointment succeeded without the required operator verification note';
  END IF;

  PERFORM private.iskra_admin_assign_safety_team(
    v_operator, v_reviewer,
    'Operator identity, age, consent and availability verified offline.',
    'Reviewer identity, age, consent and availability verified offline.'
  );

  SELECT raw_app_meta_data INTO v_operator_meta FROM auth.users WHERE id = v_operator;
  SELECT raw_app_meta_data INTO v_reviewer_meta FROM auth.users WHERE id = v_reviewer;
  IF v_operator_meta ->> 'role' <> 'moderator' OR v_operator_meta ->> 'theme' <> 'dark' THEN
    RAISE EXCEPTION 'Operator metadata role was not set while preserving unrelated metadata';
  END IF;
  IF v_reviewer_meta ->> 'role' <> 'moderator' OR v_reviewer_meta ->> 'theme' <> 'light' THEN
    RAISE EXCEPTION 'Reviewer metadata role was not set while preserving unrelated metadata';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM private.event_safety_config
    WHERE singleton = true
      AND operator_user_id = v_operator
      AND operator_verified = true
      AND publishing_enabled = false
  ) THEN
    RAISE EXCEPTION 'Operator was not configured or public event publishing was enabled unexpectedly';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.account_safety_reviewers
    WHERE user_id = v_reviewer AND enabled = true
  ) THEN
    RAISE EXCEPTION 'Independent reviewer was not added to the appeal allow-list';
  END IF;
  IF (SELECT count(*) FROM private.safety_staff_assignments WHERE is_active = true) <> 2 THEN
    RAISE EXCEPTION 'Safety team must have exactly two active, separate appointments';
  END IF;

  -- Appointment controls and the private assignment ledger are not client APIs.
  IF has_function_privilege('anon', 'private.iskra_admin_assign_safety_team(uuid,uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.iskra_admin_assign_safety_team(uuid,uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'private.iskra_admin_assign_safety_team(uuid,uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'private.iskra_admin_revoke_safety_role(text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.iskra_admin_revoke_safety_role(text,text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'private.iskra_admin_revoke_safety_role(text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'An application role can execute an owner-only appointment function';
  END IF;
  IF has_table_privilege('anon', 'private.safety_staff_assignments', 'SELECT')
     OR has_table_privilege('authenticated', 'private.safety_staff_assignments', 'SELECT')
     OR has_table_privilege('service_role', 'private.safety_staff_assignments', 'SELECT') THEN
    RAISE EXCEPTION 'An application role can read the private safety-staff appointment ledger';
  END IF;

  -- Seed a report and audit entry, then verify table-level RLS for both adult roles.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_regular, 'role', 'authenticated', 'session_id', v_regular_session
  )::text, true);
  INSERT INTO public.reports (reporter_id, reported_id, reason, status)
  VALUES (v_regular, v_operator, 'role-separation audit fixture', 'new')
  RETURNING id INTO v_report_id;

  INSERT INTO public.report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  ) VALUES (
    v_report_id, v_operator, 'status_change', 'new', 'reviewing',
    'operator-only audit visibility fixture'
  );

  -- Operator retains the global report queue and its audit history.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO v_count FROM public.reports WHERE id = v_report_id;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Assigned operator cannot read the moderation report';
  END IF;
  SELECT count(*) INTO v_count FROM public.report_logs WHERE report_id = v_report_id;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Assigned operator cannot read the moderation audit row';
  END IF;
  EXECUTE 'RESET ROLE';

  -- The independent reviewer shares the moderator JWT claim but must not gain
  -- access to the general report queue or legacy audit table.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_reviewer, 'role', 'authenticated', 'session_id', v_reviewer_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO v_count FROM public.reports WHERE id = v_report_id;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Independent reviewer can read the legacy moderation report';
  END IF;
  SELECT count(*) INTO v_count FROM public.report_logs WHERE report_id = v_report_id;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Independent reviewer can read the legacy moderation audit log';
  END IF;

  v_denied := false;
  BEGIN
    PERFORM public.update_report_status(v_report_id, 'resolved', 'reviewer must not moderate');
  EXCEPTION WHEN OTHERS THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'Independent reviewer can modify a legacy moderation report';
  END IF;

  v_denied := false;
  BEGIN
    PERFORM public.count_new_reports();
  EXCEPTION WHEN OTHERS THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'Independent reviewer can access the operator-only report badge count';
  END IF;
  EXECUTE 'RESET ROLE';

  -- Operator sees only the operator role and cannot inspect the appeal queue.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.get_my_safety_role() INTO v_role;
  IF v_role <> 'operator' THEN
    RAISE EXCEPTION 'Operator received unexpected role label: %', v_role;
  END IF;
  IF NOT private.is_verified_safety_operator() OR private.is_verified_appeal_reviewer() THEN
    RAISE EXCEPTION 'Operator privileges are not isolated';
  END IF;
  v_denied := false;
  BEGIN
    PERFORM * FROM public.list_account_enforcement_appeals();
  EXCEPTION WHEN OTHERS THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'Operator can read the independent appeal queue';
  END IF;
  EXECUTE 'RESET ROLE';

  -- Reviewer gets the opposite role and no operator access.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_reviewer, 'role', 'authenticated', 'session_id', v_reviewer_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.get_my_safety_role() INTO v_role;
  IF v_role <> 'appeal_reviewer' THEN
    RAISE EXCEPTION 'Reviewer received unexpected role label: %', v_role;
  END IF;
  IF private.is_verified_safety_operator() OR NOT private.is_verified_appeal_reviewer() THEN
    RAISE EXCEPTION 'Reviewer privileges are not isolated';
  END IF;
  EXECUTE 'RESET ROLE';

  -- A normal account does not receive either staff role.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_regular, 'role', 'authenticated', 'session_id', v_regular_session
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.get_my_safety_role() INTO v_role;
  IF v_role <> 'none' THEN
    RAISE EXCEPTION 'Ordinary account received unexpected safety role: %', v_role;
  END IF;
  EXECUTE 'RESET ROLE';

  -- A revoked Auth session must not keep direct RLS access with its stale JWT.
  DELETE FROM auth.sessions WHERE id = v_operator_session;
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT private.is_verified_safety_operator() INTO v_role_active;
  IF v_role_active THEN
    RAISE EXCEPTION 'Operator role helper accepted a revoked Auth session';
  END IF;
  SELECT count(*) INTO v_count FROM public.reports WHERE id = v_report_id;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Revoked operator session retained direct report-table RLS access';
  END IF;
  SELECT count(*) INTO v_count FROM public.report_logs WHERE report_id = v_report_id;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Revoked operator session retained direct report-audit RLS access';
  END IF;
  EXECUTE 'RESET ROLE';

  DELETE FROM auth.sessions WHERE id = v_reviewer_session;
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_reviewer, 'role', 'authenticated', 'session_id', v_reviewer_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT private.is_verified_appeal_reviewer() INTO v_role_active;
  IF v_role_active THEN
    RAISE EXCEPTION 'Reviewer role helper accepted a revoked Auth session';
  END IF;
  EXECUTE 'RESET ROLE';

  -- Simulate publication being enabled only after all external gates had
  -- been closed. Revoking either adult must turn it off again.
  UPDATE private.event_safety_config
  SET publishing_enabled = true
  WHERE singleton = true;

  -- Restore fresh Auth sessions after the stale-JWT test so revocation itself
  -- can prove that it invalidates every active session for the affected adult.
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_operator_session, v_operator, now(), now()),
    (v_reviewer_session, v_reviewer, now(), now());

  -- Revocation restores the prior metadata role and disables the relevant path.
  PERFORM private.iskra_admin_revoke_safety_role(
    'appeal_reviewer', 'Reviewer availability ended; revoke assigned access.'
  );
  SELECT raw_app_meta_data INTO v_reviewer_meta FROM auth.users WHERE id = v_reviewer;
  IF v_reviewer_meta ? 'role' OR v_reviewer_meta ->> 'theme' <> 'light' THEN
    RAISE EXCEPTION 'Reviewer metadata was not restored safely on revocation';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.account_safety_reviewers
    WHERE user_id = v_reviewer AND enabled = true
  ) THEN
    RAISE EXCEPTION 'Revoked reviewer remains enabled';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.event_safety_config
    WHERE singleton = true AND publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Revoking the independent reviewer did not close public event publication';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.sessions WHERE user_id = v_reviewer) THEN
    RAISE EXCEPTION 'Revoking reviewer access did not invalidate existing Auth sessions';
  END IF;

  PERFORM private.iskra_admin_revoke_safety_role(
    'operator', 'Operator availability ended; public event publishing stays disabled.'
  );
  SELECT raw_app_meta_data INTO v_operator_meta FROM auth.users WHERE id = v_operator;
  IF v_operator_meta ->> 'role' <> 'member' OR v_operator_meta ->> 'theme' <> 'dark' THEN
    RAISE EXCEPTION 'Operator metadata role was not restored after revocation';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.sessions WHERE user_id = v_operator) THEN
    RAISE EXCEPTION 'Revoking operator access did not invalidate existing Auth sessions';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.event_safety_config
    WHERE singleton = true
      AND (operator_user_id IS NOT NULL OR operator_verified OR publishing_enabled)
  ) THEN
    RAISE EXCEPTION 'Operator revocation did not close the event safety gate';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.safety_staff_assignments WHERE is_active = true
  ) THEN
    RAISE EXCEPTION 'Revoked appointments remain active';
  END IF;
END;
$test$;

ROLLBACK;
