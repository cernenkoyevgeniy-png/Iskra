-- ISKRA 087: account enforcement, independent appeals, chat safety triage,
-- privacy-minimized error telemetry and metadata-only alert delivery.
BEGIN;

DO $test$
DECLARE
  v_tables text[] := ARRAY[
    'private.account_enforcements',
    'private.account_enforcement_appeals',
    'private.account_safety_reviewers',
    'private.account_enforcement_audit',
    'private.chat_safety_flags',
    'private.chat_safety_flag_audit',
    'private.moderation_alert_outbox',
    'private.client_error_events'
  ];
  v_table text;
  v_public_invoker text[] := ARRAY[
    'public.search_moderation_accounts(text)',
    'public.apply_account_enforcement(uuid,text,integer,text,text)',
    'public.revoke_account_enforcement(uuid,text)',
    'public.get_my_account_enforcement_status()',
    'public.create_account_enforcement_appeal(uuid,text)',
    'public.list_my_account_enforcement_appeals()',
    'public.list_account_enforcement_appeals()',
    'public.review_account_enforcement_appeal(uuid,text,text)',
    'public.list_chat_safety_flags(text)',
    'public.review_chat_safety_flag(uuid,text,text,boolean)',
    'public.report_client_error(text,text,text)',
    'public.list_client_error_summary()',
    'public.list_moderation_alert_summary()'
  ];
  v_function text;
  v_oid regprocedure;
  v_is_definer boolean;
  v_def text;
  v_count integer;
