-- ISKRA 101: unified activity feed remains per-user, private, and body-minimized.
BEGIN;

DO $test$
DECLARE
  v_table oid := to_regclass('private.user_activity_notifications');
  v_private_list oid := to_regprocedure('private.iskra_rpc_list_my_activity_notifications(integer,text)');
  v_public_list oid := to_regprocedure('public.list_my_activity_notifications(integer,text)');
  v_private_count oid := to_regprocedure('private.iskra_rpc_count_my_unread_activity_notifications()');
  v_public_count oid := to_regprocedure('public.count_my_unread_activity_notifications()');
  v_private_mark oid := to_regprocedure('private.iskra_rpc_mark_my_activity_notification_read(uuid,text)');
  v_public_mark oid := to_regprocedure('public.mark_my_activity_notification_read(uuid,text)');
  v_private_mark_all oid := to_regprocedure('private.iskra_rpc_mark_all_my_activity_notifications_read()');
  v_public_mark_all oid := to_regprocedure('public.mark_all_my_activity_notifications_read()');
  v_definition text;
  v_trigger_name text;
  v_function_name text;
  v_private_function oid;
BEGIN
  IF v_table IS NULL THEN
    RAISE EXCEPTION 'Private activity notification table is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_class c
    WHERE c.oid = v_table AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Activity notifications must have RLS enabled';
  END IF;

  IF has_table_privilege('anon', v_table, 'SELECT')
     OR has_table_privilege('authenticated', v_table, 'SELECT')
     OR has_table_privilege('service_role', v_table, 'SELECT')
     OR has_table_privilege('authenticated', v_table, 'INSERT')
     OR has_table_privilege('authenticated', v_table, 'UPDATE')
     OR has_table_privilege('authenticated', v_table, 'DELETE') THEN
    RAISE EXCEPTION 'Activity notification storage must not be directly accessible through browser or service roles';
  END IF;

  IF v_private_list IS NULL OR v_public_list IS NULL
     OR v_private_count IS NULL OR v_public_count IS NULL
     OR v_private_mark IS NULL OR v_public_mark IS NULL
     OR v_private_mark_all IS NULL OR v_public_mark_all IS NULL THEN
    RAISE EXCEPTION 'One or more activity center RPCs are missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private_list
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private_count
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private_mark
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private_mark_all
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Private activity RPC implementations must be SECURITY DEFINER with an empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid IN (v_public_list, v_public_count, v_public_mark, v_public_mark_all)
      AND p.prosecdef
  ) THEN
    RAISE EXCEPTION 'Public activity RPC wrappers must remain SECURITY INVOKER';
  END IF;

  IF has_function_privilege('anon', v_public_list, 'EXECUTE')
     OR has_function_privilege('anon', v_public_count, 'EXECUTE')
     OR has_function_privilege('anon', v_public_mark, 'EXECUTE')
     OR has_function_privilege('anon', v_public_mark_all, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_list, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_count, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_mark, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_mark_all, 'EXECUTE') THEN
    RAISE EXCEPTION 'Activity RPC wrapper grants must be authenticated-only';
  END IF;

  v_definition := lower(pg_get_functiondef(v_private_list));
  IF position('auth.uid()' IN v_definition) = 0
     OR position('private.is_current_user_active()' IN v_definition) = 0
     OR position('mn.user_id = me' IN v_definition) = 0
     OR position('dm.recipient_id = me' IN v_definition) = 0
     OR position('dm.body' IN v_definition) > 0
     OR position('b.blocker_id = me' IN v_definition) = 0
     OR position('b.blocked_id = dm.sender_id' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Activity list must be session-scoped, block-aware, and must not expose direct-message bodies';
  END IF;

  v_definition := lower(pg_get_functiondef(v_private_mark_all));
  IF position('public.blocks' IN v_definition) = 0
     OR position('dm.sender_id' IN v_definition) = 0
     OR position('dm.recipient_id = me' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Mark-all must not mutate blocked conversations belonging to the current user';
  END IF;

  FOREACH v_trigger_name IN ARRAY ARRAY[
    'iskra_activity_group_invitation_created',
    'iskra_activity_group_invitation_answered',
    'iskra_activity_event_registration_created',
    'iskra_activity_event_registration_reactivated',
    'iskra_activity_event_status_changed',
    'iskra_activity_mutual_match_created',
    'iskra_activity_message_report_status',
    'iskra_activity_match_report_status',
    'iskra_activity_match_comment_report_status'
  ] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger t
      WHERE t.tgname = v_trigger_name
        AND NOT t.tgisinternal
        AND t.tgenabled = 'O'
    ) THEN
      RAISE EXCEPTION 'Expected enabled activity trigger is missing: %', v_trigger_name;
    END IF;
  END LOOP;

  FOREACH v_function_name IN ARRAY ARRAY[
    'private.iskra_write_user_activity_notification(uuid,text,text,text,text,uuid,text,uuid,text)',
    'private.iskra_capture_group_invitation_activity()',
    'private.iskra_capture_event_registration_activity()',
    'private.iskra_capture_event_status_activity()',
    'private.iskra_capture_mutual_match_activity()',
    'private.iskra_capture_report_status_activity()'
  ] LOOP
    v_private_function := to_regprocedure(v_function_name);
    IF v_private_function IS NULL
       OR NOT EXISTS (
         SELECT 1 FROM pg_proc p
         WHERE p.oid = v_private_function
           AND p.prosecdef
           AND p.proconfig @> ARRAY['search_path=""']
       )
       OR has_function_privilege('anon', v_private_function, 'EXECUTE')
       OR has_function_privilege('authenticated', v_private_function, 'EXECUTE') THEN
      RAISE EXCEPTION 'Activity trigger helper must be private, SECURITY DEFINER, pinned, and non-callable by clients: %', v_function_name;
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'private'
      AND indexname = 'user_activity_notifications_user_unread_idx'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'private'
      AND indexname = 'user_activity_notifications_user_created_idx'
  ) THEN
    RAISE EXCEPTION 'Activity feed query indexes are missing';
  END IF;
END;
$test$;

ROLLBACK;
