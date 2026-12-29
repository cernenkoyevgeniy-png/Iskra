-- Iskra 049 regression preflight.
-- Create temporary public objects inside a transaction and assert that new
-- application objects are not automatically exposed to anon/authenticated.

BEGIN;

CREATE TABLE public.__iskra_default_acl_preflight_table(id bigint);

CREATE FUNCTION public.__iskra_default_acl_preflight_fn()
RETURNS integer
LANGUAGE sql
AS $function$
  SELECT 1;
$function$;

DO $audit$
BEGIN
  IF has_table_privilege('anon', 'public.__iskra_default_acl_preflight_table', 'SELECT')
     OR has_table_privilege('anon', 'public.__iskra_default_acl_preflight_table', 'INSERT')
     OR has_table_privilege('authenticated', 'public.__iskra_default_acl_preflight_table', 'SELECT')
     OR has_table_privilege('authenticated', 'public.__iskra_default_acl_preflight_table', 'INSERT') THEN
    RAISE EXCEPTION 'TEST_FAIL: new public table is automatically accessible to a client role';
  END IF;

  IF has_function_privilege('anon', 'public.__iskra_default_acl_preflight_fn()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.__iskra_default_acl_preflight_fn()', 'EXECUTE') THEN
    RAISE EXCEPTION 'TEST_FAIL: new public function is automatically executable by a client role';
  END IF;

  IF NOT has_table_privilege('service_role', 'public.__iskra_default_acl_preflight_table', 'SELECT')
     OR NOT has_function_privilege('service_role', 'public.__iskra_default_acl_preflight_fn()', 'EXECUTE') THEN
    RAISE EXCEPTION 'TEST_FAIL: service_role defaults were unexpectedly removed';
  END IF;
END
$audit$;

ROLLBACK;
