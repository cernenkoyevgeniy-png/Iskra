-- ISKRA: retire the legacy city-less sports partner-card overload.
-- The current client uses get_match_cards(integer, text). The older one-argument
-- overload delegates to a helper with no city predicate and exposes profiles
-- from every city, bypassing the single-city discovery boundary.
BEGIN;

REVOKE ALL ON FUNCTION public.get_match_cards(integer)
  FROM PUBLIC, anon, authenticated;

DO $test$
DECLARE
  v_legacy regprocedure := to_regprocedure('public.get_match_cards(integer)');
  v_city_scoped regprocedure := to_regprocedure('public.get_match_cards(integer,text)');
  v_city_scoped_security_definer boolean;
  v_city_scoped_config text[];
BEGIN
  IF v_legacy IS NULL OR v_city_scoped IS NULL THEN
    RAISE EXCEPTION 'Expected legacy and city-scoped sports partner-card RPC signatures';
  END IF;

  IF has_function_privilege('anon', v_legacy, 'EXECUTE')
     OR has_function_privilege('authenticated', v_legacy, 'EXECUTE') THEN
    RAISE EXCEPTION 'Legacy city-less sports partner-card RPC remains executable by a browser role';
  END IF;

  IF NOT has_function_privilege('authenticated', v_city_scoped, 'EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated users lost city-scoped sports partner-card access';
  END IF;

  IF has_function_privilege('anon', v_city_scoped, 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous users must not execute city-scoped sports partner-card RPC';
  END IF;

  SELECT p.prosecdef, p.proconfig
  INTO v_city_scoped_security_definer, v_city_scoped_config
  FROM pg_proc p
  WHERE p.oid = v_city_scoped;

  IF v_city_scoped_security_definer THEN
    RAISE EXCEPTION 'The public city-scoped sports partner-card wrapper must remain SECURITY INVOKER';
  END IF;

  IF NOT (COALESCE(v_city_scoped_config, ARRAY[]::text[]) @> ARRAY['search_path=""']) THEN
    RAISE EXCEPTION 'The city-scoped sports partner-card wrapper must retain an empty search_path';
  END IF;
END;
$test$;

NOTIFY pgrst, 'reload schema';
COMMIT;
