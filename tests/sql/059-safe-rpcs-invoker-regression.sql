-- Regression coverage for invoker RPC conversion and RLS-backed group operations.
-- Requires at least two disposable auth users and suitable group/profile fixtures.
-- All fixture writes are rolled back.
BEGIN;

-- Create deterministic disposable users and groups so this test runs on a blank database.
DO $fixtures$
DECLARE
  v_admin uuid := gen_random_uuid();
  v_invitee uuid := gen_random_uuid();
  v_creator uuid := gen_random_uuid();
  v_session_admin uuid := gen_random_uuid();
  v_session_invitee uuid := gen_random_uuid();
  v_session_creator uuid := gen_random_uuid();
  v_private_group uuid;
  v_public_group uuid;
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_admin, 'authenticated', 'authenticated',
    'invoker-admin-' || v_admin::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'invoker_admin_' || substr(v_admin::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now() - interval '3 seconds', now()
  ),
  (
    v_invitee, 'authenticated', 'authenticated',
    'invoker-invitee-' || v_invitee::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'invoker_invitee_' || substr(v_invitee::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now() - interval '2 seconds', now()
  ),
  (
    v_creator, 'authenticated', 'authenticated',
    'invoker-creator-' || v_creator::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'invoker_creator_' || substr(v_creator::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now() - interval '1 second', now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_session_admin, v_admin, now(), now()),
    (v_session_invitee, v_invitee, now(), now()),
    (v_session_creator, v_creator, now(), now());

  PERFORM set_config('iskra.invoker.session_admin', v_session_admin::text, true);
  PERFORM set_config('iskra.invoker.session_invitee', v_session_invitee::text, true);
  PERFORM set_config('iskra.invoker.session_creator', v_session_creator::text, true);

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_admin,'role','authenticated','session_id',v_session_admin)::text,
    true
  );

  SELECT g.id INTO v_private_group
  FROM public.create_group(
    'invoker private ' || substr(gen_random_uuid()::text, 1, 8),
    'Temporary invoker RPC fixture',
    false
  ) AS g;

  SELECT g.id INTO v_public_group
  FROM public.create_group(
    'invoker public ' || substr(gen_random_uuid()::text, 1, 8),
    'Temporary invoker RPC fixture',
    true
  ) AS g;

  IF v_private_group IS NULL OR v_public_group IS NULL THEN
    RAISE EXCEPTION 'Failed to create invoker regression groups';
  END IF;
END;
$fixtures$;

DO $test$
DECLARE
  v_admin uuid;
  v_invitee uuid;
  v_creator uuid;
  v_session_admin uuid := current_setting('iskra.invoker.session_admin')::uuid;
  v_session_invitee uuid := current_setting('iskra.invoker.session_invitee')::uuid;
  v_session_creator uuid := current_setting('iskra.invoker.session_creator')::uuid;
  v_private_group uuid;
  v_public_group uuid;
  v_invitation uuid;
  v_group record;
  v_count int;
