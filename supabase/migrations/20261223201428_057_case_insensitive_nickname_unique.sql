-- Enforce case-insensitive nickname uniqueness at the database layer.
-- The isolated test database was checked and contained no duplicate normalized nicknames.
-- The index closes the race between the client availability check and user creation.

CREATE UNIQUE INDEX IF NOT EXISTS profiles_nickname_lower_key
ON public.profiles (lower(nickname));
