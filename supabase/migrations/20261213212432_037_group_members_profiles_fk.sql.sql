-- Allow PostgREST to resolve group_members -> profiles embeds.
-- Every membership user_id must also have a public.profiles row.
ALTER TABLE public.group_members
  ADD CONSTRAINT group_members_profile_id_fkey
  FOREIGN KEY (user_id)
  REFERENCES public.profiles (id)
  ON DELETE CASCADE;

-- Refresh PostgREST's relationship cache after the constraint is created.
NOTIFY pgrst, 'reload schema';
