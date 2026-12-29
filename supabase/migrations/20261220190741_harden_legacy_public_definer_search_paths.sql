-- These legacy helpers have schema-qualified references throughout.
-- Pin their search_path to empty to prevent object resolution via mutable schemas.
ALTER FUNCTION public.check_nickname_available(text) SET search_path = '';
ALTER FUNCTION public.get_dm_privacy(uuid) SET search_path = '';
ALTER FUNCTION public.handle_new_user() SET search_path = '';
ALTER FUNCTION public.has_block(uuid, uuid) SET search_path = '';
ALTER FUNCTION public.has_match(uuid, uuid) SET search_path = '';
ALTER FUNCTION public.has_prior_dm(uuid, uuid) SET search_path = '';
ALTER FUNCTION public.is_group_admin(uuid) SET search_path = '';
ALTER FUNCTION public.is_group_member(uuid) SET search_path = '';
