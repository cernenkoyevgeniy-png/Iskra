-- ISKRA 075: event and match RPCs must reject inactive accounts.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_expected text[] := ARRAY[
    'iskra_rpc_create_event_submission',
    'iskra_rpc_list_events',
    'iskra_rpc_list_my_event_submissions',
    'iskra_rpc_join_event',
    'iskra_rpc_leave_event',
    'iskra_rpc_list_pending_events',
    'iskra_rpc_review_event',
    'iskra_rpc_create_match_submission',
    'iskra_rpc_list_my_match_submissions',
    'iskra_rpc_attach_match_cover_image',
    'iskra_rpc_add_match_comment_with_image',
    'iskra_rpc_count_new_reports'
  ];
  v_name text;
  v_oid oid;
  v_definition text;
  v_operator_helper text;
BEGIN
  v_operator_helper := pg_get_functiondef(
    'private.is_verified_safety_operator()'::regprocedure
  );

  IF position('is_current_user_active' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Verified safety-operator predicate must validate the current account and live Auth session';
  END IF;

  FOREACH v_name IN ARRAY v_expected LOOP
    SELECT p.oid INTO v_oid
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'private'
      AND p.proname = v_name
    ORDER BY p.oid DESC
    LIMIT 1;

    IF v_oid IS NULL THEN
      RAISE EXCEPTION 'Required private RPC is missing: %', v_name;
    END IF;

    v_definition := pg_get_functiondef(v_oid);
    IF position('is_current_user_active' IN v_definition) = 0
       AND position('private.is_verified_safety_operator' IN v_definition) = 0 THEN
      RAISE EXCEPTION 'RPC does not enforce active-account authorization directly or through the verified operator predicate: %', v_name;
    END IF;
  END LOOP;

  IF pg_get_function_result(
    'private.iskra_rpc_list_my_match_submissions()'::regprocedure
  ) NOT LIKE '%image_path text%' THEN
    RAISE EXCEPTION 'My match submissions must preserve the image_path result column';
  END IF;

  IF pg_get_function_result(
    'private.iskra_rpc_list_pending_events()'::regprocedure
  ) NOT LIKE '%image_path text%' THEN
    RAISE EXCEPTION 'Pending event moderation must preserve the image_path result column';
  END IF;
END;
$test$;

ROLLBACK;
