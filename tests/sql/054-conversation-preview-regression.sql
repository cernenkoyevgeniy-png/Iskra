-- Regression test for incoming DM conversation listing and soft-deleted previews.
-- Uses existing test profiles; all fixture messages are rolled back.
BEGIN;
DO $test$
DECLARE
  v_sender uuid := gen_random_uuid();
  v_recipient uuid := gen_random_uuid();
  v_sender_session uuid := gen_random_uuid();
  v_recipient_session uuid := gen_random_uuid();
  v_nickname_a text := 'preview_a_' || substr(gen_random_uuid()::text, 1, 8);
  v_nickname_b text := 'preview_b_' || substr(gen_random_uuid()::text, 1, 8);
  v_older_id uuid;
  v_deleted_id uuid;
  v_conversation record;
BEGIN
  -- The local CI database is intentionally empty. Create disposable users with
  -- the current versioned consent metadata; the surrounding transaction rolls
  -- back auth.users, profiles, consent records and messages after this test.
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_sender, 'authenticated', 'authenticated',
    'preview-' || v_sender::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', v_nickname_a,
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  ),
  (
    v_recipient, 'authenticated', 'authenticated',
    'preview-' || v_recipient::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', v_nickname_b,
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_sender_session, v_sender, now(), now()),
    (v_recipient_session, v_recipient, now(), now());

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_sender)
     OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_recipient) THEN
    RAISE EXCEPTION 'Test auth users did not create their profiles';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_sender::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_sender, 'role', 'authenticated', 'session_id', v_sender_session)::text,
    true
  );

  INSERT INTO public.direct_messages(sender_id, recipient_id, body, created_at)
  VALUES (v_sender, v_recipient, 'temporary unread DM', now() - interval '1 minute')
  RETURNING id INTO v_older_id;

  INSERT INTO public.direct_messages(sender_id, recipient_id, body, created_at)
  VALUES (v_sender, v_recipient, 'temporary deleted DM', now())
  RETURNING id INTO v_deleted_id;

  UPDATE public.direct_messages
  SET body = '', deleted_at = now()
  WHERE id = v_deleted_id;

  PERFORM set_config('request.jwt.claim.sub', v_recipient::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_recipient, 'role', 'authenticated', 'session_id', v_recipient_session)::text,
    true
  );

  SELECT * INTO v_conversation
  FROM public.list_conversations() c
  WHERE c.other_user_id = v_sender;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Incoming conversation was not returned';
  END IF;
  IF v_conversation.last_body <> 'Сообщение удалено' THEN
    RAISE EXCEPTION 'Expected deleted-message placeholder, got: %', v_conversation.last_body;
  END IF;
  IF v_conversation.unread <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one unread non-deleted message, got: %', v_conversation.unread;
  END IF;

  -- The sender must see the same deleted-message placeholder in the other direction.
  PERFORM set_config('request.jwt.claim.sub', v_sender::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', v_sender, 'role', 'authenticated', 'session_id', v_sender_session)::text,
    true
  );
  SELECT * INTO v_conversation
  FROM public.list_conversations() c
  WHERE c.other_user_id = v_recipient;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Outgoing conversation was not returned';
  END IF;
  IF v_conversation.last_body <> 'Сообщение удалено' THEN
    RAISE EXCEPTION 'Sender expected deleted-message placeholder, got: %', v_conversation.last_body;
  END IF;
  IF v_conversation.unread <> 0 THEN
    RAISE EXCEPTION 'Sender must not see unread messages from the other account, got: %', v_conversation.unread;
  END IF;
END;
$test$;
ROLLBACK;
