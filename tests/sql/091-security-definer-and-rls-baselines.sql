-- ISKRA 091: application security baselines for RLS and SECURITY DEFINER routines.
-- This is a catalog-only regression test. It does not read user rows or mutate data.
BEGIN;

DO $test$
DECLARE
  v_function record;
  v_table record;
  v_security_definer_count integer := 0;
BEGIN
  -- Every application table in an API-relevant schema must retain RLS.
  FOR v_table IN
    SELECT n.nspname AS schema_name, c.relname AS table_name
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind IN ('r', 'p')
      AND n.nspname IN ('public', 'private', 'storage')
      AND NOT c.relrowsecurity
    ORDER BY n.nspname, c.relname
  LOOP
    RAISE EXCEPTION
      'Application table %.% has RLS disabled',
      v_table.schema_name, v_table.table_name;
  END LOOP;

  -- SECURITY DEFINER functions must pin an empty search_path. This prevents
  -- object-shadowing through caller-controlled schemas or temporary objects.
  FOR v_function IN
    SELECT
      p.oid AS function_oid,
      n.nspname AS schema_name,
      p.proname AS function_name,
      pg_get_function_identity_arguments(p.oid) AS arguments,
      p.proconfig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE p.prosecdef = true
      AND n.nspname IN ('public', 'private', 'storage')
    ORDER BY n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)
  LOOP
    v_security_definer_count := v_security_definer_count + 1;

    IF NOT (COALESCE(v_function.proconfig, ARRAY[]::text[]) @> ARRAY['search_path=""']) THEN
      RAISE EXCEPTION
        'SECURITY DEFINER %.%(%) must set an empty search_path',
        v_function.schema_name, v_function.function_name, v_function.arguments;
    END IF;

    -- Public-schema SECURITY DEFINER routines are not browser RPCs. Test
    -- effective privileges, which also detects inherited PUBLIC EXECUTE.
    IF v_function.schema_name = 'public'
       AND (
         has_function_privilege('anon', v_function.function_oid, 'EXECUTE')
         OR has_function_privilege('authenticated', v_function.function_oid, 'EXECUTE')
       ) THEN
      RAISE EXCEPTION
        'Public SECURITY DEFINER %.%(%) is executable by a browser role',
        v_function.schema_name, v_function.function_name, v_function.arguments;
    END IF;
  END LOOP;

  -- Require the project to keep at least one SECURITY DEFINER routine in the
  -- audited application schemas so the guard cannot silently become vacuous.
  IF v_security_definer_count = 0 THEN
    RAISE EXCEPTION
      'No application SECURITY DEFINER routines found; review the test scope';
  END IF;

  -- Any view intentionally readable by browser roles must opt into invoker
  -- semantics so it cannot silently bypass the underlying table RLS policies.
  FOR v_table IN
    SELECT n.nspname AS schema_name, c.relname AS view_name
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind IN ('v', 'm')
      AND n.nspname = 'public'
      AND (
        has_table_privilege('anon', c.oid, 'SELECT')
        OR has_table_privilege('authenticated', c.oid, 'SELECT')
      )
      AND NOT (COALESCE(c.reloptions, ARRAY[]::text[]) @> ARRAY['security_invoker=true'])
    ORDER BY c.relname
  LOOP
    RAISE EXCEPTION
      'Browser-readable view %.% must use security_invoker=true',
      v_table.schema_name, v_table.view_name;
  END LOOP;
END;
$test$;

ROLLBACK;
