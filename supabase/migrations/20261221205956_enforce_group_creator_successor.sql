-- When a creator leaves, transfer ownership and admin rights atomically.
-- If no successor exists, remove the now-empty group rather than orphaning it.
CREATE OR REPLACE FUNCTION private.iskra_rpc_leave_group(p_group_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_creator uuid;
  v_next_owner uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT g.created_by
  INTO v_creator
  FROM public.groups g
  WHERE g.id = p_group_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Группа не найдена';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = v_user
  ) THEN
    RAISE EXCEPTION 'Ты не состоишь в этой группе';
  END IF;

  IF v_creator = v_user THEN
    SELECT gm.user_id
    INTO v_next_owner
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id <> v_user
    ORDER BY gm.is_admin DESC, gm.joined_at ASC, gm.user_id ASC
    LIMIT 1;

    IF v_next_owner IS NULL THEN
      DELETE FROM public.groups
      WHERE id = p_group_id;
      RETURN;
    END IF;

    -- The next owner must be an administrator before ownership changes.
    UPDATE public.group_members
    SET is_admin = true
    WHERE group_id = p_group_id
      AND user_id = v_next_owner
      AND is_admin = false;

    UPDATE public.groups
    SET created_by = v_next_owner
    WHERE id = p_group_id;
  END IF;

  DELETE FROM public.group_members
  WHERE group_id = p_group_id
    AND user_id = v_user;
END;
$function$;
