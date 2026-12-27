-- Verify moderator report writes under caller privileges and deny non-moderators.
-- Requires three disposable auth users. All fixtures are rolled back.
BEGIN;

-- Create three disposable users on an empty database. Moderator authority is
-- supplied only by the explicit test JWT below, never by user-editable metadata.
DO $fixtures$
DECLARE
  v_reporter uuid := gen_random_uuid();
  v_target uuid := gen_random_uuid();
  v_moderator uuid := gen_random_uuid();
  v_session_reporter uuid := gen_random_uuid();
  v_session_moderator uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_reporter, 'authenticated', 'authenticated',
    'reporter-' || v_reporter::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'reporter_' || substr(v_reporter::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now() - interval '3 seconds', now()
  ),
  (
    v_target, 'authenticated', 'authenticated',
    'target-' || v_target::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'target_' || substr(v_target::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now() - interval '2 seconds', now()
  ),
  (
    v_moderator, 'authenticated', 'authenticated',
    'moderator-' || v_moderator::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'moderator_' || substr(v_moderator::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now() - interval '1 second', now()
  );
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_session_reporter, v_reporter, now(), now()),
    (v_session_moderator, v_moderator, now(), now());

  UPDATE private.event_safety_config
  SET operator_user_id = v_moderator, operator_verified = true
  WHERE singleton = true;

  INSERT INTO private.safety_staff_assignments (
    staff_role, user_id, verification_note, appointed_by_db_role
  ) VALUES (
    'operator', v_moderator,
    'SQL fixture: verified adult operator for report moderation.',
    'postgres'
  );
  PERFORM set_config('iskra.audit.session_reporter', v_session_reporter::text, true);
  PERFORM set_config('iskra.audit.session_moderator', v_session_moderator::text, true);
END;
$fixtures$;

DO $test$
DECLARE
  v_reporter uuid;
  v_target uuid;
  v_moderator uuid;
  v_session_reporter uuid := current_setting('iskra.audit.session_reporter')::uuid;
  v_session_moderator uuid := current_setting('iskra.audit.session_moderator')::uuid;
  v_report uuid;
  v_status text;
  v_log_count int;
  v_non_moderator_denied boolean := false;
BEGIN
  SELECT id INTO v_reporter FROM auth.users ORDER BY created_at LIMIT 1;
  SELECT id INTO v_target FROM auth.users WHERE id <> v_reporter ORDER BY created_at LIMIT 1;
  SELECT id INTO v_moderator
  FROM auth.users
  WHERE id NOT IN (v_reporter, v_target)
  ORDER BY created_at
  LIMIT 1;

  IF v_reporter IS NULL OR v_target IS NULL OR v_moderator IS NULL THEN
    RAISE EXCEPTION 'Three disposable auth users are required';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'public.update_report_status(uuid,text,text)'::regprocedure
      AND (p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'update_report_status must be SECURITY INVOKER with an empty search_path';
  END IF;

  -- Report mutations and audit-log inserts must not be directly available
  -- to browser roles: the public invoker wrapper delegates to a narrowly scoped
  -- private SECURITY DEFINER implementation after checking app_metadata.role.
  IF has_column_privilege('authenticated', 'public.reports', 'status', 'UPDATE')
     OR has_column_privilege('authenticated', 'public.reports', 'moderator_id', 'UPDATE')
     OR has_column_privilege('authenticated', 'public.reports', 'moderator_note', 'UPDATE')
     OR has_column_privilege('authenticated', 'public.report_logs', 'report_id', 'INSERT') THEN
    RAISE EXCEPTION 'Client roles must not have direct report moderation or audit-log write privileges';
  END IF;

  -- Create a report fixture with a matching actor claim for the DB-side rate limit.
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_reporter,'role','authenticated','session_id',v_session_reporter)::text,
    true
  );
  INSERT INTO public.reports(reporter_id,reported_id,reason,status)
  VALUES (v_reporter,v_target,'invoker regression fixture','new')
  RETURNING id INTO v_report;

  -- Moderator can change status and write an immutable audit record.
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub',v_moderator,
      'role','authenticated',
      'session_id',v_session_moderator,
      'app_metadata',json_build_object('role','moderator')
    )::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';

  PERFORM public.update_report_status(v_report,'reviewing','checked under invoker');

  SELECT status INTO v_status
  FROM public.reports
  WHERE id = v_report;
  IF v_status <> 'reviewing' THEN
    RAISE EXCEPTION 'Moderator invoker update did not persist the status';
  END IF;

  SELECT count(*) INTO v_log_count
  FROM public.report_logs
  WHERE report_id = v_report;
  IF v_log_count <> 1 THEN
    RAISE EXCEPTION 'Expected one moderator audit row, got %',v_log_count;
  END IF;

  -- A normal account cannot call the moderator operation successfully.
  EXECUTE 'RESET ROLE';
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_reporter,'role','authenticated','session_id',v_session_reporter)::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN
    PERFORM public.update_report_status(v_report,'resolved','unauthorized attempt');
  EXCEPTION WHEN OTHERS THEN
    v_non_moderator_denied := true;
  END;

  IF NOT v_non_moderator_denied THEN
    RAISE EXCEPTION 'Non-moderator unexpectedly updated a report';
  END IF;
END;
$test$;

ROLLBACK;
