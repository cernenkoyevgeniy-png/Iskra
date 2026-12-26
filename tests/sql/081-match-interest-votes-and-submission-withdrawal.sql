-- ISKRA 081: match + / - voting and safe withdrawal of pending proposals.
-- All checks are read-only and run inside a rolled-back transaction.
BEGIN;

DO $test$
DECLARE
  v_votes oid := to_regclass('public.match_interest_votes');
  v_list_private oid := to_regprocedure('private.iskra_rpc_list_match_interest_votes(uuid[])');
  v_list_public oid := to_regprocedure('public.list_match_interest_votes(uuid[])');
  v_set_private oid := to_regprocedure('private.iskra_rpc_set_match_interest_vote(uuid,smallint)');
  v_set_public oid := to_regprocedure('public.set_match_interest_vote(uuid,smallint)');
  v_cancel_private oid := to_regprocedure('private.iskra_rpc_cancel_my_match_submission(uuid)');
  v_cancel_public oid := to_regprocedure('public.cancel_my_match_submission(uuid)');
  v_definition text;
BEGIN
  IF v_votes IS NULL OR v_list_private IS NULL OR v_list_public IS NULL
     OR v_set_private IS NULL OR v_set_public IS NULL
     OR v_cancel_private IS NULL OR v_cancel_public IS NULL THEN
    RAISE EXCEPTION 'Match voting or submission withdrawal objects are missing';
  END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_votes) THEN
    RAISE EXCEPTION 'Match interest votes must have RLS enabled';
  END IF;
  IF has_table_privilege('anon', v_votes, 'SELECT')
     OR has_table_privilege('anon', v_votes, 'INSERT')
     OR has_table_privilege('authenticated', v_votes, 'SELECT')
     OR has_table_privilege('authenticated', v_votes, 'INSERT')
     OR has_table_privilege('authenticated', v_votes, 'UPDATE')
     OR has_table_privilege('authenticated', v_votes, 'DELETE') THEN
    RAISE EXCEPTION 'Browser roles must not access individual vote rows directly';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = v_votes
      AND conname = 'match_interest_votes_pkey'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = v_votes
      AND conname = 'match_interest_votes_vote_check'
  ) THEN
    RAISE EXCEPTION 'Vote rows must be unique per user/match and restricted to +1/-1';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_list_private
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_set_private
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_cancel_private
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Private voting and withdrawal implementations must be SECURITY DEFINER with empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid IN (v_list_public, v_set_public, v_cancel_public)
      AND p.prosecdef
  ) THEN
    RAISE EXCEPTION 'Public RPC wrappers must remain SECURITY INVOKER';
  END IF;

  IF NOT has_function_privilege('authenticated', v_list_public, 'EXECUTE')
     OR has_function_privilege('anon', v_list_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_set_public, 'EXECUTE')
     OR has_function_privilege('anon', v_set_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_cancel_public, 'EXECUTE')
     OR has_function_privilege('anon', v_cancel_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Voting and withdrawal RPC grants are incorrect';
  END IF;

  v_definition := lower(pg_get_functiondef(v_list_private));
  IF position('is_current_user_active' IN v_definition) = 0
     OR position('publishing_enabled' IN v_definition) = 0
     OR position('public.blocks' IN v_definition) = 0
     OR position('positive_count' IN v_definition) = 0
     OR position('negative_count' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Interest summaries must be active-session guarded, gated and block-aware';
  END IF;

  v_definition := lower(pg_get_functiondef(v_set_private));
  IF position('is_current_user_active' IN v_definition) = 0
     OR position('publishing_enabled' IN v_definition) = 0
     OR position('public.blocks' IN v_definition) = 0
     OR position('p_vote not in (-1, 1)' IN v_definition) = 0
     OR position('on conflict (match_id, user_id)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Vote writes must be one-per-user, validated, gated and block-aware';
  END IF;

  v_definition := lower(pg_get_functiondef(v_cancel_private));
  IF position('is_current_user_active' IN v_definition) = 0
     OR position('created_by' IN v_definition) = 0
     OR position('event_type' IN v_definition) = 0
     OR position('v_status <> ''pending''' IN v_definition) = 0
     OR position('status = ''cancelled''' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Only the owner may withdraw their own pending match proposal';
  END IF;
END;
$test$;

ROLLBACK;
