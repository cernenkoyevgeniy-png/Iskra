-- ISKRA 071: regression checks for media quotas and report-image cleanup.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_insert text;
  v_delete text;
  v_report_create text;
  v_report_review text;
  v_queue text;
  v_mark text;
  v_logs text;
  v_operator_helper text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'match_comment_reports'
      AND column_name = 'comment_image_path'
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'match_comment_reports'
      AND column_name = 'comment_image_cleaned_at'
  ) THEN
    RAISE EXCEPTION 'Comment report image cleanup snapshot fields are missing';
  END IF;

  v_insert := pg_get_functiondef(
    'private.iskra_match_media_can_insert(text,text,bigint)'::regprocedure
  );
  IF position('match_media_uploads' IN v_insert) = 0
     OR position('interval ''24 hours''' IN v_insert) = 0
     OR position('v_recent_uploads >= 10' IN v_insert) = 0
     OR position('v_total_bytes + p_size > 20971520' IN v_insert) = 0 THEN
    RAISE EXCEPTION 'Match media uploads must enforce per-account daily and storage quotas';
  END IF;

  v_delete := pg_get_functiondef(
    'private.iskra_match_media_can_delete(text)'::regprocedure
  );
  IF position('match_comment_reports' IN v_delete) = 0
     OR position('match_comment_report_logs' IN v_delete) = 0
     OR position('comment_removed' IN v_delete) = 0 THEN
    RAISE EXCEPTION 'Verified operator must be able to clean a reported comment image after removal';
  END IF;

  v_report_create := pg_get_functiondef(
    'private.iskra_rpc_create_match_comment_report(uuid,text,text)'::regprocedure
  );
  v_report_review := pg_get_functiondef(
    'private.iskra_rpc_review_match_comment_report(uuid,text,text,boolean)'::regprocedure
  );
  IF position('publishing_enabled' IN v_report_create) > 0
     OR position('publishing_enabled' IN v_report_review) > 0 THEN
    RAISE EXCEPTION 'Reports and moderation must remain available while new publishing is paused';
  END IF;

  v_queue := pg_get_functiondef(
    'private.iskra_rpc_list_match_comment_reports(text)'::regprocedure
  );
  IF position('comment_image_cleanup_allowed' IN v_queue) = 0
     OR position('comment_image_cleaned_at' IN v_queue) = 0 THEN
    RAISE EXCEPTION 'Report queue must expose an explicit photo cleanup state';
  END IF;

  v_mark := pg_get_functiondef(
    'private.iskra_rpc_mark_match_comment_report_image_cleaned(uuid)'::regprocedure
  );
  v_operator_helper := pg_get_functiondef(
    'private.is_verified_safety_operator()'::regprocedure
  );
  IF position('private.is_verified_safety_operator' IN v_mark) = 0
     OR position('match_comment_report_logs' IN v_mark) = 0
     OR position('storage.objects' IN v_mark) = 0
     OR position('publishing_enabled' IN v_mark) > 0 THEN
    RAISE EXCEPTION 'Photo cleanup acknowledgement must be adult-gated, audited and verify that the Storage object is absent';
  END IF;

  v_logs := pg_get_functiondef(
    'private.iskra_rpc_list_match_comment_report_logs()'::regprocedure
  );
  IF position('private.is_verified_safety_operator' IN v_logs) = 0
     OR position('private.is_verified_safety_operator' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('is_current_user_active' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Comment moderation history must use the live-session, owner-controlled operator predicate';
  END IF;
END;
$test$;

ROLLBACK;
