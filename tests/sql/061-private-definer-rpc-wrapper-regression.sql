-- Regression coverage for public invoker wrappers and private definer implementations.
-- Uses a synthetic identity for read-only checks; no fixture records are written.
BEGIN;

DO $test$
DECLARE
  v_actor uuid := gen_random_uuid();
  v_session_id uuid := gen_random_uuid();
  v_count int;
  v_cards jsonb;
  v_failed boolean;
BEGIN
  -- Create a disposable Auth identity so active-session RPC guards can be
  -- exercised with this synthetic SQL JWT. The surrounding transaction rolls
  -- the fixture back after the regression completes.
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    v_actor,
    'authenticated',
    'authenticated',
    'rpc-wrapper-' || v_actor::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'rpc_wrapper_' || substr(v_actor::text, 1, 8),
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
    'SQL fixture: verified adult operator for private RPC regression.',
    'postgres'
  );

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public'
      AND p.proname IN (
        'accept_group_invitation','get_match_cards','get_profile_visible',
        'list_recommended','list_reports','record_swipe',
        'search_by_school','search_profiles','search_public_groups'
      )
      -- The obsolete three-argument search overload is deliberately retained
      -- only as a revoked compatibility tombstone, not an active RPC wrapper.
      AND NOT (
        p.proname = 'search_profiles'
        AND pg_get_function_identity_arguments(p.oid) = 'nick_query text, interest_filter text[], limit_count integer'
      )
      AND (p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'Public RPC wrappers must be SECURITY INVOKER with an empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='private'
      AND p.proname IN (
        'iskra_rpc_accept_group_invitation','iskra_rpc_get_match_cards',
        'iskra_rpc_get_profile_visible','iskra_rpc_list_recommended',
        'iskra_rpc_list_reports','iskra_rpc_record_swipe',
        'iskra_rpc_search_by_school','iskra_rpc_search_profiles',
        'iskra_rpc_search_public_groups'
      )
      AND (NOT p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) OR (
    SELECT count(DISTINCT p.proname) FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='private'
      AND p.proname IN (
        'iskra_rpc_accept_group_invitation','iskra_rpc_get_match_cards',
        'iskra_rpc_get_profile_visible','iskra_rpc_list_recommended',
        'iskra_rpc_list_reports','iskra_rpc_record_swipe',
        'iskra_rpc_search_by_school','iskra_rpc_search_profiles',
        'iskra_rpc_search_public_groups'
      )
  ) <> 9 THEN
    RAISE EXCEPTION 'Private RPC implementations must retain SECURITY DEFINER and empty search_path';
  END IF;

  IF has_schema_privilege('anon','private','USAGE') THEN
    RAISE EXCEPTION 'Anonymous role must not have USAGE on private schema';
  END IF;

  IF has_function_privilege('anon','private.iskra_rpc_get_profile_visible(uuid)','EXECUTE')
     OR has_function_privilege('anon','public.get_profile_visible(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous role must not execute profile RPC implementations or wrappers';
  END IF;

  IF NOT has_schema_privilege('authenticated','private','USAGE')
     OR NOT has_function_privilege('authenticated','private.iskra_rpc_get_profile_visible(uuid)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.get_profile_visible(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated caller is missing required wrapper/helper privileges';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_actor,'role','authenticated','session_id',v_session_id)::text,
    true
  );
  EXECUTE 'SET LOCAL ROLE authenticated';

  v_cards := public.get_match_cards(1, 'Москва');
  IF jsonb_typeof(v_cards) <> 'array' OR jsonb_array_length(v_cards) > 1 THEN
    RAISE EXCEPTION 'get_match_cards wrapper returned an unexpected result';
  END IF;

  IF public.get_profile_visible('00000000-0000-4000-8000-000000000098'::uuid) IS NOT NULL THEN
    RAISE EXCEPTION 'get_profile_visible should return NULL for a missing profile';
  END IF;

  IF public.list_recommended(1, 'Москва') <> '[]'::jsonb THEN
    RAISE EXCEPTION 'list_recommended should return an empty array without a caller profile';
  END IF;

  IF has_function_privilege(
    'authenticated',
    'public.search_by_school(text,text,integer)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'school/class discovery must be disabled for authenticated browser clients';
  END IF;

  IF has_function_privilege(
    'authenticated',
    'public.search_profiles(text,text[],integer)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'legacy city-less search_profiles overload must remain revoked';
  END IF;

  IF has_function_privilege(
    'authenticated',
    'public.get_match_cards(integer)',
    'EXECUTE'
  ) OR NOT has_function_privilege(
    'authenticated',
    'public.get_match_cards(integer,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'only the city-scoped get_match_cards overload may be callable';
  END IF;

  IF has_function_privilege(
    'authenticated',
    'public.list_recommended(integer)',
    'EXECUTE'
  ) OR NOT has_function_privilege(
    'authenticated',
    'public.list_recommended(integer,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'only the city-scoped list_recommended overload may be callable';
  END IF;

  IF NOT has_function_privilege(
    'authenticated',
    'public.search_profiles(text,text[],integer,text)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'authenticated users must retain city-scoped search_profiles access';
  END IF;

  IF public.search_profiles(
    '__iskra_no_such_nickname__',
    ARRAY['__iskra_no_such_interest__'],
    1,
    'Москва'
  ) <> '[]'::jsonb THEN
    RAISE EXCEPTION 'city-scoped search_profiles returned an unexpected fixture';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.search_public_groups('__iskra_no_such_group__',1);
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'search_public_groups returned an unexpected fixture';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object(
      'sub',v_actor,
      'role','authenticated',
      'session_id',v_session_id,
      'app_metadata',json_build_object('role','moderator')
    )::text,
    true
  );
  SELECT count(*) INTO v_count FROM public.list_reports(NULL);

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_actor,'role','authenticated','session_id',v_session_id)::text,
    true
  );

  v_failed := false;
  BEGIN
    PERFORM public.accept_group_invitation('00000000-0000-4000-8000-000000000098'::uuid);
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'accept_group_invitation must reject an unknown invitation';
  END IF;

  v_failed := false;
  BEGIN
    PERFORM public.record_swipe('00000000-0000-4000-8000-000000000098'::uuid,'like');
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'record_swipe must reject a missing target profile';
  END IF;
END;
$test$;

ROLLBACK;
