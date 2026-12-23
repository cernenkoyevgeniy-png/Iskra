-- Enforce case-insensitive nickname uniqueness at the database layer.
-- The profile audit confirmed no duplicates in the isolated test database.
-- This closes the race between the client availability check and user creation.

CREATE UNIQUE INDEX IF NOT EXISTS profiles_nickname_lower_key
ON public.profiles (lower(nickname));
