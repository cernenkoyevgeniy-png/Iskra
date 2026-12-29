-- ISKRA 090: tables intentionally protected by RLS with no policies
-- must remain unreachable to browser roles through direct table privileges.
--
-- Supabase's "RLS enabled, no policy" advisor finding is informational only
-- when the table is also inaccessible by grants. Do not add a permissive policy
-- merely to silence the advisor. This does NOT verify the PostgREST exposed-
-- schema allowlist; the private schema must be excluded in Data API settings
-- and checked with negative REST tests (see release-readiness documentation).
BEGIN;

DO $test$
DECLARE
  v_table record;
  v_role text;
  v_privilege text;
  v_checked integer := 0;
  v_roles text[] := ARRAY['anon', 'authenticated'];
  v_privileges text[] := ARRAY[
    'SELECT', 'INSERT', 'UPDATE', 'DELETE',
    'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'
  ];
BEGIN
  FOR v_table IN
    SELECT n.nspname AS schema_name, c.relname AS table_name, c.oid AS table_oid
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind IN ('r', 'p')
      AND n.nspname IN ('public', 'private')
      AND c.relrowsecurity
      AND NOT EXISTS (
        SELECT 1
        FROM pg_policies p
        WHERE p.schemaname = n.nspname
          AND p.tablename = c.relname
      )
    ORDER BY n.nspname, c.relname
  LOOP
    v_checked := v_checked + 1;

    FOREACH v_role IN ARRAY v_roles LOOP
      FOREACH v_privilege IN ARRAY v_privileges LOOP
        IF has_table_privilege(v_role, v_table.table_oid, v_privilege) THEN
          RAISE EXCEPTION
            'RLS table %.% has direct % privilege for browser role %',
            v_table.schema_name, v_table.table_name, v_privilege, v_role;
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;

  IF v_checked = 0 THEN
    RAISE EXCEPTION
      'Expected at least one RLS-enabled table with no policies; review the test assumptions before removing this guard';
  END IF;
END;
$test$;

ROLLBACK;
