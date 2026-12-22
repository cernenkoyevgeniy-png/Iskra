-- Ensure school/class discovery cannot be called by browser sessions.
BEGIN;

DO $test$
DECLARE
  v_function oid := to_regprocedure('public.search_by_school(text,text,integer)');
BEGIN
  IF v_function IS NULL THEN
    RAISE EXCEPTION 'Expected search_by_school function to exist for explicit access control';
  END IF;

  IF has_function_privilege('anon', v_function, 'EXECUTE')
     OR has_function_privilege('authenticated', v_function, 'EXECUTE') THEN
    RAISE EXCEPTION 'School/class discovery RPC remains callable by browser roles';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_proc p
    CROSS JOIN LATERAL aclexplode(
      COALESCE(p.proacl, acldefault('f', p.proowner))
    ) privilege
    WHERE p.oid = v_function
      AND privilege.grantee = 0
      AND privilege.privilege_type = 'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'School/class discovery RPC still grants EXECUTE to PUBLIC';
  END IF;
END;
$test$;

ROLLBACK;
