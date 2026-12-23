ALTER TABLE public.group_members
    ADD CONSTRAINT group_members_profile_id_fkey
    FOREIGN KEY (user_id)
    REFERENCES public.profiles (id)
    ON DELETE CASCADE;

  NOTIFY pgrst, 'reload schema';