/*
# Iskra security fixes 032

- Move cross-user SECURITY DEFINER helpers out of the exposed public schema.
- Rebuild policies to use the private helpers.
- Enforce block relationships in both directions for new DMs.
- Repeat block checks inside SECURITY DEFINER group invitation RPCs.
- No table data is deleted or modified.
*/

CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;

CREATE OR REPLACE FUNCTION private.has_block(p_blocker uuid, p_blocked uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE b.blocker_id = p_blocker AND b.blocked_id = p_blocked
  );
$function$;

CREATE OR REPLACE FUNCTION private.get_dm_privacy(p_user_id uuid)
RETURNS text
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT COALESCE(
    (SELECT p.dm_privacy FROM public.profiles p WHERE p.id = p_user_id),
    'all'
  );
$function$;

CREATE OR REPLACE FUNCTION private.has_match(p_user_a uuid, p_user_b uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.matches m
    WHERE (m.user_a = p_user_a AND m.user_b = p_user_b)
       OR (m.user_a = p_user_b AND m.user_b = p_user_a)
  );
$function$;

CREATE OR REPLACE FUNCTION private.has_prior_dm(p_user_a uuid, p_user_b uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.direct_messages d
    WHERE d.sender_id = p_user_a
      AND d.recipient_id = p_user_b
      AND d.deleted_at IS NULL
  );
$function$;

REVOKE ALL ON FUNCTION private.has_block(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.get_dm_privacy(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.has_match(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.has_prior_dm(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.has_block(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.get_dm_privacy(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_match(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_prior_dm(uuid, uuid) TO authenticated;

-- The old public RPC endpoints must no longer be callable by signed-in users.
REVOKE EXECUTE ON FUNCTION public.has_block(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.get_dm_privacy(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.has_match(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.has_prior_dm(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- DM access: keep the original recipient privacy rules and enforce blocks both ways.
DROP POLICY IF EXISTS "dm_insert_own" ON public.direct_messages;
CREATE POLICY "dm_insert_own" ON public.direct_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid()
    AND NOT private.has_block(recipient_id, auth.uid())
    AND NOT private.has_block(auth.uid(), recipient_id)
    AND (
      private.get_dm_privacy(recipient_id) = 'all'
      OR (
        private.get_dm_privacy(recipient_id) = 'matches'
        AND private.has_match(auth.uid(), recipient_id)
      )
      OR (
        private.get_dm_privacy(recipient_id) = 'none'
        AND private.has_prior_dm(recipient_id, auth.uid())
      )
    )
  );

DROP POLICY IF EXISTS "dm_select_participants" ON public.direct_messages;
CREATE POLICY "dm_select_participants" ON public.direct_messages
  FOR SELECT TO authenticated
  USING (
    (sender_id = auth.uid() OR recipient_id = auth.uid())
    AND NOT private.has_block(
      CASE WHEN sender_id = auth.uid() THEN recipient_id ELSE sender_id END,
      auth.uid()
    )
    AND NOT private.has_block(
      auth.uid(),
      CASE WHEN sender_id = auth.uid() THEN recipient_id ELSE sender_id END
    )
  );

-- Profile visibility still respects the existing search privacy setting.
DROP POLICY IF EXISTS "profiles_select_visible" ON public.profiles;
CREATE POLICY "profiles_select_visible" ON public.profiles
  FOR SELECT TO authenticated
  USING (
    id = auth.uid()
    OR (
      hidden_from_search = false
      AND NOT private.has_block(id, auth.uid())
      AND NOT private.has_block(auth.uid(), id)
    )
  );

-- Keep group invitation RLS checks and make them use the non-exposed helper.
DROP POLICY IF EXISTS "gi_insert_admin" ON public.group_invitations;
CREATE POLICY "gi_insert_admin" ON public.group_invitations
  FOR INSERT TO authenticated
  WITH CHECK (
    inviter_id = auth.uid()
    AND is_group_admin(group_id)
    AND invitee_id <> auth.uid()
    AND NOT private.has_block(auth.uid(), invitee_id)
    AND NOT private.has_block(invitee_id, auth.uid())
  );

-- SECURITY DEFINER bypasses table RLS, so validate blocks inside the RPC too.
CREATE OR REPLACE FUNCTION public.create_group_invitation(p_group_id uuid, p_invitee_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_inv_id uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;
  IF me = p_invitee_id THEN RAISE EXCEPTION 'Нельзя пригласить себя'; END IF;
  IF NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Только администратор может приглашать';
  END IF;

  IF private.has_block(me, p_invitee_id)
     OR private.has_block(p_invitee_id, me) THEN
    RAISE EXCEPTION 'Нельзя пригласить пользователя из-за настроек блокировки';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.group_members gm
    WHERE gm.group_id = p_group_id AND gm.user_id = p_invitee_id
  ) THEN
    RAISE EXCEPTION 'Пользователь уже состоит в группе';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.group_invitations gi
    WHERE gi.group_id = p_group_id
      AND gi.invitee_id = p_invitee_id
      AND gi.status = 'pending'
  ) THEN
    RAISE EXCEPTION 'Приглашение уже отправлено';
  END IF;

  INSERT INTO public.group_invitations (group_id, inviter_id, invitee_id, status)
  VALUES (p_group_id, me, p_invitee_id, 'pending')
  RETURNING id INTO v_inv_id;

  RETURN v_inv_id;
END;
$function$;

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
  IF me IS NULL THEN RAISE EXCEPTION 'Не авторизован'; END IF;

  SELECT * INTO v_inv
  FROM public.group_invitations
  WHERE id = p_invitation_id
    AND invitee_id = me
    AND status = 'pending'
  FOR UPDATE;

  IF NOT FOUND THEN RAISE EXCEPTION 'Приглашение не найдено'; END IF;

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

GRANT EXECUTE ON FUNCTION public.create_group_invitation(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_group_invitation(uuid) TO authenticated;
