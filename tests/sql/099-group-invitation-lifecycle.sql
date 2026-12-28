-- Rollback-only two/three-account regression for group invitation lifecycle.
-- Confirms that pending invites are revoked when their inviter loses admin
-- rights, and that accepted members can be invited again after removal.
BEGIN;

DO $create_test_users$
DECLARE
  v_user_a uuid := gen_random_uuid();
  v_user_b uuid := gen_random_uuid();
  v_user_c uuid := gen_random_uuid();
  v_session_a uuid := gen_random_uuid();
  v_session_b uuid := gen_random_uuid();
  v_session_c uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
    (
      v_user_a, 'authenticated', 'authenticated',
      'invite-lifecycle-' || v_user_a::text || '@example.invalid',
      '{}'::jsonb,
      jsonb_build_object(
        'nickname', 'invite_a_' || substr(v_user_a::text, 1, 8),
        'accepted_community_rules_version', '1.0',
        'accepted_personal_data_consent_version', '1.0',
        'accepted_privacy_policy_version', '0.1'
      ),
      now(), now()
    ),
    (
      v_user_b, 'authenticated', 'authenticated',
      'invite-lifecycle-' || v_user_b::text || '@example.invalid',
      '{}'::jsonb,
      jsonb_build_object(
        'nickname', 'invite_b_' || substr(v_user_b::text, 1, 8),
        'accepted_community_rules_version', '1.0',
        'accepted_personal_data_consent_version', '1.0',
        'accepted_privacy_policy_version', '0.1'
      ),
      now(), now()
    ),
    (
      v_user_c, 'authenticated', 'authenticated',
      'invite-lifecycle-' || v_user_c::text || '@example.invalid',
      '{}'::jsonb,
      jsonb_build_object(
        'nickname', 'invite_c_' || substr(v_user_c::text, 1, 8),
        'accepted_community_rules_version', '1.0',
        'accepted_personal_data_consent_version', '1.0',
        'accepted_privacy_policy_version', '0.1'
      ),
      now(), now()
    );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_session_a, v_user_a, now(), now()),
    (v_session_b, v_user_b, now(), now()),
    (v_session_c, v_user_c, now(), now());

  PERFORM set_config('iskra.invite_lifecycle.user_a', v_user_a::text, true);
  PERFORM set_config('iskra.invite_lifecycle.user_b', v_user_b::text, true);
  PERFORM set_config('iskra.invite_lifecycle.user_c', v_user_c::text, true);
  PERFORM set_config('iskra.invite_lifecycle.session_a', v_session_a::text, true);
  PERFORM set_config('iskra.invite_lifecycle.session_b', v_session_b::text, true);
  PERFORM set_config('iskra.invite_lifecycle.session_c', v_session_c::text, true);
END
$create_test_users$;

SET LOCAL ROLE authenticated;

DO $test_invitation_lifecycle$
DECLARE
  v_user_a uuid := current_setting('iskra.invite_lifecycle.user_a')::uuid;
  v_user_b uuid := current_setting('iskra.invite_lifecycle.user_b')::uuid;
  v_user_c uuid := current_setting('iskra.invite_lifecycle.user_c')::uuid;
  v_session_a uuid := current_setting('iskra.invite_lifecycle.session_a')::uuid;
  v_session_b uuid := current_setting('iskra.invite_lifecycle.session_b')::uuid;
  v_session_c uuid := current_setting('iskra.invite_lifecycle.session_c')::uuid;
  v_claims jsonb;
  v_group_id uuid;
  v_invitation_c uuid;
  v_stale_invitation_b uuid;
  v_invitation_b_first uuid;
  v_invitation_b_second uuid;
  v_count integer;
  v_rows integer;
  v_rejected boolean;
  v_error text;
BEGIN
  -- A creates a private group and invites C.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_a
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT g.id INTO v_group_id
  FROM public.create_group(
    'Invite lifecycle ' || substr(gen_random_uuid()::text, 1, 8),
    'Temporary rollback-only invitation lifecycle test',
    false
  ) AS g;

  IF v_group_id IS NULL THEN
    RAISE EXCEPTION 'TEST_FAIL: private group creation';
  END IF;

  v_invitation_c := public.create_group_invitation(v_group_id, v_user_c);

  -- C accepts and is then promoted by A to a second administrator.
  v_claims := jsonb_build_object(
    'sub', v_user_c, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_c
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_c::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  PERFORM public.accept_group_invitation(v_invitation_c);

  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_a
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  UPDATE public.group_members
  SET is_admin = true
  WHERE group_id = v_group_id AND user_id = v_user_c;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: promote second group administrator';
  END IF;

  -- A creates a pending invite to B; C then removes A's administrator rights.
  v_stale_invitation_b := public.create_group_invitation(v_group_id, v_user_b);

  v_claims := jsonb_build_object(
    'sub', v_user_c, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_c
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_c::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  UPDATE public.group_members
  SET is_admin = false
  WHERE group_id = v_group_id AND user_id = v_user_a;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: demote former inviter';
  END IF;

  -- The pending invite disappears and a stale accept attempt is rejected.
  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_b
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT count(*) INTO v_count
  FROM public.list_my_invitations()
  WHERE id = v_stale_invitation_b;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'TEST_FAIL: invitation remained visible after inviter lost admin rights';
  END IF;

  v_rejected := false;
  v_error := NULL;
  BEGIN
    PERFORM public.accept_group_invitation(v_stale_invitation_b);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
    v_error := SQLERRM;
  END;
  IF NOT v_rejected OR v_error <> 'Приглашение не найдено' THEN
    RAISE EXCEPTION 'TEST_FAIL: stale invitation acceptance was not rejected as revoked (error=%)', v_error;
  END IF;

  -- Only the current administrator can create a replacement invitation.
  v_claims := jsonb_build_object(
    'sub', v_user_c, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_c
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_c::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  v_invitation_b_first := public.create_group_invitation(v_group_id, v_user_b);

  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_b
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  PERFORM public.accept_group_invitation(v_invitation_b_first);

  -- After B is removed, a second invitation and acceptance must succeed.
  v_claims := jsonb_build_object(
    'sub', v_user_c, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_c
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_c::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  DELETE FROM public.group_members
  WHERE group_id = v_group_id AND user_id = v_user_b;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: remove member before re-invitation';
  END IF;

  v_invitation_b_second := public.create_group_invitation(v_group_id, v_user_b);

  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_b
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  PERFORM public.accept_group_invitation(v_invitation_b_second);

  SELECT count(*) INTO v_count
  FROM public.group_members
  WHERE group_id = v_group_id AND user_id = v_user_b;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: member could not rejoin after previous acceptance';
  END IF;

  -- The former creator can leave; C remains the administrator and becomes owner.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_a
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  PERFORM public.leave_group(v_group_id);

  v_claims := jsonb_build_object(
    'sub', v_user_c, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb,
    'session_id', v_session_c
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_c::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT count(*) INTO v_count
  FROM public.groups
  WHERE id = v_group_id AND created_by = v_user_c;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: group ownership did not transfer to active administrator';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.group_members
  WHERE group_id = v_group_id AND user_id = v_user_c AND is_admin = true;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: successor lost administrator role';
  END IF;

  RAISE NOTICE 'PASS: stale inviter loses pending invitations; current administrator can re-invite a previously accepted member; creator exit preserves ownership';
END
$test_invitation_lifecycle$;

ROLLBACK;
