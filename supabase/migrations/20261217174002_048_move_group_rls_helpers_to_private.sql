-- Iskra 048 — keep group-membership SECURITY DEFINER helpers out of public.
-- Policies still need EXECUTE access, but these implementation helpers are not
-- intended as client-facing RPC endpoints.

CREATE OR REPLACE FUNCTION private.is_group_member(gid uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = gid
      AND gm.user_id = auth.uid()
  );
$function$;

CREATE OR REPLACE FUNCTION private.is_group_admin(gid uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = gid
      AND gm.user_id = auth.uid()
      AND gm.is_admin = true
  );
$function$;

REVOKE ALL ON FUNCTION private.is_group_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_group_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_group_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_group_admin(uuid) TO authenticated;

-- Remove the public RPC permission from the former helper endpoints.
REVOKE ALL ON FUNCTION public.is_group_member(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.is_group_admin(uuid) FROM PUBLIC, anon, authenticated;

-- Repoint all active RLS policies to the private helpers.
DROP POLICY IF EXISTS groups_select_member ON public.groups;
CREATE POLICY groups_select_member
  ON public.groups FOR SELECT TO authenticated
  USING (private.is_group_member(groups.id));

DROP POLICY IF EXISTS groups_delete_admin ON public.groups;
CREATE POLICY groups_delete_admin
  ON public.groups FOR DELETE TO authenticated
  USING (private.is_group_admin(groups.id));

DROP POLICY IF EXISTS gm_select_member ON public.group_members;
CREATE POLICY gm_select_member
  ON public.group_members FOR SELECT TO authenticated
  USING (private.is_group_member(group_members.group_id));

DROP POLICY IF EXISTS gm_update_admin ON public.group_members;
CREATE POLICY gm_update_admin
  ON public.group_members FOR UPDATE TO authenticated
  USING (
    private.is_group_admin(group_members.group_id)
    AND group_members.user_id <> (SELECT auth.uid())
  )
  WITH CHECK (
    private.is_group_admin(group_members.group_id)
    AND group_members.user_id <> (SELECT auth.uid())
  );

DROP POLICY IF EXISTS gm_delete_self_or_admin ON public.group_members;
CREATE POLICY gm_delete_self_or_admin
  ON public.group_members FOR DELETE TO authenticated
  USING (
    group_members.user_id = (SELECT auth.uid())
    OR private.is_group_admin(group_members.group_id)
  );

DROP POLICY IF EXISTS gmsg_select_member ON public.group_messages;
CREATE POLICY gmsg_select_member
  ON public.group_messages FOR SELECT TO authenticated
  USING (private.is_group_member(group_messages.group_id));

DROP POLICY IF EXISTS gmsg_insert_member ON public.group_messages;
CREATE POLICY gmsg_insert_member
  ON public.group_messages FOR INSERT TO authenticated
  WITH CHECK (
    group_messages.sender_id = (SELECT auth.uid())
    AND private.is_group_member(group_messages.group_id)
  );

DROP POLICY IF EXISTS gmr_insert_own ON public.group_message_reads;
CREATE POLICY gmr_insert_own
  ON public.group_message_reads FOR INSERT TO authenticated
  WITH CHECK (
    group_message_reads.user_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.group_messages m
      WHERE m.id = group_message_reads.message_id
        AND private.is_group_member(m.group_id)
    )
  );

DROP POLICY IF EXISTS gi_select_invited ON public.group_invitations;
CREATE POLICY gi_select_invited
  ON public.group_invitations FOR SELECT TO authenticated
  USING (
    group_invitations.invitee_id = (SELECT auth.uid())
    OR private.is_group_admin(group_invitations.group_id)
  );

-- The SECURITY DEFINER invitation RPC must use the private helper too.
CREATE OR REPLACE FUNCTION public.create_group_invitation(
  p_group_id uuid,
  p_invitee_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_inv_id uuid;
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF p_group_id IS NULL OR p_invitee_id IS NULL OR me = p_invitee_id THEN
    RAISE EXCEPTION 'Недопустимый пользователь или группа';
  END IF;

  IF NOT private.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Только администратор может приглашать';
  END IF;

  IF private.has_block(me, p_invitee_id)
     OR private.has_block(p_invitee_id, me) THEN
    RAISE EXCEPTION 'Нельзя пригласить пользователя из-за настроек блокировки';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = p_invitee_id
  ) THEN
    RAISE EXCEPTION 'Пользователь уже состоит в группе';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.group_invitations gi
    WHERE gi.group_id = p_group_id
      AND gi.invitee_id = p_invitee_id
      AND gi.status = 'pending'
  ) THEN
    RAISE EXCEPTION 'Приглашение уже отправлено';
  END IF;

  INSERT INTO public.group_invitations (
    group_id, inviter_id, invitee_id, status
  )
  VALUES (p_group_id, me, p_invitee_id, 'pending')
  RETURNING id INTO v_inv_id;

  RETURN v_inv_id;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.create_group_invitation(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_group_invitation(uuid, uuid)
  TO authenticated;

NOTIFY pgrst, 'reload schema';
