-- Regression checks for private helper oracle reduction.
-- Run against an isolated Supabase test project. Changes are rolled back.
BEGIN;

-- Create two disposable, consented accounts so this regression works on an empty database.
DO $fixtures$
DECLARE
  v_actor uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_session_actor uuid := gen_random_uuid();
  v_session_other uuid := gen_random_uuid();
  v_nickname_a text := 'helper_a_' || substr(gen_random_uuid()::text, 1, 8);
  v_nickname_b text := 'helper_b_' || substr(gen_random_uuid()::text, 1, 8);
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_actor, 'authenticated', 'authenticated',
    'helper-' || v_actor::text || '@example.invalid',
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
    v_other, 'authenticated', 'authenticated',
    'helper-' || v_other::text || '@example.invalid',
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
    (v_session_actor, v_actor, now(), now()),
    (v_session_other, v_other, now(), now());

  PERFORM set_config('iskra.helper.session_actor', v_session_actor::text, true);
  PERFORM set_config('iskra.helper.session_other', v_session_other::text, true);
END;
$fixtures$;

DO $$
DECLARE
  v_actor uuid;
  v_other uuid;
  v_session_actor uuid := current_setting('iskra.helper.session_actor')::uuid;
  v_session_other uuid := current_setting('iskra.helper.session_other')::uuid;
  v_policy text;
  v_definition text;
BEGIN
  SELECT id INTO v_actor FROM auth.users ORDER BY id LIMIT 1;
  SELECT id INTO v_other FROM auth.users WHERE id <> v_actor ORDER BY id LIMIT 1;
  IF v_actor IS NULL OR v_other IS NULL THEN
    RAISE EXCEPTION 'two disposable auth users are required';
  END IF;

  IF has_function_privilege('authenticated', 'private.get_dm_privacy(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.has_match(uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.has_prior_dm(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'direct client execution of cross-user helper oracles must be revoked';
  END IF;

  IF NOT has_function_privilege('authenticated', 'private.can_send_direct_message(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated users need the scoped direct-message policy helper';
  END IF;

  IF NOT has_function_privilege('authenticated', 'private.has_block(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated policies need the caller-scoped block helper';
  END IF;

  SELECT pg_get_functiondef('private.has_block(uuid,uuid)'::regprocedure)
  INTO v_definition;
  IF position('auth.uid()' in v_definition) = 0
     OR position('IS DISTINCT FROM' in v_definition) = 0 THEN
    RAISE EXCEPTION 'has_block must require at least one endpoint to be the caller';
  END IF;

  SELECT pg_get_functiondef('private.can_send_direct_message(uuid)'::regprocedure)
  INTO v_definition;
  IF position('auth.uid()' in v_definition) = 0
     OR position('private.has_block' in v_definition) = 0
     OR position('private.has_match' in v_definition) = 0
     OR position('private.has_prior_dm' in v_definition) = 0 THEN
    RAISE EXCEPTION 'scoped DM helper must enforce caller, block and recipient privacy checks';
  END IF;

  SELECT with_check INTO v_policy
  FROM pg_policies
  WHERE schemaname = 'public'
    AND tablename = 'direct_messages'
    AND policyname = 'dm_insert_own';
  IF v_policy IS NULL
     OR position('private.can_send_direct_message' in v_policy) = 0
     OR position('private.get_dm_privacy' in v_policy) > 0
     OR position('private.has_match' in v_policy) > 0
     OR position('private.has_prior_dm' in v_policy) > 0 THEN
    RAISE EXCEPTION 'DM insert policy must call only the scoped helper';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'private.has_block(uuid,uuid)'::regprocedure
      AND (NOT p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'has_block must be SECURITY DEFINER with empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = 'private.can_send_direct_message(uuid)'::regprocedure
      AND (NOT p.prosecdef OR NOT (p.proconfig @> ARRAY['search_path=""']))
  ) THEN
    RAISE EXCEPTION 'can_send_direct_message must be SECURITY DEFINER with empty search_path';
  END IF;

  -- Direct probing of an unrelated pair must not return cross-user block state.
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_actor,'role','authenticated','session_id',v_session_actor)::text,
    true
  );
  IF private.has_block(v_other, '00000000-0000-4000-8000-000000000099'::uuid) THEN
    RAISE EXCEPTION 'has_block returned a result for a pair unrelated to the caller';
  END IF;
END;
$$;

DO $$
DECLARE
  v_actor uuid;
  v_recipient uuid;
  v_user_a uuid;
  v_user_b uuid;
BEGIN
  SELECT a.id, b.id
  INTO v_actor, v_recipient
  FROM auth.users a
  JOIN auth.users b ON a.id <> b.id
  WHERE NOT EXISTS (
    SELECT 1 FROM public.blocks x
    WHERE (x.blocker_id=a.id AND x.blocked_id=b.id)
       OR (x.blocker_id=b.id AND x.blocked_id=a.id)
  )
  AND NOT EXISTS (
    SELECT 1 FROM public.matches m
    WHERE (m.user_a=a.id AND m.user_b=b.id)
       OR (m.user_a=b.id AND m.user_b=a.id)
  )
  AND NOT EXISTS (
    SELECT 1 FROM public.direct_messages d
    WHERE (d.sender_id=a.id AND d.recipient_id=b.id)
       OR (d.sender_id=b.id AND d.recipient_id=a.id)
  )
  ORDER BY a.id,b.id
  LIMIT 1;

  IF v_actor IS NULL OR v_recipient IS NULL THEN
    RAISE EXCEPTION 'No clean test user pair available';
  END IF;

  v_user_a := LEAST(v_actor,v_recipient);
  v_user_b := GREATEST(v_actor,v_recipient);

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_actor,'role','authenticated','session_id',v_session_actor)::text,
    true
  );

  UPDATE public.profiles SET dm_privacy='all' WHERE id=v_recipient;
  IF NOT private.can_send_direct_message(v_recipient) THEN
    RAISE EXCEPTION 'dm_privacy=all should permit an unblocked recipient';
  END IF;

  UPDATE public.profiles SET dm_privacy='matches' WHERE id=v_recipient;
  IF private.can_send_direct_message(v_recipient) THEN
    RAISE EXCEPTION 'dm_privacy=matches should deny a non-match';
  END IF;

  INSERT INTO public.matches(user_a,user_b) VALUES(v_user_a,v_user_b);
  IF NOT private.can_send_direct_message(v_recipient) THEN
    RAISE EXCEPTION 'dm_privacy=matches should permit a mutual match';
  END IF;
  DELETE FROM public.matches WHERE user_a=v_user_a AND user_b=v_user_b;

  UPDATE public.profiles SET dm_privacy='none' WHERE id=v_recipient;
  IF private.can_send_direct_message(v_recipient) THEN
    RAISE EXCEPTION 'dm_privacy=none should deny until a conversation already exists';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_recipient,'role','authenticated','session_id',v_session_other)::text,
    true
  );
  INSERT INTO public.direct_messages(sender_id,recipient_id,body)
  VALUES(v_recipient,v_actor,'regression fixture');

  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub',v_actor,'role','authenticated','session_id',v_session_actor)::text,
    true
  );
  IF NOT private.can_send_direct_message(v_recipient) THEN
    RAISE EXCEPTION 'dm_privacy=none should permit an existing conversation';
  END IF;

  INSERT INTO public.blocks(blocker_id,blocked_id) VALUES(v_actor,v_recipient);
  IF private.can_send_direct_message(v_recipient) THEN
    RAISE EXCEPTION 'a block must override every DM privacy mode';
  END IF;
END;
$$;

ROLLBACK;
