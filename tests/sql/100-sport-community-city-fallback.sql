-- Public community discovery must always apply a city predicate.
BEGIN;

DO $test$
DECLARE
  v_public regprocedure := to_regprocedure(
    'public.search_sport_communities(text,integer,text,text)'
  );
  v_private regprocedure := to_regprocedure(
    'private.iskra_rpc_search_sport_communities(text,integer,text,text)'
  );
  v_definition text;
  v_public_security_definer boolean;
  v_public_config text[];
BEGIN
  IF v_public IS NULL OR v_private IS NULL THEN
    RAISE EXCEPTION 'Expected public and private community-search RPCs';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Community-search wrapper must be callable by authenticated only';
  END IF;

  IF NOT has_function_privilege('authenticated', v_private, 'EXECUTE')
     OR has_function_privilege('anon', v_private, 'EXECUTE') THEN
    RAISE EXCEPTION 'Community-search helper permissions changed unexpectedly';
  END IF;

  SELECT pg_get_functiondef(v_private) INTO v_definition;
  IF position('v_city := COALESCE(v_city, me_city, ''Москва'')' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Blank city must resolve to the caller city';
  END IF;
  IF position('v_city IS NULL OR' IN v_definition) > 0 THEN
    RAISE EXCEPTION 'Null city must never disable the community city predicate';
  END IF;

  SELECT p.prosecdef, p.proconfig
  INTO v_public_security_definer, v_public_config
  FROM pg_proc p
  WHERE p.oid = v_public;

  IF v_public_security_definer
     OR NOT (COALESCE(v_public_config, ARRAY[]::text[]) @> ARRAY['search_path=""']) THEN
    RAISE EXCEPTION 'Public RPC wrapper must remain SECURITY INVOKER with an empty search_path';
  END IF;
END;
$test$;

ROLLBACK;
