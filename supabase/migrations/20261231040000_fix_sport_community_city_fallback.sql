-- ISKRA: a blank community-search city must fall back to the caller's city.
-- Without this fallback, passing p_city = NULL or whitespace disabled the
-- city predicate and returned public sport communities from every city.
BEGIN;

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_sport_communities(
  p_query text,
  p_limit integer,
  p_city text,
  p_sport_key text
)
RETURNS TABLE(
  id uuid,
  name text,
  avatar_url text,
  description text,
  created_by uuid,
  created_at timestamptz,
  member_count bigint,
  is_public boolean,
  is_member boolean,
  city text,
  sport_key text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  me_city text;
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100);
  v_city text := NULLIF(btrim(p_city), '');
  v_sport_key text := NULLIF(lower(btrim(p_sport_key)), '');
BEGIN
  IF NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT COALESCE(NULLIF(btrim(p.city), ''), 'Москва')
  INTO me_city
  FROM public.profiles p
  WHERE p.id = me;

  -- NULL/blank city means the signed-in user's city, never global discovery.
  v_city := COALESCE(v_city, me_city, 'Москва');

  RETURN QUERY
  SELECT
    g.id,
    g.name,
    g.avatar_url,
    g.description,
    g.created_by,
    g.created_at,
    mc.cnt AS member_count,
    g.is_public,
    EXISTS (
      SELECT 1
      FROM public.group_members gm
      WHERE gm.group_id = g.id AND gm.user_id = me
    ) AS is_member,
    g.city,
    g.sport_key
  FROM public.groups g
  LEFT JOIN LATERAL (
    SELECT count(*)::bigint AS cnt
    FROM public.group_members x
    WHERE x.group_id = g.id
  ) mc ON true
  WHERE g.is_public = true
    AND lower(COALESCE(NULLIF(btrim(g.city), ''), 'Москва')) = lower(v_city)
    AND (v_sport_key IS NULL OR g.sport_key = v_sport_key)
    AND (
      p_query IS NULL OR btrim(p_query) = ''
      OR g.name ILIKE '%' || btrim(p_query) || '%'
      OR g.description ILIKE '%' || btrim(p_query) || '%'
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = g.created_by)
         OR (b.blocker_id = g.created_by AND b.blocked_id = me)
    )
  ORDER BY mc.cnt DESC, g.name ASC
  LIMIT v_limit;
END;
$function$;

DO $verify$
DECLARE
  v_definition text;
  v_public regprocedure := to_regprocedure(
    'public.search_sport_communities(text,integer,text,text)'
  );
  v_private regprocedure := to_regprocedure(
    'private.iskra_rpc_search_sport_communities(text,integer,text,text)'
  );
  v_public_security_definer boolean;
  v_public_config text[];
BEGIN
  IF v_public IS NULL OR v_private IS NULL THEN
    RAISE EXCEPTION 'Expected public and private community-search RPCs';
  END IF;

  SELECT pg_get_functiondef(v_private) INTO v_definition;
  IF position('v_city := COALESCE(v_city, me_city, ''Москва'')' IN v_definition) = 0
     OR position('v_city IS NULL OR' IN v_definition) > 0 THEN
    RAISE EXCEPTION 'Blank community city must fall back to the caller city without disabling the city predicate';
  END IF;

  SELECT p.prosecdef, p.proconfig
  INTO v_public_security_definer, v_public_config
  FROM pg_proc p
  WHERE p.oid = v_public;

  IF v_public_security_definer
     OR NOT (COALESCE(v_public_config, ARRAY[]::text[]) @> ARRAY['search_path=""']) THEN
    RAISE EXCEPTION 'Public community-search wrapper must remain SECURITY INVOKER with an empty search_path';
  END IF;

  IF NOT has_function_privilege('authenticated', v_public, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Community-search wrapper permissions changed unexpectedly';
  END IF;

  IF NOT has_function_privilege('authenticated', v_private, 'EXECUTE')
     OR has_function_privilege('anon', v_private, 'EXECUTE') THEN
    RAISE EXCEPTION 'Private community-search helper permissions changed unexpectedly';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;
