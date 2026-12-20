-- Iskra 049 — prevent future public-schema objects from being exposed by default.
-- Existing tables/functions are not changed by ALTER DEFAULT PRIVILEGES.
-- New application objects created by postgres must receive explicit grants
-- and RLS policies in their own migration before they can be used via Data API.

-- PostgreSQL grants EXECUTE on new functions to PUBLIC by default.
-- Supabase additionally configures grants for anon/authenticated in this project.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;

-- New public tables and sequences are not automatically client-accessible.
-- service_role is preserved for controlled server-side operations.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON TABLES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON FUNCTIONS FROM anon, authenticated;

-- NOTE: privileges created by Supabase's internal supabase_admin role are
-- managed by the platform and cannot be changed by this project's DB role.
-- Application migrations in this repository execute as postgres.
