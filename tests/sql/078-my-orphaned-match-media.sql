-- ISKRA 078: users can list only their own unreferenced media for cleanup.
-- Run only against an isolated staging database; this script makes no changes.
BEGIN;

DO $test$
DECLARE
  v_list text;
  v_public oid := to_regprocedure('public.list_my_orphaned_match_media(integer)');
  v_private oid := to_regprocedure('private.iskra_rpc_list_my_orphaned_match_media(integer)');
BEGIN
  IF v_public IS NULL OR v_private IS NULL THEN
    RAISE EXCEPTION 'Orphaned match-media listing RPCs are missing';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_private, 'EXECUTE') THEN
    RAISE EXCEPTION 'Orphaned media RPC grants are incorrect';
  END IF;

  v_list := pg_get_functiondef(v_private);

  IF position('is_current_user_active' IN v_list) = 0
     OR position('auth.uid()' IN v_list) = 0
     OR position('o.owner_id = me::text' IN v_list) = 0
     OR position('public.events' IN v_list) = 0
     OR position('public.match_comments' IN v_list) = 0
     OR position('public.match_comment_reports' IN v_list) = 0
     OR position('comment_image_cleaned_at IS NULL' IN v_list) = 0
     OR position('private.iskra_rejected_match_image_cleanup' IN v_list) = 0 THEN
    RAISE EXCEPTION 'Orphan list must be owner-scoped and must preserve report evidence and moderator cleanup work';
  END IF;
END;
$test$;

ROLLBACK;