BEGIN
  SELECT gm.user_id, gm.group_id
    INTO v_admin, v_private_group
  FROM public.group_members gm
  JOIN public.groups g ON g.id = gm.group_id
  WHERE gm.is_admin = true AND g.is_public = false
  ORDER BY g.created_at
  LIMIT 1;

  SELECT p.id INTO v_invitee
  FROM public.profiles p
  WHERE p.id <> v_admin
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = v_admin AND b.blocked_id = p.id)
         OR (b.blocker_id = p.id AND b.blocked_id = v_admin)
    )
  ORDER BY p.created_at
  LIMIT 1;

  SELECT p.id INTO v_creator
  FROM public.profiles p
  WHERE p.id NOT IN (v_admin, v_invitee)
  ORDER BY p.created_at
  LIMIT 1;

  SELECT id INTO v_public_group
  FROM public.groups
  WHERE is_public = true
    AND NOT EXISTS (
      SELECT 1 FROM public.group_members gm
      WHERE gm.group_id = groups.id AND gm.user_id = v_invitee
    )
  ORDER BY created_at
  LIMIT 1;

  IF v_admin IS NULL OR v_invitee IS NULL OR v_creator IS NULL
     OR v_private_group IS NULL OR v_public_group IS NULL THEN
    RAISE EXCEPTION 'Suitable isolated fixtures are required for invoker RPC regression';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_proc p
    WHERE p.oid = ANY(ARRAY[
      'public.list_conversations()'::regprocedure,
      'public.list_my_groups()'::regprocedure,
      'public.list_my_invitations()'::regprocedure,
      'public.list_my_matches()'::regprocedure,
      'public.create_group(text,text,boolean)'::regprocedure,
      'public.create_group_invitation(uuid,uuid)'::regprocedure,
      'public.decline_group_invitation(uuid)'::regprocedure,
      'public.join_group(uuid)'::regprocedure
    ])
    AND (p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'Converted RPC must be SECURITY INVOKER with an empty search_path';
  END IF;

  -- Existing owned data remains visible only to the requesting user.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',v_admin,'role','authenticated','session_id',v_session_admin)::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  SELECT count(*) INTO v_count FROM public.list_conversations();
  IF v_count <> (
    SELECT count(DISTINCT CASE WHEN dm.sender_id=v_admin THEN dm.recipient_id ELSE dm.sender_id END)
    FROM public.direct_messages dm
    WHERE dm.sender_id=v_admin OR dm.recipient_id=v_admin
  ) THEN
    RAISE EXCEPTION 'list_conversations returned an unexpected row count';
  END IF;

  SELECT count(*) INTO v_count FROM public.list_my_groups();
  IF v_count <> (
    SELECT count(*) FROM public.group_members gm WHERE gm.user_id=v_admin
  ) THEN
    RAISE EXCEPTION 'list_my_groups did not return exactly the caller memberships';
  END IF;

  -- Invitee can see their invitation to a private group, not arbitrary groups.
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',v_admin,'role','authenticated','session_id',v_session_admin)::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_invitation := public.create_group_invitation(v_private_group,v_invitee);
  IF v_invitation IS NULL THEN
    RAISE EXCEPTION 'create_group_invitation returned no ID';
  END IF;

  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',v_invitee,'role','authenticated','session_id',v_session_invitee)::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  SELECT count(*) INTO v_count FROM public.list_my_invitations();
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'list_my_invitations did not return the invitee pending invitation';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.list_my_invitations()
    WHERE group_id=v_private_group AND inviter_id=v_admin
  ) THEN
    RAISE EXCEPTION 'private group invitation details are not visible to invitee';
  END IF;

  -- Public joining is self-only and cannot grant admin rights.
  PERFORM public.join_group(v_public_group);
  IF NOT EXISTS (
    SELECT 1 FROM public.group_members
    WHERE group_id=v_public_group AND user_id=v_invitee AND is_admin=false
  ) THEN
    RAISE EXCEPTION 'join_group did not create an ordinary membership';
  END IF;

  -- Group creation and creator-admin membership work under invoker RLS.
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',v_creator,'role','authenticated','session_id',v_session_creator)::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT * INTO v_group
  FROM public.create_group('invoker-rpc-regression','temporary fixture',true);

  IF v_group.id IS NULL OR v_group.created_by <> v_creator THEN
    RAISE EXCEPTION 'create_group did not create a caller-owned group';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.group_members
    WHERE group_id=v_group.id AND user_id=v_creator AND is_admin=true
  ) THEN
    RAISE EXCEPTION 'create_group did not grant creator admin membership';
  END IF;

  -- Decline is restricted to the invitee and pending state.
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',v_admin,'role','authenticated','session_id',v_session_admin)::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_invitation := public.create_group_invitation(v_private_group,v_creator);

  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',v_creator,'role','authenticated','session_id',v_session_creator)::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.decline_group_invitation(v_invitation);

  IF NOT EXISTS (
    SELECT 1 FROM public.group_invitations
    WHERE id=v_invitation AND invitee_id=v_creator AND status='declined'
  ) THEN
    RAISE EXCEPTION 'decline_group_invitation did not decline the invite';
  END IF;
END;
$test$;

ROLLBACK;
