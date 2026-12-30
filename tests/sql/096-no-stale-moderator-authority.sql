-- ISKRA 096: no SECURITY DEFINER routine or RLS policy may treat a
-- moderator JWT claim as an authority without the owner-controlled staff
-- assignment predicate. Catalog-only assertions; no user rows are touched.
BEGIN;

DO $test$
DECLARE
  v_function record;
  v_policy record;
  v_definition text;
  v_policy_expression text;
BEGIN
  FOR v_function IN
    SELECT n.nspname AS schema_name,
           p.proname AS function_name,
           pg_get_function_identity_arguments(p.oid) AS arguments,
           p.oid AS function_oid
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public', 'private', 'storage')
      AND p.prokind = 'f'
      AND p.prosecdef = true
      AND p.proname NOT IN (
        'is_verified_safety_operator',
        'is_verified_appeal_reviewer'
      )
    ORDER BY n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)
  LOOP
    v_definition := lower(pg_get_functiondef(v_function.function_oid));

    IF position('app_metadata' IN v_definition) > 0
       AND position('moderator' IN v_definition) > 0
       AND position('private.is_verified_safety_operator()' IN v_definition) = 0 THEN
      RAISE EXCEPTION
        'Function %.%(%) relies on moderator metadata without the active owner-controlled operator predicate',
        v_function.schema_name, v_function.function_name, v_function.arguments;
    END IF;
  END LOOP;

  FOR v_policy IN
    SELECT schemaname, tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname IN ('public', 'private', 'storage')
    ORDER BY schemaname, tablename, policyname
  LOOP
    v_policy_expression := lower(
      COALESCE(v_policy.qual, '') || ' ' || COALESCE(v_policy.with_check, '')
    );

    IF position('app_metadata' IN v_policy_expression) > 0
       AND position('moderator' IN v_policy_expression) > 0
       AND position('private.is_verified_safety_operator' IN v_policy_expression) = 0 THEN
      RAISE EXCEPTION
        'RLS policy %.%.% relies on moderator metadata without the active owner-controlled operator predicate',
        v_policy.schemaname, v_policy.tablename, v_policy.policyname;
    END IF;
  END LOOP;
END;
$test$;

ROLLBACK;
