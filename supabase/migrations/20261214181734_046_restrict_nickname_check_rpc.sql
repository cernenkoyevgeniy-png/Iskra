-- Remove the public nickname-availability oracle.
-- Signup now relies on the case-insensitive unique index on profiles.nickname.
-- This prevents anonymous and authenticated clients from enumerating nicknames.

REVOKE ALL ON FUNCTION public.check_nickname_available(text)
  FROM PUBLIC, anon, authenticated;
