-- Prevent the client from writing school and grade identifiers.
-- A trigger also clears legacy values whenever a profile row changes.
-- Historical values are not bulk-deleted; they are cleared on the next profile write.

CREATE OR REPLACE FUNCTION private.clear_profile_school_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
BEGIN
  NEW.school := NULL;
  NEW.grade := NULL;
  NEW.show_school := false;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS profiles_clear_school_fields ON public.profiles;

CREATE TRIGGER profiles_clear_school_fields
BEFORE INSERT OR UPDATE ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION private.clear_profile_school_fields();

REVOKE INSERT (school, grade, show_school)
ON TABLE public.profiles
FROM PUBLIC, anon, authenticated;

REVOKE UPDATE (school, grade, show_school)
ON TABLE public.profiles
FROM PUBLIC, anon, authenticated;
