/*
# Iskra 034 — do not disclose another user's privacy toggles

get_profile_visible is used both for the current user's own profile and for
opening another user's profile. Privacy preferences are returned only to the
profile owner; other viewers receive false for these internal preference flags.
No profile rows are modified.
*/

CREATE OR REPLACE FUNCTION public.get_profile_visible(target_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  p record;
  can_see_school boolean;
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT *
  INTO p
  FROM public.profiles
  WHERE id = target_id;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = target_id AND b.blocked_id = me)
       OR (b.blocker_id = me AND b.blocked_id = target_id)
  ) THEN
    RETURN NULL;
  END IF;

  -- SECURITY DEFINER bypasses profile RLS, so enforce search privacy here too.
  IF target_id <> me AND p.hidden_from_search THEN
    RETURN NULL;
  END IF;

  can_see_school := (target_id = me) OR p.show_school;

  RETURN jsonb_build_object(
    'id', p.id,
    'nickname', p.nickname,
    'avatar_url', p.avatar_url,
    'bio', p.bio,
    'interests', p.interests,
    'school', CASE WHEN can_see_school THEN p.school ELSE NULL END,
    'grade', CASE WHEN can_see_school THEN p.grade ELSE NULL END,
    'show_school', CASE WHEN target_id = me THEN p.show_school ELSE false END,
    'dm_privacy', CASE WHEN target_id = me THEN p.dm_privacy ELSE 'all' END,
    'hidden_from_search', CASE WHEN target_id = me THEN p.hidden_from_search ELSE false END,
    'hidden_from_match', CASE WHEN target_id = me THEN p.hidden_from_match ELSE false END,
    'created_at', p.created_at,
    'updated_at', p.updated_at
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.get_profile_visible(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_profile_visible(uuid) TO authenticated;
