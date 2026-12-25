-- Migration 017 already created the valid unique index
-- profiles_nickname_ci_idx on lower(nickname). Migration 057 added an
-- equivalent second index. Remove only the redundant, unused index; keep
-- the original index that is already used by the application.

DROP INDEX IF EXISTS public.profiles_nickname_lower_key;
