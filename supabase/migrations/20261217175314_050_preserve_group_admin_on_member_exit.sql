-- Iskra 050 — avoid ownerless groups when their last administrator leaves.
-- If an admin membership is removed/demoted and no admin remains, promote the
-- longest-standing remaining member. If no members remain, delete the empty group.

CREATE OR REPLACE FUNCTION private.ensure_group_admin_after_membership_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_group_id uuid;
  v_next_admin_id uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.is_admin IS NOT TRUE THEN
      RETURN OLD;
    END IF;
    v_group_id := OLD.group_id;
  ELSIF TG_OP = 'UPDATE' THEN
    IF OLD.is_admin IS NOT TRUE OR NEW.is_admin IS TRUE THEN
      RETURN NEW;
    END IF;
    v_group_id := NEW.group_id;
  ELSE
    RETURN NULL;
  END IF;

  -- During a group deletion the parent row is already being removed; do not
  -- interfere with its normal FK cascade.
  IF NOT EXISTS (
    SELECT 1 FROM public.groups g WHERE g.id = v_group_id
  ) THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;

  -- A surviving administrator already exists.
  IF EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = v_group_id
      AND gm.is_admin = true
  ) THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;

  -- Promote the earliest-joined remaining member, with a stable tie-breaker.
  SELECT gm.user_id
  INTO v_next_admin_id
  FROM public.group_members gm
  WHERE gm.group_id = v_group_id
  ORDER BY gm.joined_at ASC, gm.user_id ASC
  LIMIT 1;

  IF v_next_admin_id IS NULL THEN
    -- Do not leave an empty group with no administrator or members.
    DELETE FROM public.groups
    WHERE id = v_group_id;
  ELSE
    UPDATE public.group_members
    SET is_admin = true
    WHERE group_id = v_group_id
      AND user_id = v_next_admin_id
      AND is_admin = false;
  END IF;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.ensure_group_admin_after_membership_change()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS ensure_group_admin_after_member_delete ON public.group_members;
CREATE TRIGGER ensure_group_admin_after_member_delete
AFTER DELETE ON public.group_members
FOR EACH ROW
EXECUTE FUNCTION private.ensure_group_admin_after_membership_change();

DROP TRIGGER IF EXISTS ensure_group_admin_after_member_demotion ON public.group_members;
CREATE TRIGGER ensure_group_admin_after_member_demotion
AFTER UPDATE OF is_admin ON public.group_members
FOR EACH ROW
EXECUTE FUNCTION private.ensure_group_admin_after_membership_change();
