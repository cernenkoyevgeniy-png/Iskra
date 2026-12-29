-- ISKRA 074: rejected comment photos remain in an adult-only cleanup queue.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_review text;
  v_list text;
  v_mark text;
  v_delete text;
  v_pending text;
  v_operator_helper text;
  v_list_public oid := to_regprocedure('public.list_rejected_match_image_cleanup()');
  v_mark_public oid := to_regprocedure('public.mark_rejected_match_image_cleaned(text)');
BEGIN
  IF to_regclass('private.iskra_rejected_match_image_cleanup') IS NULL THEN
    RAISE EXCEPTION 'Rejected-image cleanup queue is missing';
  END IF;

  IF NOT (
    SELECT relrowsecurity FROM pg_class
    WHERE oid = 'private.iskra_rejected_match_image_cleanup'::regclass
  ) THEN
    RAISE EXCEPTION 'Rejected-image cleanup queue must have RLS enabled';
  END IF;

  IF has_table_privilege('authenticated', 'private.iskra_rejected_match_image_cleanup', 'SELECT')
     OR has_table_privilege('authenticated', 'private.iskra_rejected_match_image_cleanup', 'INSERT')
     OR has_table_privilege('authenticated', 'private.iskra_rejected_match_image_cleanup', 'UPDATE')
     OR has_table_privilege('authenticated', 'private.iskra_rejected_match_image_cleanup', 'DELETE') THEN
    RAISE EXCEPTION 'Clients must not access the cleanup queue directly';
  END IF;

  IF v_list_public IS NULL OR v_mark_public IS NULL
     OR NOT has_function_privilege('authenticated', v_list_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_mark_public, 'EXECUTE')
     OR has_function_privilege('anon', v_list_public, 'EXECUTE')
     OR has_function_privilege('anon', v_mark_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Rejected-image cleanup RPC grants are incorrect';
  END IF;

  v_review := pg_get_functiondef(
    'private.iskra_rpc_review_match_comment_image(uuid,text,text)'::regprocedure
  );
  v_list := pg_get_functiondef(
    'private.iskra_rpc_list_rejected_match_image_cleanup()'::regprocedure
  );
  v_mark := pg_get_functiondef(
    'private.iskra_rpc_mark_rejected_match_image_cleaned(text)'::regprocedure
  );
  v_delete := pg_get_functiondef(
    'private.iskra_match_media_can_delete(text)'::regprocedure
  );
  v_pending := pg_get_functiondef(
    'private.iskra_rpc_list_pending_match_comment_images()'::regprocedure
  );
  v_operator_helper := pg_get_functiondef(
    'private.is_verified_safety_operator()'::regprocedure
  );

  IF position('private.is_verified_safety_operator' IN v_review) = 0
     OR position('iskra_rejected_match_image_cleanup' IN v_review) = 0
     OR position('publishing_enabled' IN v_review) > 0 THEN
    RAISE EXCEPTION 'Photo rejection must use the active operator ledger and create durable cleanup work while paused';
  END IF;

  IF position('is_current_user_active' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('app_metadata' IN v_operator_helper) = 0
     OR position('operator_user_id' IN v_operator_helper) = 0
     OR position('operator_verified' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Shared operator predicate must enforce live sessions and owner-controlled assignment';
  END IF;

  IF position('private.is_verified_safety_operator' IN v_list) = 0
     OR position('cleaned_at IS NULL' IN v_list) = 0 THEN
    RAISE EXCEPTION 'Only the assigned adult operator may list outstanding cleanup work';
  END IF;

  IF position('private.is_verified_safety_operator' IN v_mark) = 0
     OR position('storage.objects' IN v_mark) = 0 THEN
    RAISE EXCEPTION 'Only the assigned adult operator may confirm cleanup after the Storage object is absent';
  END IF;

  IF position('iskra_rejected_match_image_cleanup' IN v_delete) = 0
     OR position('cleaned_at IS NULL' IN v_delete) = 0
     OR position('private.is_verified_safety_operator()' IN v_delete) = 0 THEN
    RAISE EXCEPTION 'Storage delete policy must permit retrying queued rejected images';
  END IF;

  IF position('private.is_verified_safety_operator' IN v_pending) = 0
     OR position('publishing_enabled' IN v_pending) > 0 THEN
    RAISE EXCEPTION 'Pending photo moderation queue must require the active assigned adult operator while remaining usable during a publishing pause';
  END IF;
END;
$test$;

ROLLBACK;
