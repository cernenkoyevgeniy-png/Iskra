-- Iskra regression preflight for migrations 047–048.
-- Run only against an isolated test project as the database owner.
-- This script creates two synthetic Auth users, exercises RLS/RPC behavior,
-- and rolls back every row at the end. No email delivery is attempted.

BEGIN;

DO $create_test_users$
DECLARE
  v_user_a uuid := gen_random_uuid();
  v_user_b uuid := gen_random_uuid();
  v_session_a uuid := gen_random_uuid();
  v_session_b uuid := gen_random_uuid();
  v_nick_a text := 'audit_' || substr(gen_random_uuid()::text, 1, 8);
  v_nick_b text := 'audit_' || substr(gen_random_uuid()::text, 1, 8);
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    v_user_a, 'authenticated', 'authenticated',
    'audit-' || v_user_a::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', v_nick_a,
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  );

  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    v_user_b, 'authenticated', 'authenticated',
    'audit-' || v_user_b::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', v_nick_b,
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_session_a, v_user_a, now(), now()),
    (v_session_b, v_user_b, now(), now());

  -- In this rollback-only fixture, A is the specifically appointed adult
  -- operator; B remains an ordinary moderator for negative authorization tests.
  UPDATE private.event_safety_config
  SET operator_user_id = v_user_a, operator_verified = true
  WHERE singleton = true;

  INSERT INTO private.safety_staff_assignments (
    staff_role, user_id, verification_note, appointed_by_db_role
  ) VALUES (
    'operator', v_user_a,
    'SQL fixture: verified adult operator for report moderation.',
    'postgres'
  );

  PERFORM set_config('iskra.audit.user_a', v_user_a::text, true);
  PERFORM set_config('iskra.audit.user_b', v_user_b::text, true);
  PERFORM set_config('iskra.audit.session_a', v_session_a::text, true);
  PERFORM set_config('iskra.audit.session_b', v_session_b::text, true);
END
$create_test_users$;

SET LOCAL ROLE authenticated;

DO $audit$
DECLARE
  v_user_a uuid := current_setting('iskra.audit.user_a')::uuid;
  v_user_b uuid := current_setting('iskra.audit.user_b')::uuid;
  v_session_a uuid := current_setting('iskra.audit.session_a')::uuid;
  v_session_b uuid := current_setting('iskra.audit.session_b')::uuid;
  v_claims jsonb;
  v_public_group_id uuid;
  v_private_group_id uuid;
  v_invitation_id uuid;
  v_group_message_id uuid;
  v_dm_id uuid;
  v_report_id uuid;
  v_count integer;
  v_rejected boolean;
