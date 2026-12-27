-- ISKRA 094: legacy moderation queues reject stale moderator claims
-- even when the singleton event-safety row still references the account.
BEGIN;
DO $test$
DECLARE
  v_user uuid := gen_random_uuid();
  v_session uuid := gen_random_uuid();
  v_error text;
  v_count integer;
BEGIN
  INSERT INTO auth.users (id,aud,role,email,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
  VALUES (
    v_user,'authenticated','authenticated',
    'legacy-moderator-'||v_user::text||'@example.invalid',
    '{"role":"moderator"}'::jsonb,
    jsonb_build_object('nickname','lgmod_'||substr(v_user::text,1,8),
      'accepted_community_rules_version','1.0',
      'accepted_personal_data_consent_version','1.0',
      'accepted_privacy_policy_version','0.1'),
    now(),now()
  );
  INSERT INTO auth.sessions(id,user_id,created_at,updated_at)
  VALUES(v_session,v_user,now(),now());

  UPDATE private.event_safety_config
  SET operator_user_id=v_user,operator_verified=true,publishing_enabled=false,updated_at=now()
  WHERE singleton=true;

  IF EXISTS(SELECT 1 FROM private.safety_staff_assignments WHERE user_id=v_user AND is_active=true) THEN
    RAISE EXCEPTION 'Synthetic stale moderator unexpectedly has an active appointment';
  END IF;

  PERFORM set_config('request.jwt.claims',jsonb_build_object(
    'sub',v_user,'role','authenticated','session_id',v_session,
    'app_metadata',jsonb_build_object('role','moderator')
  )::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  IF private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Stale moderator claim passed the owner-controlled operator predicate';
  END IF;

  v_error:=NULL;
  BEGIN
    SELECT count(*) INTO v_count
    FROM public.list_reports('__iskra_pentest_no_matching_status__');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Доступ только для назначенного взрослого оператора' THEN
    RAISE EXCEPTION 'Legacy user-report queue accepted stale moderator metadata: %',
      COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN
    PERFORM public.update_report_status(
      gen_random_uuid(), 'resolved', 'Synthetic stale-role denial check.'
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Доступ только для назначенного взрослого оператора' THEN
    RAISE EXCEPTION 'Legacy user-report decision accepted stale moderator metadata: %',
      COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN
    PERFORM public.count_new_reports();
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Доступ только для назначенного взрослого оператора' THEN
    RAISE EXCEPTION 'Legacy report count accepted stale moderator metadata: %',
      COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_pending_match_comment_images();
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Доступ только для активных модераторов' THEN
    RAISE EXCEPTION 'Pending image queue returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_match_comment_reports(NULL);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Доступ только для модераторов' THEN
    RAISE EXCEPTION 'Match-comment report queue returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_match_comment_report_logs();
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'История доступна только назначенному взрослому оператору' THEN
    RAISE EXCEPTION 'Match-comment audit history returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN PERFORM public.review_match_comment_image(gen_random_uuid(),'rejected','Synthetic denial check');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Доступ только для модераторов' THEN
    RAISE EXCEPTION 'Match image review returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN PERFORM public.review_match_comment_report(gen_random_uuid(),'dismissed','Synthetic denial check',false);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Доступ только для модераторов' THEN
    RAISE EXCEPTION 'Match-comment report review returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN PERFORM public.mark_match_comment_report_image_cleaned(gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Очистка фото доступна только назначенному взрослому оператору' THEN
    RAISE EXCEPTION 'Image cleanup acknowledgement returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_match_reports(NULL);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Очередь жалоб на матчи доступна только назначенному взрослому оператору' THEN
    RAISE EXCEPTION 'Match report queue returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN PERFORM public.review_match_report(gen_random_uuid(),'dismissed','Synthetic denial check',false);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Рассматривать жалобы на матчи может только назначенный взрослый оператор' THEN
    RAISE EXCEPTION 'Match report review returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_match_report_logs();
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'История жалоб на матчи доступна только назначенному взрослому оператору' THEN
    RAISE EXCEPTION 'Match report audit history returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_message_reports(NULL);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Очередь сообщений доступна только назначенному взрослому оператору' THEN
    RAISE EXCEPTION 'Message report queue returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN PERFORM public.review_message_report(gen_random_uuid(),'dismissed','Synthetic denial check',false);
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Решение может принять только назначенный взрослый оператор' THEN
    RAISE EXCEPTION 'Message report review returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN SELECT count(*) INTO v_count FROM public.list_rejected_match_image_cleanup();
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Очередь очистки доступна только назначенному взрослому оператору' THEN
    RAISE EXCEPTION 'Rejected-image cleanup queue returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN PERFORM public.mark_rejected_match_image_cleaned('synthetic/stale/rejected-image.jpg');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT; END;
  IF v_error IS DISTINCT FROM 'Отметить очистку может только назначенный взрослый оператор' THEN
    RAISE EXCEPTION 'Rejected-image cleanup acknowledgement returned the wrong authorization result: %', COALESCE(v_error,'no error');
  END IF;

  EXECUTE 'RESET ROLE';
  INSERT INTO private.safety_staff_assignments(
    staff_role,user_id,previous_app_role,verification_note,appointed_by_db_role
  ) VALUES(
    'operator',v_user,'moderator',
    'Synthetic appointment fixture for the active operator positive control.',
    'postgres'
  );
  PERFORM set_config('request.jwt.claims',jsonb_build_object(
    'sub',v_user,'role','authenticated','session_id',v_session,
    'app_metadata',jsonb_build_object('role','moderator')
  )::text,true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  IF NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'A current owner-controlled staff appointment was not accepted';
  END IF;

  v_error:=NULL;
  BEGIN
    SELECT count(*) INTO v_count
    FROM public.list_reports('__iskra_pentest_no_matching_status__');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  END;
  IF v_error IS NOT NULL OR v_count <> 0 THEN
    RAISE EXCEPTION 'Appointed operator could not safely query an empty user-report filter: % / %',
      COALESCE(v_error,'no error'), v_count;
  END IF;

  v_error:=NULL;
  BEGIN
    PERFORM public.update_report_status(
      gen_random_uuid(), 'resolved', 'Synthetic active-operator positive control.'
    );
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  END;
  IF v_error IS DISTINCT FROM 'Жалоба не найдена' THEN
    RAISE EXCEPTION 'Active operator did not reach the nonexistent-report guard: %',
      COALESCE(v_error,'no error');
  END IF;

  v_error:=NULL;
  BEGIN
    SELECT public.count_new_reports() INTO v_count;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_error=MESSAGE_TEXT;
  END;
  IF v_error IS NOT NULL OR v_count < 0 THEN
    RAISE EXCEPTION 'Active operator report counter failed its positive control: %',
      COALESCE(v_error,'no error');
  END IF;
  EXECUTE 'RESET ROLE';
END;
$test$;
ROLLBACK;
