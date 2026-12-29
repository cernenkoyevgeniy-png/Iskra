-- ISKRA 077: report evidence cannot be deleted by the author before operator review.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_delete text;
  v_queue text;
  v_mark text;
  v_operator_helper text;
BEGIN
  v_delete := pg_get_functiondef(
    'private.iskra_match_media_can_delete(text)'::regprocedure
  );
  v_queue := pg_get_functiondef(
    'private.iskra_rpc_list_match_comment_reports(text)'::regprocedure
  );
  v_mark := pg_get_functiondef(
    'private.iskra_rpc_mark_match_comment_report_image_cleaned(uuid)'::regprocedure
  );
  v_operator_helper := pg_get_functiondef(
    'private.is_verified_safety_operator()'::regprocedure
  );

  IF position('comment_image_cleaned_at IS NULL' IN v_delete) = 0
     OR position('r.status <> ''dismissed''' IN v_delete) = 0
     OR position('match_comment_reports' IN v_delete) = 0 THEN
    RAISE EXCEPTION 'Authors must not delete photos that are still evidence for an undismissed report';
  END IF;

  IF position('private.is_verified_safety_operator()' IN v_delete) = 0
     OR position('comment_already_removed' IN v_delete) = 0 THEN
    RAISE EXCEPTION 'Only the assigned adult operator may clean report evidence after a prior author deletion';
  END IF;

  IF position('comment_already_removed' IN v_queue) = 0
     OR position('comment_image_cleanup_allowed' IN v_queue) = 0
     OR position('private.is_verified_safety_operator' IN v_queue) = 0 THEN
    RAISE EXCEPTION 'A report with an author-deleted comment must expose its photo for operator cleanup after resolution';
  END IF;

  IF position('comment_already_removed' IN v_mark) = 0
     OR position('storage.objects' IN v_mark) = 0
     OR position('private.is_verified_safety_operator()' IN v_mark) = 0 THEN
    RAISE EXCEPTION 'Cleanup acknowledgement must verify Storage absence and an assigned adult operator';
  END IF;
  IF position('is_current_user_active' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('operator_user_id' IN v_operator_helper) = 0
     OR position('operator_verified' IN v_operator_helper) = 0
     OR position('app_metadata' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'The shared operator guard must enforce live sessions and the owner-controlled assignment ledger';
  END IF;
END;
$test$;

ROLLBACK;