BEGIN
  -- Account A creates a public group and is its initial admin.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  UPDATE public.profiles
  SET hidden_from_search = false, hidden_from_match = false
  WHERE id = v_user_a;

  SELECT g.id INTO v_public_group_id
  FROM public.create_group(
    'Audit public ' || substr(gen_random_uuid()::text, 1, 8),
    'Temporary rollback preflight',
    true
  ) AS g;

  IF v_public_group_id IS NULL
     OR NOT private.is_group_admin(v_public_group_id)
     OR NOT private.is_group_member(v_public_group_id) THEN
    RAISE EXCEPTION 'TEST_FAIL: creator membership or private group helper';
  END IF;

  -- Old public helper endpoints must no longer be callable by clients.
  v_rejected := false;
  BEGIN
    PERFORM public.is_group_member(v_public_group_id);
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'TEST_FAIL: public.is_group_member remains executable';
  END IF;

  v_rejected := false;
  BEGIN
    PERFORM public.is_group_admin(v_public_group_id);
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'TEST_FAIL: public.is_group_admin remains executable';
  END IF;

  -- Account B joins the public group through the guarded RPC.
  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  UPDATE public.profiles
  SET hidden_from_search = false, hidden_from_match = false
  WHERE id = v_user_b;

  PERFORM public.join_group(v_public_group_id);
  SELECT count(*) INTO v_count
  FROM public.group_members
  WHERE group_id = v_public_group_id;
  IF v_count <> 2 THEN
    RAISE EXCEPTION 'TEST_FAIL: public group join';
  END IF;

  INSERT INTO public.group_messages(group_id, sender_id, body)
  VALUES (v_public_group_id, v_user_b, 'audit group message')
  RETURNING id INTO v_group_message_id;

  INSERT INTO public.group_message_reads(message_id, user_id)
  VALUES (v_group_message_id, v_user_b);

  -- Account A invites B to a private group; B accepts the invitation.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT g.id INTO v_private_group_id
  FROM public.create_group(
    'Audit private ' || substr(gen_random_uuid()::text, 1, 8),
    'Temporary invitation preflight',
    false
  ) AS g;

  v_invitation_id := public.create_group_invitation(v_private_group_id, v_user_b);

  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT count(*) INTO v_count
  FROM public.list_my_invitations()
  WHERE id = v_invitation_id;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: invitee cannot see own pending invitation';
  END IF;

  PERFORM public.accept_group_invitation(v_invitation_id);
  SELECT count(*) INTO v_count
  FROM public.group_members
  WHERE group_id = v_private_group_id;
  IF v_count <> 2 THEN
    RAISE EXCEPTION 'TEST_FAIL: private invitation acceptance';
  END IF;

  -- DM delivery and recipient read receipt.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  INSERT INTO public.direct_messages(sender_id, recipient_id, body)
  VALUES (v_user_a, v_user_b, 'audit direct message')
  RETURNING id INTO v_dm_id;

  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT count(*) INTO v_count
  FROM public.direct_messages
  WHERE id = v_dm_id;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: DM recipient visibility';
  END IF;

  UPDATE public.direct_messages
  SET read_at = now()
  WHERE id = v_dm_id
    AND read_at IS NULL;

  IF NOT EXISTS (
    SELECT 1 FROM public.direct_messages
    WHERE id = v_dm_id AND read_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'TEST_FAIL: recipient read receipt';
  END IF;

  -- Match creation requires reciprocal likes.
  PERFORM public.record_swipe(v_user_a, 'like');

  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  PERFORM public.record_swipe(v_user_b, 'like');
  SELECT count(*) INTO v_count
  FROM public.matches m
  WHERE (m.user_a = v_user_a AND m.user_b = v_user_b)
     OR (m.user_a = v_user_b AND m.user_b = v_user_a);
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: reciprocal Match';
  END IF;

  -- Reporter can read ordinary fields, but not moderator-only fields.
  INSERT INTO public.reports(reporter_id, reported_id, reason)
  VALUES (v_user_a, v_user_b, 'audit report')
  RETURNING id INTO v_report_id;

  SELECT count(*) INTO v_count
  FROM public.reports
  WHERE id = v_report_id;
  IF v_count <> 1
     OR has_column_privilege('authenticated', 'public.reports', 'moderator_note', 'SELECT')
     OR has_column_privilege('authenticated', 'public.reports', 'moderator_id', 'SELECT')
     OR has_column_privilege('authenticated', 'public.reports', 'resolved_at', 'SELECT') THEN
    RAISE EXCEPTION 'TEST_FAIL: report visibility or moderator column grants';
  END IF;

  -- Ordinary users cannot perform moderation decisions.
  v_rejected := false;
  BEGIN
    PERFORM public.update_report_status(v_report_id, 'reviewing', 'unauthorized attempt');
  EXCEPTION WHEN raise_exception THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'TEST_FAIL: non-moderator changed report status';
  END IF;

  -- A moderator without the adult-operator appointment cannot read or decide reports.
  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', jsonb_build_object('role', 'moderator'),
    'user_metadata', '{}'::jsonb
  );
  v_claims := v_claims || jsonb_build_object('session_id', v_session_b);
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  v_rejected := false;
  BEGIN
    PERFORM * FROM public.list_reports('new');
  EXCEPTION WHEN raise_exception THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'TEST_FAIL: unverified moderator read the report queue';
  END IF;

  v_rejected := false;
  BEGIN
    PERFORM public.update_report_status(v_report_id, 'reviewing', 'unauthorized adult check');
  EXCEPTION WHEN raise_exception THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'TEST_FAIL: unverified moderator changed report status';
  END IF;

  -- A specifically appointed and verified operator can read and decide; action is audited.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', jsonb_build_object('role', 'moderator'),
    'user_metadata', '{}'::jsonb
  );
  v_claims := v_claims || jsonb_build_object('session_id', v_session_a);
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  PERFORM set_config('request.jwt.claims', v_claims::text, true);
  PERFORM public.update_report_status(v_report_id, 'reviewing', 'audit checked');

  SELECT count(*) INTO v_count
  FROM public.report_logs
  WHERE report_id = v_report_id
    AND new_status = 'reviewing';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'TEST_FAIL: verified adult operator decision was not audited';
  END IF;

  -- Blocking must hide previous DMs from both participants and deny new DMs.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  INSERT INTO public.blocks(blocker_id, blocked_id)
  VALUES (v_user_a, v_user_b);

  SELECT count(*) INTO v_count
  FROM public.direct_messages
  WHERE id = v_dm_id;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'TEST_FAIL: blocker still sees blocked conversation';
  END IF;

  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  SELECT count(*) INTO v_count
  FROM public.direct_messages
  WHERE id = v_dm_id;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'TEST_FAIL: blocked account still sees blocked conversation';
  END IF;

  v_rejected := false;
  BEGIN
    INSERT INTO public.direct_messages(sender_id, recipient_id, body)
    VALUES (v_user_b, v_user_a, 'blocked send attempt');
  EXCEPTION WHEN insufficient_privilege THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'TEST_FAIL: blocked DM insert was not denied';
  END IF;

  -- The only group administrator leaves: the remaining member must become admin.
  v_claims := jsonb_build_object(
    'sub', v_user_a, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_a::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  -- A creator cannot bypass ownership transfer with a direct membership DELETE.
  DELETE FROM public.group_members
  WHERE group_id = v_public_group_id
    AND user_id = v_user_a;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'TEST_FAIL: direct deletion removed the current group creator';
  END IF;

  -- The supported leave RPC transfers creator and admin rights atomically.
  PERFORM public.leave_group(v_public_group_id);

  v_claims := jsonb_build_object(
    'sub', v_user_b, 'role', 'authenticated',
    'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb
  );
  PERFORM set_config('request.jwt.claim.sub', v_user_b::text, true);
  v_claims := v_claims || jsonb_build_object(
    'session_id',
    CASE WHEN (v_claims ->> 'sub')::uuid = v_user_a THEN v_session_a ELSE v_session_b END
  );
  PERFORM set_config('request.jwt.claims', v_claims::text, true);

  IF NOT private.is_group_admin(v_public_group_id)
     OR NOT EXISTS (
       SELECT 1 FROM public.groups
       WHERE id = v_public_group_id AND created_by = v_user_b
     ) THEN
    RAISE EXCEPTION 'TEST_FAIL: remaining member was not promoted after creator exit';
  END IF;

  -- If the final member leaves through the supported RPC, the group is removed.
  SELECT g.id INTO v_private_group_id
  FROM public.create_group(
    'Audit empty ' || substr(gen_random_uuid()::text, 1, 8),
    'Temporary last-member exit test',
    false
  ) AS g;

  PERFORM public.leave_group(v_private_group_id);

  IF EXISTS (SELECT 1 FROM public.groups WHERE id = v_private_group_id) THEN
    RAISE EXCEPTION 'TEST_FAIL: empty group remains after its final member leaves';
  END IF;

  RAISE NOTICE 'PASS: helper isolation, groups, invitations, group messages/read receipts, DMs/read receipts, Match, report privacy, moderator-only decision/audit, symmetric block enforcement, admin succession and empty-group cleanup';
END
$audit$;

ROLLBACK;
