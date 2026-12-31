-- ISKRA functional SQL regression: two synthetic accounts and a disposable group.
-- All Auth, profile, message, membership and rate-limit rows are rolled back.
BEGIN;

DO $fixture$
DECLARE
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_session_a uuid := gen_random_uuid();
  v_session_b uuid := gen_random_uuid();
  v_session_c uuid := gen_random_uuid();
  v_group uuid := gen_random_uuid();
  v_other_group uuid := gen_random_uuid();
  v_dm_peer uuid;
  v_dm_self uuid;
  v_dm_blocked uuid;
  v_dm_deleted uuid;
  v_group_message uuid;
  v_system_message uuid;
  v_private_message uuid;
  v_result record;
  v_total integer;
  v_direct integer;
  v_group_count integer;
  v_first_id uuid;
  v_first_created_at timestamptz;
  v_next_count integer;
BEGIN
  INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_a, 'authenticated', 'authenticated', 'search-a-' || v_a::text || '@example.invalid', '{}'::jsonb,
      jsonb_build_object('nickname', 'search_a', 'accepted_community_rules_version', '1.0',
        'accepted_personal_data_consent_version', '1.0', 'accepted_privacy_policy_version', '0.1'), now(), now()),
    (v_b, 'authenticated', 'authenticated', 'search-b-' || v_b::text || '@example.invalid', '{}'::jsonb,
      jsonb_build_object('nickname', 'search_b', 'accepted_community_rules_version', '1.0',
        'accepted_personal_data_consent_version', '1.0', 'accepted_privacy_policy_version', '0.1'), now(), now()),
    (v_c, 'authenticated', 'authenticated', 'search-c-' || v_c::text || '@example.invalid', '{}'::jsonb,
      jsonb_build_object('nickname', 'search_c', 'accepted_community_rules_version', '1.0',
        'accepted_personal_data_consent_version', '1.0', 'accepted_privacy_policy_version', '0.1'), now(), now());

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES
    (v_session_a, v_a, now(), now()),
    (v_session_b, v_b, now(), now()),
    (v_session_c, v_c, now(), now());

  INSERT INTO public.profiles (id, nickname, city)
  VALUES
    (v_a, 'search_a', 'Москва'),
    (v_b, 'search_b', 'Москва'),
    (v_c, 'search_c', 'Москва')
  ON CONFLICT (id) DO UPDATE SET nickname = EXCLUDED.nickname;

  -- Create two groups, then enroll A and B only in the first one.
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_a, 'role', 'authenticated', 'session_id', v_session_a,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);

  INSERT INTO public.groups (id, name, description, created_by, is_public, city, sport_key)
  VALUES (v_group, 'Search group visible', '', v_a, true, 'Москва', 'volleyball');

  INSERT INTO public.group_members (group_id, user_id, is_admin)
  VALUES (v_group, v_a, true);

  PERFORM set_config('request.jwt.claim.sub', v_c::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_c, 'role', 'authenticated', 'session_id', v_session_c,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);
  INSERT INTO public.groups (id, name, description, created_by, is_public, city, sport_key)
  VALUES (v_other_group, 'Search group private', '', v_c, false, 'Москва', 'volleyball');
  INSERT INTO public.group_members (group_id, user_id, is_admin)
  VALUES (v_other_group, v_c, true);

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_b, 'role', 'authenticated', 'session_id', v_session_b,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);
  INSERT INTO public.group_members (group_id, user_id, is_admin)
  VALUES (v_group, v_b, false);

  -- B sends a searchable DM and group message to/inside the shared conversation.
  INSERT INTO public.direct_messages (sender_id, recipient_id, body)
  VALUES (v_b, v_a, 'Волейбол тренировка после уроков')
  RETURNING id INTO v_dm_peer;

  INSERT INTO public.group_messages (group_id, sender_id, body, message_type)
  VALUES (v_group, v_b, 'Волейбол игра в субботу', 'user')
  RETURNING id INTO v_group_message;

  INSERT INTO public.group_messages (group_id, sender_id, body, message_type)
  VALUES (v_group, v_b, 'Волейбол системное событие', 'system')
  RETURNING id INTO v_system_message;

  -- C sends a message to A, but A blocks C: the history must not be searchable.
  PERFORM set_config('request.jwt.claim.sub', v_c::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_c, 'role', 'authenticated', 'session_id', v_session_c,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);
  INSERT INTO public.direct_messages (sender_id, recipient_id, body)
  VALUES (v_c, v_a, 'Волейбол закрытый диалог')
  RETURNING id INTO v_dm_blocked;

  INSERT INTO public.group_messages (group_id, sender_id, body, message_type)
  VALUES (v_other_group, v_c, 'Волейбол секрет другой группы', 'user')
  RETURNING id INTO v_private_message;

  -- A's own messages are searchable in a direct conversation.
  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_a, 'role', 'authenticated', 'session_id', v_session_a,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);

  INSERT INTO public.direct_messages (sender_id, recipient_id, body)
  VALUES (v_a, v_b, 'Волейбол мой план')
  RETURNING id INTO v_dm_self;

  PERFORM set_config('request.jwt.claim.sub', v_b::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_b, 'role', 'authenticated', 'session_id', v_session_b,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);
  INSERT INTO public.direct_messages (sender_id, recipient_id, body, deleted_at)
  VALUES (v_b, v_a, 'Волейбол удалённое сообщение', now())
  RETURNING id INTO v_dm_deleted;

  PERFORM set_config('request.jwt.claim.sub', v_a::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_a, 'role', 'authenticated', 'session_id', v_session_a,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);
  INSERT INTO public.blocks (blocker_id, blocked_id)
  VALUES (v_a, v_c);

  -- User A searches as an active signed-in user.
  SELECT count(*) INTO v_total
  FROM public.search_my_messages('волейбол', 'all', 50, NULL, NULL);

  IF v_total <> 3 THEN
    RAISE EXCEPTION 'Search must return exactly three eligible rows (received %)', v_total;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.search_my_messages('волейбол', 'all', 50, NULL, NULL)
    WHERE message_id = v_dm_peer AND message_type = 'direct' AND other_user_id = v_b
  ) THEN
    RAISE EXCEPTION 'Search must include an incoming direct message from a conversation participant';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.search_my_messages('волейбол', 'all', 50, NULL, NULL)
    WHERE message_id = v_group_message AND message_type = 'group' AND group_id = v_group
  ) THEN
    RAISE EXCEPTION 'Search must include a message from a group the user currently belongs to';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.search_my_messages('волейбол', 'all', 50, NULL, NULL)
    WHERE message_id IN (v_dm_blocked, v_dm_deleted, v_system_message, v_private_message)
  ) THEN
    RAISE EXCEPTION 'Search leaked a blocked, deleted, system or non-member group message';
  END IF;

  SELECT count(*) INTO v_direct
  FROM public.search_my_messages('волейбол', 'direct', 50, NULL, NULL);
  SELECT count(*) INTO v_group_count
  FROM public.search_my_messages('волейбол', 'group', 50, NULL, NULL);

  IF v_direct <> 2 OR v_group_count <> 1 THEN
    RAISE EXCEPTION 'Search scope filters are incorrect (direct %, group %)', v_direct, v_group_count;
  END IF;

  SELECT message_id, created_at, has_more
    INTO v_result
  FROM public.search_my_messages('волейбол', 'all', 1, NULL, NULL);

  IF v_result.message_id IS NULL OR NOT v_result.has_more THEN
    RAISE EXCEPTION 'Search page must return a row and indicate that more results exist';
  END IF;

  v_first_id := v_result.message_id;
  v_first_created_at := v_result.created_at;

  SELECT count(*) INTO v_next_count
  FROM public.search_my_messages('волейбол', 'all', 1, v_first_created_at, v_first_id);

  IF v_next_count <> 1 THEN
    RAISE EXCEPTION 'Keyset cursor must return the next page without repeating the first row';
  END IF;

  -- An account that is not a group member must not see the group's history.
  PERFORM set_config('request.jwt.claim.sub', v_c::text, true);
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', v_c, 'role', 'authenticated', 'session_id', v_session_c,
      'app_metadata', '{}'::jsonb, 'user_metadata', '{}'::jsonb)::text, true);
  SELECT count(*) INTO v_total
  FROM public.search_my_messages('волейбол', 'group', 50, NULL, NULL);

  IF v_total <> 1 OR NOT EXISTS (
    SELECT 1 FROM public.search_my_messages('волейбол', 'group', 50, NULL, NULL)
    WHERE message_id = v_private_message
  ) THEN
    RAISE EXCEPTION 'A group member must only search their own current group history';
  END IF;
END;
$fixture$;

ROLLBACK;
