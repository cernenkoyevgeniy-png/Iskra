-- ISKRA 084: exact unread notification count and FK index coverage.
BEGIN;

DO $test$
DECLARE
  v_private oid := to_regprocedure('private.iskra_rpc_count_my_unread_match_notifications()');
  v_public oid := to_regprocedure('public.count_my_unread_match_notifications()');
  v_definition text;
  v_index text;
BEGIN
  IF v_private IS NULL OR v_public IS NULL THEN
    RAISE EXCEPTION 'Unread notification count RPC is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Private unread count implementation must be SECURITY DEFINER with an empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_public AND p.prosecdef
  ) THEN
    RAISE EXCEPTION 'Public unread count RPC must remain SECURITY INVOKER';
  END IF;

  IF has_function_privilege('anon', v_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_private, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_private, 'EXECUTE') THEN
    RAISE EXCEPTION 'Unread count RPC grants are not correctly scoped';
  END IF;

  v_definition := pg_get_functiondef(v_private);
  IF position('n.user_id = me' IN v_definition) = 0
     OR position('n.read_at IS NULL' IN v_definition) = 0
     OR position('private.is_current_user_active()' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Unread notification count must filter by current user, unread state, and active session';
  END IF;

  FOREACH v_index IN ARRAY ARRAY[
    'events_cancelled_by_idx',
    'match_notifications_match_id_idx',
    'match_report_logs_moderator_id_idx',
    'match_report_logs_report_id_idx',
    'match_reports_match_creator_id_idx',
    'match_reports_match_id_idx',
    'match_reports_moderator_id_idx',
    'match_notifications_user_unread_idx'
  ] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_indexes
      WHERE schemaname = 'public'
        AND indexname = v_index
    ) THEN
      RAISE EXCEPTION 'Expected performance index is missing: %', v_index;
    END IF;
  END LOOP;
END;
$test$;

ROLLBACK;
