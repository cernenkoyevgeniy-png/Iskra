-- ISKRA: retire the legacy city-less profile search overload.
-- The client uses search_profiles(text, text[], integer, text). Keeping the
-- older three-argument SECURITY DEFINER overload executable lets authenticated
-- callers bypass the launch city's discovery filter.
BEGIN;

REVOKE ALL ON FUNCTION public.search_profiles(text, text[], integer)
  FROM PUBLIC, anon, authenticated;

DO $test$
DECLARE
  v_legacy regprocedure := to_regprocedure('public.search_profiles(text,text[],integer)');
  v_city_scoped regprocedure := to_regprocedure('public.search_profiles(text,text[],integer,text)');
BEGIN
  IF v_legacy IS NULL OR v_city_scoped IS NULL THEN
    RAISE EXCEPTION 'Expected both profile search overloads before retiring the legacy one';
  END IF;

  IF has_function_privilege('anon', v_legacy, 'EXECUTE')
     OR has_function_privilege('authenticated', v_legacy, 'EXECUTE') THEN
    RAISE EXCEPTION 'Legacy city-less profile search remains executable by a browser role';
  END IF;

  IF NOT has_function_privilege('authenticated', v_city_scoped, 'EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated users lost access to the city-scoped profile search';
  END IF;

  IF has_function_privilege('anon', v_city_scoped, 'EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous users must not execute city-scoped profile search';
  END IF;
END;
$test$;

NOTIFY pgrst, 'reload schema';
COMMIT;
