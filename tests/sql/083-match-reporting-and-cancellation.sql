-- ISKRA 083: match reporting, organizer cancellation and private notifications.
-- Metadata/privilege regression assertions only; no application rows are changed.
BEGIN;

DO $test$
DECLARE
  v_reports oid := to_regclass('public.match_reports');
  v_logs oid := to_regclass('public.match_report_logs');
  v_notifications oid := to_regclass('public.match_notifications');
  v_cancel oid := to_regprocedure('private.iskra_cancel_published_match_and_notify(uuid,uuid,text)');
  v_public_cancel oid := to_regprocedure('public.cancel_my_published_match(uuid,text)');
  v_public_report oid := to_regprocedure('public.create_match_report(uuid,text,text)');
  v_public_list oid := to_regprocedure('public.list_match_reports(text)');
  v_public_review oid := to_regprocedure('public.review_match_report(uuid,text,text,boolean)');
  v_public_list_notifications oid := to_regprocedure('public.list_my_match_notifications(integer)');
  v_public_mark_read oid := to_regprocedure('public.mark_my_match_notification_read(uuid)');
  v_definition text;
  v_operator_helper text;
  v_oid oid;
BEGIN
  IF v_reports IS NULL OR v_logs IS NULL OR v_notifications IS NULL THEN
    RAISE EXCEPTION 'Match report or notification tables are missing';
  END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_reports)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_logs)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_notifications) THEN
    RAISE EXCEPTION 'Match reports, audit logs and notifications must all have RLS enabled';
  END IF;

  IF has_table_privilege('anon', v_reports, 'SELECT')
     OR has_table_privilege('authenticated', v_reports, 'SELECT')
     OR has_table_privilege('anon', v_logs, 'SELECT')
     OR has_table_privilege('authenticated', v_logs, 'SELECT')
     OR has_table_privilege('anon', v_notifications, 'SELECT')
     OR has_table_privilege('authenticated', v_notifications, 'SELECT') THEN
    RAISE EXCEPTION 'Client roles must not read report, audit or notification tables directly';
  END IF;

  FOREACH v_oid IN ARRAY ARRAY[
    v_cancel,
    'private.iskra_rpc_cancel_my_published_match(uuid,text)'::regprocedure,
    'private.iskra_rpc_create_match_report(uuid,text,text)'::regprocedure,
    'private.iskra_rpc_list_match_reports(text)'::regprocedure,
    'private.iskra_rpc_review_match_report(uuid,text,text,boolean)'::regprocedure,
    'private.iskra_rpc_list_match_report_logs()'::regprocedure,
    'private.iskra_rpc_list_my_match_notifications(integer)'::regprocedure,
    'private.iskra_rpc_mark_my_match_notification_read(uuid)'::regprocedure
  ] LOOP
    IF v_oid IS NULL OR NOT EXISTS (
      SELECT 1 FROM pg_proc p
      WHERE p.oid = v_oid
        AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']
    ) THEN
      RAISE EXCEPTION 'A private SECURITY DEFINER RPC is missing or has an unsafe search_path';
    END IF;
  END LOOP;

  FOREACH v_oid IN ARRAY ARRAY[
    v_public_cancel,
    v_public_report,
    v_public_list,
    v_public_review,
    v_public_list_notifications,
    v_public_mark_read,
    'public.list_match_report_logs()'::regprocedure
  ] LOOP
    IF v_oid IS NULL OR EXISTS (
      SELECT 1 FROM pg_proc p
      WHERE p.oid = v_oid AND p.prosecdef
    ) THEN
      RAISE EXCEPTION 'A public client RPC is missing or is not SECURITY INVOKER';
    END IF;
    IF has_function_privilege('anon', v_oid, 'EXECUTE')
       OR NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'A public RPC has incorrect browser-role execute grants';
    END IF;
  END LOOP;

  IF has_function_privilege('authenticated', v_cancel, 'EXECUTE')
     OR has_function_privilege('anon', v_cancel, 'EXECUTE') THEN
    RAISE EXCEPTION 'The internal cancellation/notification helper must not be callable by browser roles';
  END IF;

  v_definition := pg_get_functiondef(v_cancel);
  IF position('public.event_registrations' IN v_definition) = 0
     OR position('public.match_notifications' IN v_definition) = 0
     OR position('status = ''registered''' IN v_definition) = 0
     OR position('SET status = ''cancelled''' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Published match cancellation must notify registered users and close their registrations';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_cancel_my_published_match(uuid,text)'::regprocedure
  );
  IF position('v_created_by <> me' IN v_definition) = 0
     OR position('v_status <> ''approved''' IN v_definition) = 0
     OR position('v_starts_at <= now()' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Only the organizer may cancel their own upcoming published match';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_create_match_report(uuid,text,text)'::regprocedure
  );
  IF position('v_creator_id = me' IN v_definition) = 0
     OR position('public.blocks' IN v_definition) = 0
     OR position('interval ''24 hours''' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Match report creation must block self-reporting, respect blocks and enforce a rate limit';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_list_match_reports(text)'::regprocedure
  );
  IF position('private.is_verified_safety_operator' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Only the designated active adult operator may read match reports';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_review_match_report(uuid,text,text,boolean)'::regprocedure
  );
  IF position('private.iskra_cancel_published_match_and_notify' IN v_definition) = 0
     OR position('match_unpublished' IN v_definition) = 0
     OR position('private.is_verified_safety_operator' IN v_definition) = 0
     OR position('publishing_enabled' IN v_definition) > 0 THEN
    RAISE EXCEPTION 'Match report moderation must support audited active-operator-only unpublishing while publishing is paused';
  END IF;

  v_operator_helper := pg_get_functiondef('private.is_verified_safety_operator()'::regprocedure);
  IF position('is_current_user_active' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('operator_user_id' IN v_operator_helper) = 0
     OR position('operator_verified' IN v_operator_helper) = 0
     OR position('app_metadata' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Shared operator guard must enforce live sessions and the owner-controlled assignment ledger';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_list_my_match_notifications(integer)'::regprocedure
  );
  IF position('WHERE n.user_id = me' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Users must only be able to list their own match notifications';
  END IF;

  v_definition := pg_get_functiondef(
    'private.iskra_rpc_mark_my_match_notification_read(uuid)'::regprocedure
  );
  IF position('AND user_id = me' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Users must only be able to mark their own match notifications read';
  END IF;
END;
$test$;

ROLLBACK;
