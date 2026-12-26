-- Invariants for individual direct/group message reporting.
DO $$
DECLARE
  v_table oid := 'public.message_reports'::regclass;
  v_public_create oid := 'public.create_message_report(text, uuid, text, text)'::regprocedure;
  v_private_create oid := 'private.iskra_rpc_create_message_report(text, uuid, text, text)'::regprocedure;
  v_public_list oid := 'public.list_message_reports(text)'::regprocedure;
  v_private_list oid := 'private.iskra_rpc_list_message_reports(text)'::regprocedure;
  v_public_review oid := 'public.review_message_report(uuid, text, text, boolean)'::regprocedure;
  v_private_review oid := 'private.iskra_rpc_review_message_report(uuid, text, text, boolean)'::regprocedure;
  v_security_definer boolean;
  v_config text[];
BEGIN
  IF NOT (SELECT c.relrowsecurity FROM pg_class c WHERE c.oid = v_table) THEN
    RAISE EXCEPTION 'message_reports must have RLS enabled';
  END IF;

  IF has_table_privilege('anon', v_table, 'SELECT')
     OR has_table_privilege('authenticated', v_table, 'SELECT')
     OR has_table_privilege('anon', v_table, 'INSERT')
     OR has_table_privilege('authenticated', v_table, 'INSERT')
     OR has_table_privilege('anon', v_table, 'UPDATE')
     OR has_table_privilege('authenticated', v_table, 'UPDATE')
     OR has_table_privilege('anon', v_table, 'DELETE')
     OR has_table_privilege('authenticated', v_table, 'DELETE') THEN
    RAISE EXCEPTION 'message_reports must not be directly accessible to browser roles';
  END IF;

  IF has_function_privilege('anon', v_public_create, 'EXECUTE')
     OR has_function_privilege('anon', v_public_list, 'EXECUTE')
     OR has_function_privilege('anon', v_public_review, 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must not execute message-report RPCs';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public_create, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_list, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public_review, 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated must execute only the scoped public wrappers';
  END IF;

  SELECT p.prosecdef INTO v_security_definer FROM pg_proc p WHERE p.oid = v_public_create;
  IF v_security_definer THEN RAISE EXCEPTION 'Public create wrapper must be SECURITY INVOKER'; END IF;
  SELECT p.prosecdef INTO v_security_definer FROM pg_proc p WHERE p.oid = v_public_list;
  IF v_security_definer THEN RAISE EXCEPTION 'Public list wrapper must be SECURITY INVOKER'; END IF;
  SELECT p.prosecdef INTO v_security_definer FROM pg_proc p WHERE p.oid = v_public_review;
  IF v_security_definer THEN RAISE EXCEPTION 'Public review wrapper must be SECURITY INVOKER'; END IF;

  FOREACH v_table IN ARRAY ARRAY[v_private_create, v_private_list, v_private_review] LOOP
    SELECT p.prosecdef, p.proconfig
      INTO v_security_definer, v_config
    FROM pg_proc p
    WHERE p.oid = v_table;
    IF NOT v_security_definer THEN
      RAISE EXCEPTION 'Private message-report implementation must be SECURITY DEFINER';
    END IF;
    IF NOT COALESCE(v_config @> ARRAY['search_path=""']::text[], false) THEN
      RAISE EXCEPTION 'Private message-report implementation must lock an empty search_path';
    END IF;
    IF has_function_privilege('anon', v_table, 'EXECUTE') THEN
      RAISE EXCEPTION 'anon must not execute private message-report implementations';
    END IF;
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'message_reports'
  ) THEN
    RAISE EXCEPTION 'message_reports must have no direct row policies; access is through scoped RPCs';
  END IF;
END;
$$;
