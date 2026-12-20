-- Refuse invitation acceptance if the original inviter is no longer
-- an administrator of the invited group. This also invalidates any invitation
-- that may have been modified before the stricter column permissions were set.
CREATE OR REPLACE FUNCTION public.accept_group_invitation(p_invitation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_inv record;
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT *
  INTO v_inv
  FROM public.group_invitations
  WHERE id = p_invitation_id
    AND invitee_id = me
    AND status = 'pending'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Приглашение не найдено';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = v_inv.group_id
      AND gm.user_id = v_inv.inviter_id
      AND gm.is_admin = true
  ) THEN
    RAISE EXCEPTION 'Приглашение больше недействительно';
  END IF;

  IF private.has_block(me, v_inv.inviter_id)
     OR private.has_block(v_inv.inviter_id, me) THEN
    RAISE EXCEPTION 'Нельзя принять приглашение из-за настроек блокировки';
  END IF;

  UPDATE public.group_invitations
  SET status = 'accepted', responded_at = now()
  WHERE id = p_invitation_id;

  INSERT INTO public.group_members (group_id, user_id, is_admin)
  VALUES (v_inv.group_id, me, false)
  ON CONFLICT (group_id, user_id) DO NOTHING;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.accept_group_invitation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_group_invitation(uuid) TO authenticated;
