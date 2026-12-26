-- ISKRA 082: users can list only their own upcoming match registrations.
-- The result contains match fields and aggregates, never participant identities.
BEGIN;

DO $test$
DECLARE
  v_private oid := to_regprocedure('private.iskra_rpc_list_my_registered_matches(text,text,integer)');
  v_public oid := to_regprocedure('public.list_my_registered_matches(text,text,integer)');
  v_definition text;
  v_result text;
BEGIN
  IF v_private IS NULL OR v_public IS NULL THEN
    RAISE EXCEPTION 'My registered matches RPC is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_private
      AND p.prosecdef
      AND p.proconfig @> ARRAY['search_path=""']
  ) THEN
    RAISE EXCEPTION 'Private registration list must be SECURITY DEFINER with empty search_path';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_proc p
    WHERE p.oid = v_public AND p.prosecdef
  ) THEN
    RAISE EXCEPTION 'Public registered matches wrapper must be SECURITY INVOKER';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Only authenticated users may call the registered matches list';
  END IF;

  v_definition := lower(pg_get_functiondef(v_private));
  IF position('private.is_current_user_active' IN v_definition) = 0
     OR position('publishing_enabled = true' IN v_definition) = 0
     OR position('public.event_registrations' IN v_definition) = 0
     OR position('mine.user_id = me' IN v_definition) = 0
     OR position('mine.status = ''registered''' IN v_definition) = 0
     OR position('e.event_type = ''match''' IN v_definition) = 0
     OR position('e.status = ''approved''' IN v_definition) = 0
     OR position('public.blocks' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'List must be restricted to the current user's own upcoming approved matches and respect the safety gate/blocks';
  END IF;

  v_result := lower(pg_get_function_result(v_public));
  IF position('user_id' IN v_result) > 0
     OR position('attendee' IN v_result) > 0
     OR position('participant' IN v_result) > 0 THEN
    RAISE EXCEPTION 'Registered match list must not return attendee identities';
  END IF;

  IF position('registered_count integer' IN v_result) = 0
     OR position('is_registered boolean' IN v_result) = 0
     OR position('image_path text' IN v_result) = 0 THEN
    RAISE EXCEPTION 'Registered match list must return the expected safe card fields';
  END IF;
END;
$test$;

ROLLBACK;
