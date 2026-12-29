-- Iskra 068: event RPC privilege, RLS, and moderation boundary regression checks.
BEGIN;

DO $test$
DECLARE
  v_events oid := 'public.events'::regclass;
  v_registrations oid := 'public.event_registrations'::regclass;
  v_logs oid := 'public.event_moderation_logs'::regclass;
  v_config oid := 'private.event_safety_config'::regclass;
  v_public_list oid := to_regprocedure('public.list_events(text,text,integer)');
  v_private_list oid := to_regprocedure('private.iskra_rpc_list_events(text,text,integer)');
  v_public_create oid := to_regprocedure('public.create_event_submission(text,text,text,timestamp with time zone,timestamp with time zone,text,text,text,integer,boolean,boolean)');
  v_private_create oid := to_regprocedure('private.iskra_rpc_create_event_submission(text,text,text,timestamp with time zone,timestamp with time zone,text,text,text,integer,boolean,boolean)');
  v_public_review oid := to_regprocedure('public.review_event(uuid,text,text,boolean,boolean)');
  v_private_review oid := to_regprocedure('private.iskra_rpc_review_event(uuid,text,text,boolean,boolean)');
  v_is_definer boolean;
  v_failed boolean := false;
BEGIN
  -- A signed-in synthetic JWT must always correspond to a real disposable
  -- Auth identity. The surrounding transaction removes the fixture.
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    '00000000-0000-4000-8000-000000000099'::uuid,
    'authenticated',
    'authenticated',
    'event-privacy-' || '00000000-0000-4000-8000-000000000099' || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'event_privacy_' || substr('00000000-0000-4000-8000-000000000099', 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(),
    now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (
    '00000000-0000-4000-8000-000000000209'::uuid,
    '00000000-0000-4000-8000-000000000099'::uuid,
    now(), now()
  );

  IF v_public_list IS NULL OR v_private_list IS NULL
     OR v_public_create IS NULL OR v_private_create IS NULL
     OR v_public_review IS NULL OR v_private_review IS NULL THEN
    RAISE EXCEPTION 'Required event RPCs are missing';
  END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_events)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_registrations)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_logs) THEN
    RAISE EXCEPTION 'All event tables must have RLS enabled';
  END IF;

  IF has_table_privilege('authenticated', v_config, 'SELECT')
     OR has_table_privilege('authenticated', v_config, 'UPDATE')
     OR has_table_privilege('anon', v_config, 'SELECT') THEN
    RAISE EXCEPTION 'The adult-operator config must not be accessible to client roles';
  END IF;

  IF NOT (
    '+7 (999) 123-45-67' ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})'
  ) OR (
    'отработка 3x10, 4x10, 12 повторений' ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})'
  ) THEN
    RAISE EXCEPTION 'Phone filter must match formatted phone numbers without rejecting ordinary training notes';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'private'
      AND table_name = 'event_safety_config'
      AND column_name = 'operator_verified'
      AND column_default = 'false'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'private'
      AND table_name = 'event_safety_config'
      AND column_name = 'publishing_enabled'
      AND column_default = 'false'
  ) THEN
    RAISE EXCEPTION 'Adult-operator and publication gates must default to false';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = v_config
      AND conname = 'event_safety_config_publication_check'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = v_config
      AND conname = 'event_safety_config_verified_operator_check'
  ) THEN
    RAISE EXCEPTION 'The event safety config must enforce verified-operator constraints';
  END IF;

  IF has_table_privilege('authenticated', v_events, 'SELECT')
     OR has_table_privilege('authenticated', v_events, 'INSERT')
     OR has_table_privilege('authenticated', v_registrations, 'SELECT')
     OR has_table_privilege('authenticated', v_registrations, 'INSERT')
     OR has_table_privilege('authenticated', v_logs, 'SELECT')
     OR has_table_privilege('anon', v_events, 'SELECT') THEN
    RAISE EXCEPTION 'Direct event-table privileges must remain revoked';
  END IF;

  SELECT prosecdef INTO v_is_definer FROM pg_proc WHERE oid = v_public_list;
  IF v_is_definer THEN RAISE EXCEPTION 'Public list_events wrapper must be SECURITY INVOKER'; END IF;
  SELECT prosecdef INTO v_is_definer FROM pg_proc WHERE oid = v_public_create;
  IF v_is_definer THEN RAISE EXCEPTION 'Public event submission wrapper must be SECURITY INVOKER'; END IF;
  SELECT prosecdef INTO v_is_definer FROM pg_proc WHERE oid = v_public_review;
  IF v_is_definer THEN RAISE EXCEPTION 'Public review wrapper must be SECURITY INVOKER'; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_private_list AND prosecdef IS TRUE AND proconfig @> ARRAY['search_path=""'])
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_private_create AND prosecdef IS TRUE AND proconfig @> ARRAY['search_path=""'])
     OR NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = v_private_review AND prosecdef IS TRUE AND proconfig @> ARRAY['search_path=""']) THEN
    RAISE EXCEPTION 'Private event implementations must be SECURITY DEFINER with an empty search_path';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public_list, 'EXECUTE')
     OR has_function_privilege('anon', v_public_list, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_review, 'EXECUTE')
     OR has_function_privilege('anon', v_public_review, 'EXECUTE')
     OR has_function_privilege('anon', v_private_review, 'EXECUTE') THEN
    RAISE EXCEPTION 'Event RPC grants are incorrect';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-000000000099',
      'role', 'authenticated',
      'session_id', '00000000-0000-4000-8000-000000000209',
      'app_metadata', json_build_object('role', 'user')
    )::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.review_event(
      '00000000-0000-4000-8000-000000000098'::uuid,
      'approved', NULL, true, true
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  EXECUTE 'RESET ROLE';
  IF NOT v_failed THEN
    RAISE EXCEPTION 'Non-moderator unexpectedly reached event review';
  END IF;

  IF position('event_safety_config' IN pg_get_functiondef(v_private_list)) = 0
     OR position('event_safety_config' IN pg_get_functiondef(v_private_review)) = 0 THEN
    RAISE EXCEPTION 'Public listing and moderator approval must enforce the adult-operator gate';
  END IF;

  IF to_regprocedure('public.list_event_attendees(uuid)') IS NOT NULL
     OR to_regprocedure('public.get_event_roster(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION 'A public attendee roster RPC must not exist';
  END IF;
END;
$test$;

ROLLBACK;
