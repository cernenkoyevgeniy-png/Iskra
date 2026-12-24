-- ISKRA 072: photo review remains available while new publication is paused.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_review text;
  v_queue text;
  v_read text;
BEGIN
  v_review := pg_get_functiondef(
    'private.iskra_rpc_review_match_comment_image(uuid,text,text)'::regprocedure
  );
  IF position('operator_user_id' IN v_review) = 0
     OR position('operator_verified' IN v_review) = 0
     OR position('is_current_user_active' IN v_review) = 0 THEN
    RAISE EXCEPTION 'Photo review must require active assigned verified adult moderator';
  END IF;
  IF position('publishing_enabled' IN v_review) > 0 THEN
    RAISE EXCEPTION 'Existing photo review must not be disabled by the new-publishing switch';
  END IF;

  v_read := pg_get_functiondef(
    'private.iskra_match_media_can_read(text)'::regprocedure
  );
  IF position('match_comment_reports' IN v_read) = 0
     OR position('comment_image_cleaned_at IS NULL' IN v_read) = 0
     OR position('operator_user_id = me' IN v_read) = 0 THEN
    RAISE EXCEPTION 'Only the assigned adult operator can inspect an uncleaned reported comment image';
  END IF;

  v_queue := pg_get_functiondef(
    'private.iskra_rpc_list_pending_match_comment_images()'::regprocedure
  );
  IF position('operator_user_id' IN v_queue) = 0
     OR position('operator_verified' IN v_queue) = 0 THEN
    RAISE EXCEPTION 'Pending photo queue must require assigned verified adult operator';
  END IF;
END;
$test$;

ROLLBACK;
