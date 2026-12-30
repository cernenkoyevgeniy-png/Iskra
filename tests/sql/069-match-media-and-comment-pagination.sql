-- Iskra 069: regression checks for match photo review, Storage access and comments.
-- Run only against an isolated staging database; this script makes no persistent changes.
BEGIN;

DO $test$
DECLARE
  v_check text;
  v_read text;
  v_insert text;
  v_delete text;
  v_delete_comment text;
  v_matches text;
  v_comments text;
  v_public_comments oid := to_regprocedure(
    'public.list_match_comments(uuid,integer,timestamp with time zone,uuid)'
  );
  v_private_comments oid := to_regprocedure(
    'private.iskra_rpc_list_match_comments(uuid,integer,timestamp with time zone,uuid)'
  );
BEGIN
  SELECT pg_get_constraintdef(oid)
  INTO v_check
  FROM pg_constraint
  WHERE conrelid = 'public.match_comments'::regclass
    AND conname = 'match_comments_image_status_check';

  IF v_check IS NULL
     OR position('rejected' IN v_check) = 0
     OR position('image_path IS NULL' IN v_check) = 0 THEN
    RAISE EXCEPTION 'Rejected image status must remain valid when the Storage path is cleared';
  END IF;

  v_read := pg_get_functiondef(
    'private.iskra_match_media_can_read(text)'::regprocedure
  );
  v_insert := pg_get_functiondef(
    'private.iskra_match_media_can_insert(text,text,bigint)'::regprocedure
  );
  v_delete := pg_get_functiondef(
    'private.iskra_match_media_can_delete(text)'::regprocedure
  );
  v_delete_comment := pg_get_functiondef(
    'private.iskra_rpc_delete_match_comment(uuid)'::regprocedure
  );
  v_matches := pg_get_functiondef(
    'private.iskra_rpc_list_matches(text,text,integer)'::regprocedure
  );

  IF position('is_current_user_active' IN v_read) = 0
     OR position('is_current_user_active' IN v_insert) = 0
     OR position('is_current_user_active' IN v_delete) = 0 THEN
    RAISE EXCEPTION 'All match-media Storage operations must reject deleted accounts';
  END IF;

  IF position('blocks' IN v_read) = 0 THEN
    RAISE EXCEPTION 'Signed match-media reads must enforce symmetric block relationships';
  END IF;

  IF position('private.is_verified_safety_operator()' IN v_delete) = 0
     OR position('event_safety_config' IN v_delete) = 0
     OR position('operator_verified' IN v_delete) = 0 THEN
    RAISE EXCEPTION 'Moderator file deletion must require the verified adult operator and matching legacy safety configuration';
  END IF;

  IF position('v_author_id <> me' IN v_delete_comment) = 0
     OR position('private.is_verified_safety_operator()' IN v_delete_comment) = 0 THEN
    RAISE EXCEPTION 'Deleting another user comment must require the current owner-appointed adult operator; self-deletion remains available';
  END IF;

  IF position('blocks' IN v_matches) = 0 THEN
    RAISE EXCEPTION 'Match comment_count must exclude authors hidden by symmetric blocks';
  END IF;

  IF v_public_comments IS NULL OR v_private_comments IS NULL THEN
    RAISE EXCEPTION 'Cursor-based match comment RPCs are missing';
  END IF;

  v_comments := pg_get_functiondef(v_private_comments);
  IF position('p_before_created_at' IN v_comments) = 0
     OR position('p_before_id' IN v_comments) = 0
     OR position('ORDER BY mc.created_at DESC, mc.id DESC' IN v_comments) = 0 THEN
    RAISE EXCEPTION 'Comment pagination must use a stable timestamp + ID cursor';
  END IF;

  IF to_regprocedure('public.list_match_comments(uuid,integer)') IS NOT NULL
     OR to_regprocedure('private.iskra_rpc_list_match_comments(uuid,integer)') IS NOT NULL THEN
    RAISE EXCEPTION 'Old non-paginated comment RPC signatures must not remain exposed';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public_comments, 'EXECUTE')
     OR has_function_privilege('anon', v_public_comments, 'EXECUTE')
     OR has_function_privilege('anon', v_private_comments, 'EXECUTE') THEN
    RAISE EXCEPTION 'Comment RPC grants are incorrect';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'match_media_read_scoped'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'match_media_insert_scoped'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'match_media_delete_own'
  ) THEN
    RAISE EXCEPTION 'Expected private match-media Storage policies are missing';
  END IF;
END;
$test$;

ROLLBACK;
