-- ISKRA 103: group unread activity is member-scoped and stores no message content.
BEGIN;

DO $test$
DECLARE
  v_reads oid := to_regclass('public.group_message_reads');
  v_helper oid := to_regprocedure('private.iskra_mark_group_messages_read(uuid)');
  v_public_mark oid := to_regprocedure('public.mark_my_group_messages_read(uuid)');
  v_list oid := to_regprocedure('private.iskra_rpc_list_my_activity_notifications(integer,text)');
  v_count oid := to_regprocedure('private.iskra_rpc_count_my_unread_activity_notifications()');
  v_mark_one oid := to_regprocedure('private.iskra_rpc_mark_my_activity_notification_read(uuid,text)');
  v_mark_all oid := to_regprocedure('private.iskra_rpc_mark_all_my_activity_notifications_read()');
  v_definition text;
BEGIN
  IF v_reads IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_class c WHERE c.oid = v_reads AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'Group read receipts must exist with RLS enabled';
  END IF;

  IF has_table_privilege('authenticated', v_reads, 'INSERT') THEN
    RAISE EXCEPTION 'Clients must not insert group read receipts directly';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public'
      AND indexname = 'group_message_reads_user_message_idx'
  ) THEN
    RAISE EXCEPTION 'User-first group read-receipt index is missing';
  END IF;

  IF v_helper IS NULL OR v_public_mark IS NULL THEN
    RAISE EXCEPTION 'Group mark-read functions are missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_helper
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) OR has_function_privilege('anon', v_helper, 'EXECUTE')
    OR NOT has_function_privilege('authenticated', v_helper, 'EXECUTE') THEN
    RAISE EXCEPTION 'Private group read helper must be pinned SECURITY DEFINER and authenticated-only';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_public_mark AND p.prosecdef
  ) OR has_function_privilege('anon', v_public_mark, 'EXECUTE')
    OR NOT has_function_privilege('authenticated', v_public_mark, 'EXECUTE') THEN
    RAISE EXCEPTION 'Public group mark-read wrapper must be SECURITY INVOKER and authenticated-only';
  END IF;

  v_definition := lower(pg_get_functiondef(v_helper));
  IF position('auth.uid()' IN v_definition) = 0
     OR position('private.is_current_user_active()' IN v_definition) = 0
     OR position('private.is_group_member' IN v_definition) = 0
     OR position('public.group_members' IN v_definition) = 0
     OR position('public.group_messages' IN v_definition) = 0
     OR position('public.group_message_reads' IN v_definition) = 0
     OR position('gm.joined_at' IN v_definition) = 0
     OR position('m.message_type = ''user''' IN v_definition) = 0
     OR position('m.sender_id <> me' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Group mark-read helper must be active-user, member, join-date and user-message scoped';
  END IF;

  v_definition := lower(pg_get_functiondef(v_list));
  IF position('group_message_conversation' IN v_definition) = 0
     OR position('md5(''group:'' || g.id::text)' IN v_definition) = 0
     OR position('public.group_members' IN v_definition) = 0
     OR position('public.group_message_reads' IN v_definition) = 0
     OR position('gm.joined_at' IN v_definition) = 0
     OR position('m.message_type = ''user''' IN v_definition) = 0
     OR position('m.body' IN v_definition) > 0
     OR position('dm.body' IN v_definition) > 0 THEN
    RAISE EXCEPTION 'Group activity rows must be member-scoped, deduplicated per conversation and body-minimized';
  END IF;

  v_definition := lower(pg_get_functiondef(v_count));
  IF position('public.group_message_reads' IN v_definition) = 0
     OR position('group by gm.group_id' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Unread counter must include one count per group conversation';
  END IF;

  v_definition := lower(pg_get_functiondef(v_mark_one));
  IF position('group_message_conversation' IN v_definition) = 0
     OR position('iskra_mark_group_messages_read' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Mark-one must resolve and mark the current member group conversation';
  END IF;

  v_definition := lower(pg_get_functiondef(v_mark_all));
  IF position('iskra_mark_group_messages_read(null)' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Mark-all must mark unread messages across the current user groups';
  END IF;
END;
$test$;

ROLLBACK;
