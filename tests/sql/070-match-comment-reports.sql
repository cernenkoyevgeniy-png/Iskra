-- ISKRA 070: regression checks for match-comment reporting and moderation.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_create text;
  v_list text;
  v_review text;
  v_operator_helper text;
  v_create_public oid := to_regprocedure('public.create_match_comment_report(uuid,text,text)');
  v_list_public oid := to_regprocedure('public.list_match_comment_reports(text)');
  v_review_public oid := to_regprocedure('public.review_match_comment_report(uuid,text,text,boolean)');
BEGIN
  IF to_regclass('public.match_comment_reports') IS NULL
     OR to_regclass('public.match_comment_report_logs') IS NULL THEN
    RAISE EXCEPTION 'Comment report or audit table is missing';
  END IF;

  IF NOT (
    SELECT relrowsecurity FROM pg_class
    WHERE oid = 'public.match_comment_reports'::regclass
  ) OR NOT (
    SELECT relrowsecurity FROM pg_class
    WHERE oid = 'public.match_comment_report_logs'::regclass
  ) THEN
    RAISE EXCEPTION 'Comment report tables must have RLS enabled';
  END IF;

  IF has_table_privilege('authenticated', 'public.match_comment_reports', 'SELECT')
     OR has_table_privilege('authenticated', 'public.match_comment_reports', 'INSERT')
     OR has_table_privilege('authenticated', 'public.match_comment_reports', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.match_comment_report_logs', 'SELECT')
     OR has_table_privilege('authenticated', 'public.match_comment_report_logs', 'INSERT') THEN
    RAISE EXCEPTION 'Clients must not access comment report tables directly';
  END IF;

  IF v_create_public IS NULL OR v_list_public IS NULL OR v_review_public IS NULL THEN
    RAISE EXCEPTION 'Comment report RPC wrappers are missing';
  END IF;
  IF NOT has_function_privilege('authenticated', v_create_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_list_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_review_public, 'EXECUTE')
     OR has_function_privilege('anon', v_create_public, 'EXECUTE')
     OR has_function_privilege('anon', v_list_public, 'EXECUTE')
     OR has_function_privilege('anon', v_review_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Comment report RPC grants are incorrect';
  END IF;

  v_create := pg_get_functiondef(
    'private.iskra_rpc_create_match_comment_report(uuid,text,text)'::regprocedure
  );
  v_list := pg_get_functiondef(
    'private.iskra_rpc_list_match_comment_reports(text)'::regprocedure
  );
  v_review := pg_get_functiondef(
    'private.iskra_rpc_review_match_comment_report(uuid,text,text,boolean)'::regprocedure
  );
  v_operator_helper := pg_get_functiondef(
    'private.is_verified_safety_operator()'::regprocedure
  );

  IF position('is_current_user_active' IN v_create) = 0
     OR position('event_safety_config' IN v_create) = 0
     OR position('operator_user_id' IN v_create) = 0
     OR position('operator_verified' IN v_create) = 0
     OR position('blocks' IN v_create) = 0
     OR position('publishing_enabled' IN v_create) > 0 THEN
    RAISE EXCEPTION 'Creating a report must require the assigned adult operator while remaining available when publishing is paused';
  END IF;

  IF position('private.is_verified_safety_operator' IN v_list) = 0
     OR position('comment_exists' IN v_list) = 0 THEN
    RAISE EXCEPTION 'Report queue must use the active owner-controlled operator predicate';
  END IF;

  IF position('private.is_verified_safety_operator' IN v_review) = 0
     OR position('publishing_enabled' IN v_review) > 0
     OR position('match_comment_report_logs' IN v_review) = 0
     OR position('DELETE FROM public.match_comments' IN v_review) = 0 THEN
    RAISE EXCEPTION 'Review actions must require the assigned adult operator and remain available while publishing is paused';
  END IF;

  IF position('app_metadata' IN v_operator_helper) = 0
     OR position('operator_user_id' IN v_operator_helper) = 0
     OR position('operator_verified' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('is_current_user_active' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Shared operator predicate must enforce live sessions and the owner-controlled appointment ledger';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname = 'match_comment_reports_reporter_comment_uidx'
  ) THEN
    RAISE EXCEPTION 'Duplicate reports per user/comment must be prevented';
  END IF;
END;
$test$;

ROLLBACK;
