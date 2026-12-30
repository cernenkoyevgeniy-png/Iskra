-- ISKRA 072: photo review remains available while new publication is paused.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_review text;
  v_queue text;
  v_read text;
  v_operator_helper text;
BEGIN
  v_review := pg_get_functiondef(
    'private.iskra_rpc_review_match_comment_image(uuid,text,text)'::regprocedure
  );
  v_operator_helper := pg_get_functiondef(
    'private.is_verified_safety_operator()'::regprocedure
  );
  IF position('private.is_verified_safety_operator' IN v_review) = 0
     OR position('image_reviewed_by' IN v_review) = 0
     OR position('match_comment_image_moderation_logs' IN v_review) = 0 THEN
    RAISE EXCEPTION 'Photo review must use the active assigned operator predicate and retain its audit trail';
  END IF;
  IF position('is_current_user_active' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('app_metadata' IN v_operator_helper) = 0
     OR position('operator_user_id' IN v_operator_helper) = 0
     OR position('operator_verified' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Shared operator predicate must verify the live session and active owner-controlled assignment';
  END IF;
  IF position('publishing_enabled' IN v_review) > 0 THEN
    RAISE EXCEPTION 'Existing photo review must not be disabled by the new-publishing switch';
  END IF;

  v_read := pg_get_functiondef(
    'private.iskra_match_media_can_read(text)'::regprocedure
  );
  IF position('match_comment_reports' IN v_read) = 0
     OR position('comment_image_cleaned_at IS NULL' IN v_read) = 0
     OR position('v_is_operator' IN v_read) = 0
     OR position('private.is_verified_safety_operator()' IN v_read) = 0 THEN
    RAISE EXCEPTION 'Only the assigned adult operator can inspect an uncleaned reported comment image';
  END IF;

  v_queue := pg_get_functiondef(
    'private.iskra_rpc_list_pending_match_comment_images()'::regprocedure
  );
  IF position('private.is_verified_safety_operator' IN v_queue) = 0 THEN
    RAISE EXCEPTION 'Pending photo queue must require assigned verified adult operator';
  END IF;
END;
$test$;

ROLLBACK;
