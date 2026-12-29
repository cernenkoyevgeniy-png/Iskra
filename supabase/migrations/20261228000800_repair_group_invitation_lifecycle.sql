-- Group invitations are a lifecycle, not a one-time permanent status.
-- Keep at most one pending invitation per group/member pair, but permit a
-- previously accepted or declined member to be invited again later.
ALTER TABLE public.group_invitations
  DROP CONSTRAINT IF EXISTS group_invitations_group_id_invitee_id_status_key;

CREATE UNIQUE INDEX IF NOT EXISTS group_invitations_one_pending_per_pair_uidx
  ON public.group_invitations (group_id, invitee_id)
  WHERE status = 'pending';

-- Remove legacy pending rows whose inviter is no longer an administrator.
-- This also repairs any stale rows that predate the new maintenance triggers.
DELETE FROM public.group_invitations gi
WHERE gi.status = 'pending'
  AND NOT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = gi.group_id
      AND gm.user_id = gi.inviter_id
      AND gm.is_admin = true
  );

-- Pending invitations created by a user become stale when that user loses
-- administrator rights or leaves the group. Remove them so invitees do not
-- see actions that can no longer succeed.
CREATE OR REPLACE FUNCTION private.revoke_pending_group_invitations_on_admin_loss()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_group_id uuid;
  v_user_id uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.is_admin IS DISTINCT FROM true THEN
      RETURN OLD;
    END IF;
    v_group_id := OLD.group_id;
    v_user_id := OLD.user_id;
  ELSIF TG_OP = 'UPDATE' THEN
    IF OLD.is_admin IS DISTINCT FROM true OR NEW.is_admin IS true THEN
      RETURN NEW;
    END IF;
    v_group_id := OLD.group_id;
    v_user_id := OLD.user_id;
  ELSE
    RETURN NULL;
  END IF;

  DELETE FROM public.group_invitations gi
  WHERE gi.group_id = v_group_id
    AND gi.inviter_id = v_user_id
    AND gi.status = 'pending';

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.revoke_pending_group_invitations_on_admin_loss()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS revoke_group_invites_after_admin_delete ON public.group_members;
CREATE TRIGGER revoke_group_invites_after_admin_delete
AFTER DELETE ON public.group_members
FOR EACH ROW
EXECUTE FUNCTION private.revoke_pending_group_invitations_on_admin_loss();

DROP TRIGGER IF EXISTS revoke_group_invites_after_admin_demotion ON public.group_members;
CREATE TRIGGER revoke_group_invites_after_admin_demotion
AFTER UPDATE OF is_admin ON public.group_members
FOR EACH ROW
EXECUTE FUNCTION private.revoke_pending_group_invitations_on_admin_loss();
