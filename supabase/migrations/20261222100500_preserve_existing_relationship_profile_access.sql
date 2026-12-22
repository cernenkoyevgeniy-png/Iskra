-- Keep an existing relationship usable when a profile is hidden from discovery.
-- This mirrors profiles_select_visible: hidden_from_search blocks discovery,
-- not an existing DM, match, or pending invitation.

CREATE OR REPLACE FUNCTION private.iskra_rpc_get_profile_visible(target_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  me uuid := auth.uid();
  p record;
  can_see_school boolean;
  has_existing_relationship boolean := false;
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

  IF target_id <> me AND p.hidden_from_search THEN
    SELECT
      EXISTS (
        SELECT 1
        FROM public.direct_messages dm
        WHERE (dm.sender_id = me AND dm.recipient_id = target_id)
           OR (dm.sender_id = target_id AND dm.recipient_id = me)
      )
      OR EXISTS (
        SELECT 1
        FROM public.matches m
        WHERE (m.user_a = me AND m.user_b = target_id)
           OR (m.user_a = target_id AND m.user_b = me)
      )
      OR EXISTS (
        SELECT 1
        FROM public.group_invitations gi
        WHERE gi.inviter_id = target_id
          AND gi.invitee_id = me
          AND gi.status = 'pending'
      )
    INTO has_existing_relationship;

    IF NOT has_existing_relationship THEN
      RETURN NULL;
    END IF;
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

REVOKE ALL ON FUNCTION private.iskra_rpc_get_profile_visible(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_get_profile_visible(uuid)
  TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
