-- Disable school/class discovery for the school-focused pilot.
-- Profile owners may retain their own school details, but no authenticated
-- client can enumerate other users by school or class through this RPC.
REVOKE ALL ON FUNCTION public.search_by_school(text, text, integer)
  FROM PUBLIC, anon, authenticated;

NOTIFY pgrst, 'reload schema';
