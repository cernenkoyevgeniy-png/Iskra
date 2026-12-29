-- ISKRA 095: no legacy moderator-claim bypass for event/comment moderation.
-- All fixtures are synthetic and the enclosing transaction is rolled back.
BEGIN;

DO $test$
DECLARE
  v_user uuid := gen_random_uuid();
  v_author uuid := gen_random_uuid();
  v_session uuid := gen_random_uuid();
  v_approved_event uuid := gen_random_uuid();
  v_pending_event uuid := gen_random_uuid();
  v_comment uuid := gen_random_uuid();
  v_hidden_image text;
  v_error text;
  v_count integer;
  v_image_path text;
  v_status text;
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_user, 'authenticated', 'authenticated',
    'legacy-moderator-' || v_user::text || '@example.invalid',
    '{"role":"moderator"}'::jsonb,
    jsonb_build_object(
      'nickname', 'lgmod_' || substr(v_user::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  ),
  (
    v_author, 'authenticated', 'authenticated',
    'comment-author-' || v_author::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object(
      'nickname', 'author_' || substr(v_author::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    ),
    now(), now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (v_session, v_user, now(), now());

  v_hidden_image := v_author::text || '/' || v_approved_event::text
    || '/comments/' || gen_random_uuid()::text || '.jpg';

  INSERT INTO public.events (
    id, created_by, title, description, sport_key, starts_at, ends_at, city,
    organizer_name, venue_name, venue_area, capacity, public_venue_confirmed,
    adult_supervision_confirmed, status, event_type, image_path
  ) VALUES
  (
    v_approved_event, v_author, 'Synthetic approved match', 'Pentest regression fixture',
    'volleyball', now() + interval '3 days', now() + interval '3 days 2 hours', 'Москва',
    'Synthetic team', 'Public sports hall', 'Central', 10, true, true, 'approved', 'match', NULL
  ),
  (
    v_pending_event, v_author, 'Synthetic pending event', 'Pentest event moderation fixture',
    'volleyball', now() + interval '4 days', now() + interval '4 days 2 hours', 'Москва',
    'Synthetic team', 'Public sports hall', 'Central', 10, true, true, 'pending', 'event', NULL
  );

  INSERT INTO public.match_comments (
    id, event_id, author_id, body, image_path, image_status
  ) VALUES (
    v_comment, v_approved_event, v_author, 'Synthetic comment image fixture',
    v_hidden_image, 'pending'
  );

  -- Reproduce the stale legacy state: moderator JWT + singleton pointer,
  -- but no active row in the owner-controlled assignment ledger.
  UPDATE private.event_safety_config
  SET operator_user_id = v_user,
      operator_verified = true,
      publishing_enabled = true,
      updated_at = now()
  WHERE singleton = true;

  IF EXISTS (
    SELECT 1 FROM private.safety_staff_assignments
    WHERE user_id = v_user AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Synthetic stale moderator unexpectedly has an active appointment';
  END IF;

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_user,
    'role', 'authenticated',
    'session_id', v_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  IF private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Stale moderator unexpectedly passed the current operator predicate';
  END IF;

  v_error := NULL;
  BEGIN
    SELECT count(*) INTO v_count FROM public.list_pending_events();
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Доступ только для назначенного взрослого оператора' THEN
    RAISE EXCEPTION 'Pending-event queue accepted stale moderator metadata: %',
      COALESCE(v_error, 'no error');
  END IF;

  v_error := NULL;
  BEGIN
    PERFORM public.review_event(v_pending_event, 'rejected', 'Synthetic denial', false, false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Доступ только для назначенного взрослого оператора' THEN
    RAISE EXCEPTION 'Event review accepted stale moderator metadata: %',
      COALESCE(v_error, 'no error');
  END IF;

  SELECT count(*) INTO v_count
  FROM public.list_match_comments(v_approved_event, 20, NULL, NULL)
  WHERE id = v_comment;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Ordinary active account could not read the public synthetic comment fixture';
  END IF;

  SELECT image_path INTO v_image_path
  FROM public.list_match_comments(v_approved_event, 20, NULL, NULL)
  WHERE id = v_comment;
  IF v_image_path IS NOT NULL THEN
    RAISE EXCEPTION 'Stale moderator metadata exposed a pending comment-image Storage path';
  END IF;

  v_error := NULL;
  BEGIN
    PERFORM public.delete_match_comment(v_comment);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Удалить чужой комментарий может только действующий взрослый оператор' THEN
    RAISE EXCEPTION 'Comment deletion accepted stale moderator metadata: %',
      COALESCE(v_error, 'no error');
  END IF;

  EXECUTE 'RESET ROLE';

  INSERT INTO private.safety_staff_assignments (
    staff_role,
    user_id,
    previous_app_role,
    verification_note,
    appointed_by_db_role
  ) VALUES (
    'operator',
    v_user,
    'moderator',
    'Synthetic positive-control appointment for SQL regression only.',
    'postgres'
  );

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_user,
    'role', 'authenticated',
    'session_id', v_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  IF NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Current owner-controlled appointment was not accepted';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.list_pending_events()
  WHERE id = v_pending_event;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Active operator could not list the synthetic pending event';
  END IF;

  SELECT count(*) INTO v_count
  FROM public.list_match_comments(v_approved_event, 20, NULL, NULL)
  WHERE id = v_comment;
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Active operator could not read the synthetic match comment fixture';
  END IF;

  SELECT image_path INTO v_image_path
  FROM public.list_match_comments(v_approved_event, 20, NULL, NULL)
  WHERE id = v_comment;
  IF v_image_path IS DISTINCT FROM v_hidden_image THEN
    RAISE EXCEPTION 'Active operator could not see the pending image path for review';
  END IF;

  PERFORM public.review_event(v_pending_event, 'rejected', 'Synthetic positive control', false, false);
  EXECUTE 'RESET ROLE';

  SELECT status INTO v_status FROM public.events WHERE id = v_pending_event;
  IF v_status IS DISTINCT FROM 'rejected' THEN
    RAISE EXCEPTION 'Active operator event decision did not persist within test transaction';
  END IF;

  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.delete_match_comment(v_comment);
  EXECUTE 'RESET ROLE';

  IF EXISTS (SELECT 1 FROM public.match_comments WHERE id = v_comment) THEN
    RAISE EXCEPTION 'Active operator could not remove the synthetic reported comment';
  END IF;
END;
$test$;

ROLLBACK;
