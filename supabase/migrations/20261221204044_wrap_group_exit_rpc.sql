-- Keep exposed RPC wrappers SECURITY INVOKER. The narrowly scoped private
-- implementation performs the membership/ownership changes after checking auth.uid().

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

  DELETE FROM public.group_members
  WHERE group_id = p_group_id
    AND user_id = v_user;

  -- Existing membership trigger promotes the oldest remaining member when
  -- the last administrator leaves, and deletes an empty group.
  IF v_creator = v_user AND EXISTS (
    SELECT 1 FROM public.groups g WHERE g.id = p_group_id
  ) THEN
    SELECT gm.user_id
    INTO v_next_owner
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
    ORDER BY gm.is_admin DESC, gm.joined_at ASC, gm.user_id ASC
    LIMIT 1;

    IF v_next_owner IS NOT NULL THEN
      UPDATE public.groups
      SET created_by = v_next_owner
      WHERE id = p_group_id;
    END IF;
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_leave_group(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_leave_group(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.leave_group(p_group_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
BEGIN
  PERFORM private.iskra_rpc_leave_group(p_group_id);
END;
$wrapper$;

REVOKE ALL ON FUNCTION public.leave_group(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_group(uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
