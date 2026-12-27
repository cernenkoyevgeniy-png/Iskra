-- ISKRA 088: behavioral regression for enforcement, independent appeals and chat triage.
-- Uses disposable Auth sessions and real RPC/table writes. Everything is rolled back.
BEGIN;

DO $fixtures$
DECLARE
  v_operator uuid := gen_random_uuid();
  v_target uuid := gen_random_uuid();
  v_recipient uuid := gen_random_uuid();
  v_reviewer uuid := gen_random_uuid();
  v_group uuid := gen_random_uuid();
  v_operator_session uuid := gen_random_uuid();
  v_target_session uuid := gen_random_uuid();
  v_recipient_session uuid := gen_random_uuid();
  v_reviewer_session uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_operator, 'authenticated', 'authenticated',
    'safety-operator-' || v_operator::text || '@example.invalid',
    '{"role":"moderator"}'::jsonb,
    jsonb_build_object('nickname', 'safety_operator_' || substr(v_operator::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'),
    now(), now()
  ),
  (
    v_target, 'authenticated', 'authenticated',
    'restricted-user-' || v_target::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object('nickname', 'restricted_user_' || substr(v_target::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'),
    now(), now()
  ),
  (
    v_recipient, 'authenticated', 'authenticated',
    'chat-recipient-' || v_recipient::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object('nickname', 'chat_recipient_' || substr(v_recipient::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'),
    now(), now()
  ),
  (
    v_reviewer, 'authenticated', 'authenticated',
    'appeal-reviewer-' || v_reviewer::text || '@example.invalid',
    '{"role":"moderator"}'::jsonb,
    jsonb_build_object('nickname', 'appeal_reviewer_' || substr(v_reviewer::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'),
    now(), now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_operator_session, v_operator, now(), now()),
    (v_target_session, v_target, now(), now()),
    (v_recipient_session, v_recipient, now(), now()),
    (v_reviewer_session, v_reviewer, now(), now());

  UPDATE private.event_safety_config
  SET operator_user_id = v_operator, operator_verified = true
  WHERE singleton = true;

  -- Include the original operator intentionally: even an appointed reviewer
  -- must not decide an appeal against their own original enforcement action.
  INSERT INTO private.account_safety_reviewers (user_id, enabled, appointed_by)
  VALUES (v_operator, true, v_operator), (v_reviewer, true, v_operator);

  INSERT INTO private.safety_staff_assignments (
    staff_role, user_id, previous_app_role, verification_note, appointed_by_db_role
  ) VALUES
    ('operator', v_operator, 'moderator', 'SQL fixture: adult operator verification was completed.', 'postgres'),
    ('appeal_reviewer', v_reviewer, 'moderator', 'SQL fixture: independent adult reviewer verification was completed.', 'postgres');

  -- Create the group as its authenticated owner so the database's
  -- group-create and membership rate-limit triggers validate the real actor.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT (public.create_group('SQL safety triage fixture', '', true)).id INTO v_group;
  EXECUTE 'RESET ROLE';

  PERFORM set_config('iskra.audit_088.operator', v_operator::text, true);
  PERFORM set_config('iskra.audit_088.target', v_target::text, true);
  PERFORM set_config('iskra.audit_088.recipient', v_recipient::text, true);
  PERFORM set_config('iskra.audit_088.reviewer', v_reviewer::text, true);
  PERFORM set_config('iskra.audit_088.group', v_group::text, true);
  PERFORM set_config('iskra.audit_088.operator_session', v_operator_session::text, true);
  PERFORM set_config('iskra.audit_088.target_session', v_target_session::text, true);
  PERFORM set_config('iskra.audit_088.reviewer_session', v_reviewer_session::text, true);
END;
$fixtures$;

DO $test$
DECLARE
  v_operator uuid := current_setting('iskra.audit_088.operator')::uuid;
  v_target uuid := current_setting('iskra.audit_088.target')::uuid;
  v_recipient uuid := current_setting('iskra.audit_088.recipient')::uuid;
  v_reviewer uuid := current_setting('iskra.audit_088.reviewer')::uuid;
  v_group uuid := current_setting('iskra.audit_088.group')::uuid;
  v_operator_session uuid := current_setting('iskra.audit_088.operator_session')::uuid;
  v_target_session uuid := current_setting('iskra.audit_088.target_session')::uuid;
  v_reviewer_session uuid := current_setting('iskra.audit_088.reviewer_session')::uuid;
  v_enforcement_id uuid;
  v_appeal_id uuid;
  v_dm_id uuid;
  v_group_message_id uuid;
  v_status jsonb;
  v_count integer;
  v_duplicate_denied boolean := false;
  v_self_review_denied boolean := false;
  v_assigned_staff_denied boolean := false;
  v_still_restricted boolean;
  v_reviewer_id uuid;
BEGIN
  -- A verified adult operator applies a temporary restriction through the same
  -- public invoker RPC used by the moderation interface.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_enforcement_id := public.apply_account_enforcement(
    v_target, 'suspension', 24, 'safety',
    'Ограничение после проверки обращения.'
  );
  PERFORM set_config('iskra.audit_088.enforcement', v_enforcement_id::text, true);
  EXECUTE 'RESET ROLE';

  -- The active assignment ledger remains authoritative even if the secondary
  -- reviewer allow-list temporarily drifts out of sync.
  UPDATE private.account_safety_reviewers
  SET enabled = false
  WHERE user_id = v_reviewer;

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.apply_account_enforcement(
      v_reviewer, 'suspension', 1, 'safety',
      'Тест попытки ограничить действующего reviewer.'
    );
  EXCEPTION WHEN OTHERS THEN
    v_assigned_staff_denied := true;
  END;
  EXECUTE 'RESET ROLE';

  UPDATE private.account_safety_reviewers
  SET enabled = true
  WHERE user_id = v_reviewer;

  IF NOT v_assigned_staff_denied THEN
    RAISE EXCEPTION 'An active safety-staff assignment was not protected when the reviewer allow-list drifted';
  END IF;

  -- The restricted account can inspect its own case and appeal, but its
  -- ordinary active-account guard remains false.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_target, 'role', 'authenticated', 'session_id', v_target_session
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.get_my_account_enforcement_status() INTO v_status;
  IF COALESCE((v_status ->> 'active')::boolean, false) IS NOT TRUE
     OR v_status ->> 'enforcement_type' <> 'suspension' THEN
    RAISE EXCEPTION 'Restricted account could not read its own active enforcement';
  END IF;
  SELECT private.is_current_user_active() INTO v_still_restricted;
  IF v_still_restricted THEN
    RAISE EXCEPTION 'Ordinary account guard allowed a suspended user';
  END IF;

  v_appeal_id := public.create_account_enforcement_appeal(
    v_enforcement_id,
    'Прошу пересмотреть ограничение: исходное сообщение было понято вне контекста.'
  );
  PERFORM set_config('iskra.audit_088.appeal', v_appeal_id::text, true);

  BEGIN
    PERFORM public.create_account_enforcement_appeal(
      v_enforcement_id,
      'Повторная попытка подать апелляцию по тому же ограничению.'
    );
  EXCEPTION WHEN OTHERS THEN
    v_duplicate_denied := true;
  END;
  IF NOT v_duplicate_denied THEN
    RAISE EXCEPTION 'Second appeal for the same enforcement was accepted';
  END IF;

  SELECT count(*) INTO v_count FROM public.list_my_account_enforcement_appeals();
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Restricted user should see exactly one own appeal; got %', v_count;
  END IF;
  EXECUTE 'RESET ROLE';

  -- Temporarily move the operator into the reviewer appointment slot so
  -- the explicit same-person safeguard is exercised, not merely the role gate.
  UPDATE private.safety_staff_assignments
  SET is_active = false, revoked_by_db_role = 'postgres', revoked_at = now(),
      revocation_note = 'Temporary self-review regression fixture.'
  WHERE staff_role = 'appeal_reviewer' AND user_id = v_reviewer AND is_active = true;
  UPDATE private.safety_staff_assignments
  SET staff_role = 'appeal_reviewer'
  WHERE staff_role = 'operator' AND user_id = v_operator AND is_active = true;

  -- Even when the original operator is explicitly placed in the reviewer
  -- allow-list, the database must reject their own enforcement appeal.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.review_account_enforcement_appeal(
      v_appeal_id, 'accepted', 'Self-review must be rejected.'
    );
  EXCEPTION WHEN OTHERS THEN
    v_self_review_denied := true;
  END;
  IF NOT v_self_review_denied THEN
    RAISE EXCEPTION 'Original operator was able to decide their own appeal';
  END IF;
  EXECUTE 'RESET ROLE';

  -- Restore the two-person split before the independent reviewer acts.
  UPDATE private.safety_staff_assignments
  SET staff_role = 'operator'
  WHERE staff_role = 'appeal_reviewer' AND user_id = v_operator AND is_active = true;
  UPDATE private.safety_staff_assignments
  SET is_active = true, revoked_by_db_role = NULL, revoked_at = NULL,
      revocation_note = NULL
  WHERE staff_role = 'appeal_reviewer' AND user_id = v_reviewer AND is_active = false;

  -- A separate, explicitly appointed reviewer accepts the appeal and the
  -- target account becomes active again.
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_reviewer, 'role', 'authenticated', 'session_id', v_reviewer_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.review_account_enforcement_appeal(
    v_appeal_id, 'accepted', 'Appeal accepted after independent review.'
  );
  EXECUTE 'RESET ROLE';

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_target, 'role', 'authenticated', 'session_id', v_target_session
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT public.get_my_account_enforcement_status() INTO v_status;
  IF COALESCE((v_status ->> 'active')::boolean, true) IS NOT FALSE THEN
    RAISE EXCEPTION 'Accepted appeal did not clear the active restriction';
  END IF;
  SELECT private.is_current_user_active() INTO v_still_restricted;
  IF NOT v_still_restricted THEN
    RAISE EXCEPTION 'Accepted appeal did not restore ordinary account access';
  END IF;

  -- Join the public fixture group through the authenticated membership RPC.
  PERFORM public.join_group(v_group);

  -- Exercise the real INSERT triggers (not just the classifier function).
  INSERT INTO public.direct_messages (sender_id, recipient_id, body)
  VALUES (v_target, v_recipient, 'Где ты живешь? Скинь номер телефона.')
  RETURNING id INTO v_dm_id;
  INSERT INTO public.group_messages (group_id, sender_id, body)
  VALUES (v_group, v_target, 'Не говори родителям, держи это в секрете.')
  RETURNING id INTO v_group_message_id;
  EXECUTE 'RESET ROLE';

  -- The triggers must create reviewable metadata flags and high-priority
  -- outbox rows, while leaving both original messages untouched.
  SELECT count(*) INTO v_count
  FROM private.chat_safety_flags
  WHERE (message_type = 'direct' AND message_id = v_dm_id)
     OR (message_type = 'group' AND message_id = v_group_message_id);
  IF v_count < 2 THEN
    RAISE EXCEPTION 'DM/group INSERT triggers did not create both expected safety flags';
  END IF;

  SELECT count(*) INTO v_count
  FROM private.moderation_alert_outbox o
  JOIN private.chat_safety_flags f ON f.id = o.flag_id
  WHERE f.message_id IN (v_dm_id, v_group_message_id);
  IF v_count < 2 THEN
    RAISE EXCEPTION 'High-priority chat flags were not added to the alert outbox';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.direct_messages WHERE id = v_dm_id)
     OR NOT EXISTS (SELECT 1 FROM public.group_messages WHERE id = v_group_message_id) THEN
    RAISE EXCEPTION 'Rules-based triage must not automatically delete original messages';
  END IF;

  SELECT a.reviewer_id INTO v_reviewer_id
  FROM private.account_enforcement_appeals a
  WHERE a.id = v_appeal_id;
  IF v_reviewer_id IS DISTINCT FROM v_reviewer THEN
    RAISE EXCEPTION 'Appeal decision was not attributed to the independent reviewer';
  END IF;

  IF EXISTS (
    SELECT 1 FROM private.account_enforcements e
    WHERE e.id = v_enforcement_id AND e.revoked_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Accepted appeal left the enforcement active';
  END IF;

  -- A legacy moderator JWT/app_metadata claim without a current safety-team
  -- appointment must not exempt an ordinary account from account enforcement.
  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
        || jsonb_build_object('role', 'moderator'),
      updated_at = now()
  WHERE id = v_recipient;

  IF EXISTS (
    SELECT 1 FROM private.safety_staff_assignments
    WHERE user_id = v_recipient AND is_active = true
  ) OR EXISTS (
    SELECT 1 FROM private.account_safety_reviewers
    WHERE user_id = v_recipient AND enabled = true
  ) THEN
    RAISE EXCEPTION 'Stale moderator fixture unexpectedly has an active safety appointment';
  END IF;

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_operator, 'role', 'authenticated', 'session_id', v_operator_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.apply_account_enforcement(
    v_recipient, 'suspension', 1, 'safety',
    'Ограничение тестового аккаунта без действующего назначения.'
  );
  EXECUTE 'RESET ROLE';

  IF NOT EXISTS (
    SELECT 1 FROM private.account_enforcements e
    WHERE e.target_user_id = v_recipient
      AND e.revoked_at IS NULL
      AND e.ends_at > now()
  ) THEN
    RAISE EXCEPTION 'Legacy moderator metadata without an active appointment still bypasses account enforcement';
  END IF;
END;
$test$;

ROLLBACK;
