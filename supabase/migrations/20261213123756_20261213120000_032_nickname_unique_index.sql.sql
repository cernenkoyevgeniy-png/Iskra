/*
# Enforce nickname uniqueness at the database level

1. Gap found
- profiles.nickname had only a length CHECK (3..24). Uniqueness was enforced
  only by the check_nickname_available RPC in the app, which is a race window:
  two simultaneous signups could take the same nickname.

2. Change
- Add a case-insensitive unique index on lower(nickname). Existing data has no
  duplicates, so the index builds cleanly. No data is modified or removed.
- This makes the DB the source of truth: even if the RPC check is bypassed,
  a duplicate signup fails with a unique violation the app surfaces as
  "nickname already taken".
*/

CREATE UNIQUE INDEX IF NOT EXISTS profiles_nickname_lower_key
ON public.profiles (lower(nickname));
