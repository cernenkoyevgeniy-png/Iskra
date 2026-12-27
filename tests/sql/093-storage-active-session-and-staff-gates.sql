-- ISKRA 093: Storage operations must enforce the same live-session and
-- owner-controlled operator gates as ordinary RPCs. Synthetic fixtures only.
BEGIN;

DO $test$
DECLARE
  v_user uuid := gen_random_uuid();
  v_creator uuid := gen_random_uuid();
  v_session uuid := gen_random_uuid();
  v_pending_match uuid := gen_random_uuid();
  v_public_match uuid := gen_random_uuid();
  v_comment uuid := gen_random_uuid();
  v_pending_cover text;
  v_public_cover text;
  v_comment_image text;
  v_orphan_image text;
  v_upload_image text;
  v_allowed boolean;
BEGIN
  INSERT INTO auth.users (
    id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES
  (
    v_user, 'authenticated', 'authenticated',
    'storage-stale-moderator-' || v_user::text || '@example.invalid',
    '{"role":"moderator"}'::jsonb,
    jsonb_build_object('nickname', 'storage_stale_' || substr(v_user::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'),
    now(), now()
  ),
  (
    v_creator, 'authenticated', 'authenticated',
    'storage-match-owner-' || v_creator::text || '@example.invalid',
    '{}'::jsonb,
    jsonb_build_object('nickname', 'storage_owner_' || substr(v_creator::text, 1, 8),
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'),
    now(), now()
  );

  INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
  VALUES (v_session, v_user, now(), now());

  v_pending_cover := v_creator::text || '/' || v_pending_match::text
    || '/cover/' || gen_random_uuid()::text || '.jpg';
  v_public_cover := v_creator::text || '/' || v_public_match::text
    || '/cover/' || gen_random_uuid()::text || '.jpg';
  v_comment_image := v_creator::text || '/' || v_public_match::text
    || '/comments/' || gen_random_uuid()::text || '.jpg';
  v_orphan_image := v_user::text || '/' || v_public_match::text
    || '/comments/' || gen_random_uuid()::text || '.jpg';
  v_upload_image := v_user::text || '/' || v_public_match::text
    || '/comments/' || gen_random_uuid()::text || '.jpg';

  INSERT INTO public.events (
    id, created_by, title, description, sport_key, starts_at, ends_at, city,
    organizer_name, venue_name, venue_area, capacity, public_venue_confirmed,
    adult_supervision_confirmed, status, event_type, image_path
  ) VALUES
  (
    v_pending_match, v_creator, 'Pending cover audit', 'Synthetic pending match fixture',
    'volleyball', now() + interval '2 days', now() + interval '2 days 2 hours', 'Москва',
    'Test team', 'Public sports hall', 'Central', 10, true, true, 'pending', 'match',
    v_pending_cover
  ),
  (
    v_public_match, v_creator, 'Public cover audit', 'Synthetic approved match fixture',
    'volleyball', now() + interval '3 days', now() + interval '3 days 2 hours', 'Москва',
    'Test team', 'Public sports hall', 'Central', 10, true, true, 'approved', 'match',
    v_public_cover
  );

  INSERT INTO public.match_comments (
    id, event_id, author_id, body, image_path, image_status
  ) VALUES (
    v_comment, v_public_match, v_creator, 'Synthetic image evidence fixture',
    v_comment_image, 'rejected'
  );

  INSERT INTO public.match_comment_image_moderation_logs (
    comment_id, moderator_id, decision, note, image_path
  ) VALUES (
    v_comment, v_user, 'rejected', 'Synthetic security regression fixture', v_comment_image
  );

  -- Simulate a stale moderator claim and a stale event-safety singleton, but
  -- deliberately omit any active private.safety_staff_assignments appointment.
  -- This reproduces the legacy condition where JWT/config drift could grant
  -- staff-only access without a currently appointed safety operator.
  UPDATE private.event_safety_config
  SET operator_user_id = v_user,
      operator_verified = true,
      publishing_enabled = true,
      updated_at = now()
  WHERE singleton = true;

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_user, 'role', 'authenticated', 'session_id', v_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  IF private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Stale moderator claim unexpectedly became an active safety appointment';
  END IF;

  SELECT private.iskra_match_media_can_read(v_pending_cover) INTO v_allowed;
  IF v_allowed THEN
    RAISE EXCEPTION 'Stale moderator metadata can read a pending match cover without an active staff appointment';
  END IF;

  SELECT private.iskra_match_media_can_read(v_comment_image) INTO v_allowed;
  IF v_allowed THEN
    RAISE EXCEPTION 'Stale moderator metadata can read rejected comment-image evidence without an active staff appointment';
  END IF;

  SELECT private.iskra_match_media_can_delete(v_comment_image) INTO v_allowed;
  IF v_allowed THEN
    RAISE EXCEPTION 'Stale moderator metadata can delete rejected comment-image evidence without an active staff appointment';
  END IF;

  -- Active ordinary accounts may upload a comment image while the match board
  -- is open; this positive control guards against over-blocking the feature.
  SELECT private.iskra_match_media_can_insert(v_upload_image, 'image/jpeg', 1024)
    INTO v_allowed;
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'An active account could not upload an allowed comment image';
  END IF;

  EXECUTE 'RESET ROLE';

  -- A server-side suspension does not necessarily terminate an existing JWT.
  -- Storage must independently apply is_current_user_active() to every action.
  INSERT INTO private.account_enforcements (
    target_user_id, enforcement_type, reason_code, public_message,
    moderator_id, starts_at, ends_at
  ) VALUES (
    v_user, 'suspension', 'safety', 'Synthetic storage suspension test.',
    v_creator, now(), now() + interval '1 hour'
  );

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_user, 'role', 'authenticated', 'session_id', v_session,
    'app_metadata', jsonb_build_object('role', 'moderator')
  )::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  SELECT private.iskra_match_media_can_insert(v_upload_image, 'image/jpeg', 1024)
    INTO v_allowed;
  IF v_allowed THEN
    RAISE EXCEPTION 'A suspended account can still upload match media through Storage RLS';
  END IF;

  SELECT private.iskra_match_media_can_read(v_public_cover) INTO v_allowed;
  IF v_allowed THEN
    RAISE EXCEPTION 'A suspended account can still read match media through Storage RLS';
  END IF;

  SELECT private.iskra_match_media_can_delete(v_orphan_image) INTO v_allowed;
  IF v_allowed THEN
    RAISE EXCEPTION 'A suspended account can still delete Storage objects through Storage RLS';
  END IF;

  EXECUTE 'RESET ROLE';
END;
$test$;

ROLLBACK;
