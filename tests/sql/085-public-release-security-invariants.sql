-- ISKRA 085: release-wide public-schema and publication-gate invariants.
-- Read-only assertions inside a transaction; no application rows are changed.
BEGIN;

DO $test$
DECLARE
  v_violations text[];
  v_definer_violations text[];
  v_gate_rows integer;
BEGIN
  SELECT array_agg(format('%I.%I', n.nspname, c.relname) ORDER BY c.relname)
  INTO v_violations
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public'
    AND c.relkind IN ('r', 'p')
    AND NOT c.relrowsecurity;

  IF cardinality(v_violations) > 0 THEN
    RAISE EXCEPTION 'Public tables without RLS: %', array_to_string(v_violations, ', ');
  END IF;

  SELECT array_agg(format('%I.%I', n.nspname, c.relname) ORDER BY c.relname)
  INTO v_violations
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public'
    AND c.relkind IN ('r', 'p')
    AND (
      has_table_privilege('anon', c.oid, 'SELECT')
      OR has_table_privilege('anon', c.oid, 'INSERT')
      OR has_table_privilege('anon', c.oid, 'UPDATE')
      OR has_table_privilege('anon', c.oid, 'DELETE')
      OR has_table_privilege('anon', c.oid, 'TRUNCATE')
    );

  IF cardinality(v_violations) > 0 THEN
    RAISE EXCEPTION 'Anonymous role has direct privileges on public tables: %',
      array_to_string(v_violations, ', ');
  END IF;

  IF has_schema_privilege('anon', 'private', 'USAGE') THEN
    RAISE EXCEPTION 'Anonymous role must not have USAGE on the private schema';
  END IF;

  SELECT array_agg(
    format('%I.%I(%s)', n.nspname, p.proname, pg_get_function_identity_arguments(p.oid))
    ORDER BY p.proname
  )
  INTO v_definer_violations
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.prosecdef
    AND (
      NOT (COALESCE(p.proconfig, ARRAY[]::text[]) @> ARRAY['search_path=""'])
      OR has_function_privilege('anon', p.oid, 'EXECUTE')
    );

  IF cardinality(v_definer_violations) > 0 THEN
    RAISE EXCEPTION 'Public SECURITY DEFINER functions have unsafe search_path or anonymous EXECUTE: %',
      array_to_string(v_definer_violations, ', ');
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'private'
      AND c.relname = 'event_safety_config'
      AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'The private event safety configuration must have RLS enabled';
  END IF;

  SELECT count(*) INTO v_gate_rows
  FROM private.event_safety_config
  WHERE singleton = true
    AND operator_user_id IS NULL
    AND operator_verified IS FALSE
    AND publishing_enabled IS FALSE;

  IF v_gate_rows <> 1 THEN
    RAISE EXCEPTION 'A fresh database must have exactly one closed event-publication gate; found %',
      v_gate_rows;
  END IF;

  IF has_table_privilege('anon', 'private.event_safety_config', 'SELECT')
     OR has_table_privilege('authenticated', 'private.event_safety_config', 'SELECT')
     OR has_table_privilege('anon', 'private.event_safety_config', 'UPDATE')
     OR has_table_privilege('authenticated', 'private.event_safety_config', 'UPDATE') THEN
    RAISE EXCEPTION 'Client roles must not read or update the adult-operator gate';
  END IF;
END;
$test$;

ROLLBACK;