BEGIN
  FOREACH v_table IN ARRAY v_tables LOOP
    IF NOT (SELECT c.relrowsecurity FROM pg_class c WHERE c.oid = to_regclass(v_table)) THEN
      RAISE EXCEPTION 'RLS must be enabled on %', v_table;
    END IF;
    IF has_table_privilege('anon', v_table, 'SELECT')
       OR has_table_privilege('authenticated', v_table, 'SELECT')
       OR has_table_privilege('anon', v_table, 'INSERT')
       OR has_table_privilege('authenticated', v_table, 'INSERT')
       OR has_table_privilege('anon', v_table, 'UPDATE')
       OR has_table_privilege('authenticated', v_table, 'UPDATE')
       OR has_table_privilege('anon', v_table, 'DELETE')
       OR has_table_privilege('authenticated', v_table, 'DELETE') THEN
      RAISE EXCEPTION 'Private safety table has direct browser grants: %', v_table;
    END IF;
    IF EXISTS (
      SELECT 1 FROM pg_policies
      WHERE schemaname = split_part(v_table, '.', 1)
        AND tablename = split_part(v_table, '.', 2)
    ) THEN
      RAISE EXCEPTION 'Private safety table must have no direct policies: %', v_table;
    END IF;
  END LOOP;

  FOREACH v_function IN ARRAY v_public_invoker LOOP
    v_oid := v_function::regprocedure;
    SELECT p.prosecdef INTO v_is_definer FROM pg_proc p WHERE p.oid = v_oid;
    IF v_is_definer THEN
      RAISE EXCEPTION 'User-facing wrapper must be SECURITY INVOKER: %', v_function;
    END IF;
    IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'Anonymous role must not execute safety RPC: %', v_function;
    END IF;
    IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'Authenticated role must execute scoped wrapper: %', v_function;
    END IF;
  END LOOP;

  SELECT p.prosrc INTO v_def
  FROM pg_proc p
  WHERE p.oid = 'private.iskra_rpc_list_reports(text)'::regprocedure;
  IF position('private.is_verified_safety_operator()' IN v_def) = 0
     OR position('ORDER BY r.created_at DESC' IN v_def) = 0 THEN
    RAISE EXCEPTION 'Legacy report queue must require the verified adult operator and return newest reports first';
  END IF;

  SELECT p.prosrc INTO v_def
  FROM pg_proc p
  WHERE p.oid = 'private.iskra_rpc_update_report_status(uuid,text,text)'::regprocedure;
  IF position('private.is_verified_safety_operator()' IN v_def) = 0
     OR position('p_new_status IS NULL' IN v_def) = 0 THEN
    RAISE EXCEPTION 'Legacy report decisions must require the verified adult operator and reject NULL status';
  END IF;

  SELECT p.prosrc INTO v_def
  FROM pg_proc p
  WHERE p.oid = 'private.iskra_rpc_count_new_reports()'::regprocedure;
  IF position('private.is_verified_safety_operator()' IN v_def) = 0 THEN
    RAISE EXCEPTION 'Moderator badge count must require the verified adult operator';
  END IF;

  SELECT p.prosrc INTO v_def
  FROM pg_proc p
  WHERE p.oid = 'private.iskra_rpc_dispatch_moderation_alerts(integer)'::regprocedure;
  IF position('last_error_code = ''retry_limit_reached''' IN v_def) = 0
     OR position('o.attempts >= 10' IN v_def) = 0
     OR position('o.attempts < 10' IN v_def) = 0 THEN
    RAISE EXCEPTION 'Stale alert jobs must reach a terminal state at the retry limit, including after worker crashes';
  END IF;

  FOREACH v_function IN ARRAY ARRAY[
    'public.dispatch_moderation_alerts(integer)',
    'public.mark_moderation_alert_delivered(uuid)',
    'public.mark_moderation_alert_failed(uuid,text)'
  ] LOOP
    v_oid := v_function::regprocedure;
    SELECT p.prosecdef, pg_get_functiondef(p.oid)
      INTO v_is_definer, v_def
    FROM pg_proc p WHERE p.oid = v_oid;
    IF NOT v_is_definer THEN
      RAISE EXCEPTION 'Alert dispatcher wrapper must be SECURITY DEFINER: %', v_function;
    END IF;
    IF NOT (SELECT COALESCE(p.proconfig @> ARRAY['search_path=""']::text[], false)
            FROM pg_proc p WHERE p.oid = v_oid) THEN
      RAISE EXCEPTION 'Alert dispatcher must lock empty search_path: %', v_function;
    END IF;
    IF has_function_privilege('anon', v_oid, 'EXECUTE')
       OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'Only service_role may execute alert dispatcher: %', v_function;
    END IF;
    IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'service_role must execute alert dispatcher: %', v_function;
    END IF;
  END LOOP;

  IF NOT (SELECT p.prosrc ILIKE '%private.account_enforcements%'
          FROM pg_proc p
          WHERE p.oid = 'private.is_current_user_active()'::regprocedure) THEN
    RAISE EXCEPTION 'Shared active-account guard must enforce account_enforcements';
  END IF;

  -- Restricted users must retain a narrowly scoped status and appeal path.
  IF (SELECT p.prosrc ILIKE '%is_current_user_active%'
      FROM pg_proc p
      WHERE p.oid = 'private.iskra_rpc_get_my_account_enforcement_status()'::regprocedure) THEN
    RAISE EXCEPTION 'Restriction status RPC must remain accessible while restricted';
  END IF;
  IF (SELECT p.prosrc ILIKE '%is_current_user_active%'
      FROM pg_proc p
      WHERE p.oid = 'private.iskra_rpc_create_account_enforcement_appeal(uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION 'Appeal submission RPC must remain accessible while restricted';
  END IF;

  SELECT count(*) INTO v_count
  FROM private.iskra_classify_chat_content('Покажи домашний адрес и код из смс');
  IF v_count < 1 THEN
    RAISE EXCEPTION 'Chat classifier did not identify a personal-data request signal';
  END IF;

  SELECT count(*) INTO v_count
  FROM private.iskra_classify_chat_content('Я найду тебя и расправлюсь с тобой');
  IF v_count < 1 THEN
    RAISE EXCEPTION 'Chat classifier did not identify a threat signal';
  END IF;

  SELECT count(*) INTO v_count
  FROM private.iskra_classify_chat_content('Привет! Увидимся завтра на тренировке.');
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'Chat classifier produced a false-positive signal for a benign example';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'direct_messages_chat_safety_triage' AND NOT tgisinternal
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'group_messages_chat_safety_triage' AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'Both DM and group-message safety triage triggers must exist';
  END IF;

  SELECT p.prosrc INTO v_def
  FROM pg_proc p
  WHERE p.oid = 'private.iskra_rpc_review_chat_safety_flag(uuid,text,text,boolean)'::regprocedure;
  IF position('v_current_status IN (''resolved'', ''ignored'')' IN v_def) = 0
     OR position('p_new_status IS NULL OR p_new_status NOT IN' IN v_def) = 0 THEN
    RAISE EXCEPTION 'Chat-safety review must reject closed-flag repeats and NULL status input';
  END IF;

  IF has_function_privilege('anon', 'private.iskra_classify_chat_content(text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'private.iskra_classify_chat_content(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Internal chat classifier must not be directly executable by client roles';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'private'
      AND table_name = 'chat_safety_flags'
      AND column_name IN ('message_body', 'message_body_snapshot', 'details')
  ) THEN
    RAISE EXCEPTION 'Automated chat flags must not duplicate message content';
  END IF;

  IF has_table_privilege('anon', 'private.account_safety_reviewers', 'INSERT')
     OR has_table_privilege('authenticated', 'private.account_safety_reviewers', 'INSERT')
     OR has_table_privilege('anon', 'private.account_safety_reviewers', 'UPDATE')
     OR has_table_privilege('authenticated', 'private.account_safety_reviewers', 'UPDATE') THEN
    RAISE EXCEPTION 'Reviewer allow-list must be database-owner managed';
  END IF;
END;
$test$;

ROLLBACK;
