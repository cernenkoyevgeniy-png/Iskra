-- Convert the app RPCs that can be safely constrained by ordinary RLS into invoker functions.
-- Keep SECURITY DEFINER only where access to masked/private data or privileged state is required.

-- Relationship-scoped profile visibility needed by invoker read RPCs.
DROP POLICY IF EXISTS profiles_select_dm_peer ON public.profiles;
CREATE POLICY profiles_select_dm_peer
ON public.profiles FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.direct_messages dm
    WHERE (dm.sender_id = (SELECT auth.uid()) AND dm.recipient_id = profiles.id)
       OR (dm.recipient_id = (SELECT auth.uid()) AND dm.sender_id = profiles.id)
  )
  AND NOT private.has_block(profiles.id, (SELECT auth.uid()))
  AND NOT private.has_block((SELECT auth.uid()), profiles.id)
);

DROP POLICY IF EXISTS profiles_select_match_peer ON public.profiles;
CREATE POLICY profiles_select_match_peer
ON public.profiles FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.matches m
    WHERE (m.user_a = (SELECT auth.uid()) AND m.user_b = profiles.id)
       OR (m.user_b = (SELECT auth.uid()) AND m.user_a = profiles.id)
  )
  AND NOT private.has_block(profiles.id, (SELECT auth.uid()))
  AND NOT private.has_block((SELECT auth.uid()), profiles.id)
);

DROP POLICY IF EXISTS profiles_select_pending_group_inviter ON public.profiles;
CREATE POLICY profiles_select_pending_group_inviter
ON public.profiles FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.group_invitations gi
    WHERE gi.inviter_id = profiles.id
      AND gi.invitee_id = (SELECT auth.uid())
      AND gi.status = 'pending'
  )
  AND NOT private.has_block(profiles.id, (SELECT auth.uid()))
  AND NOT private.has_block((SELECT auth.uid()), profiles.id)
);

DROP POLICY IF EXISTS groups_select_pending_invitation ON public.groups;
CREATE POLICY groups_select_pending_invitation
ON public.groups FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.group_invitations gi
    WHERE gi.group_id = groups.id
      AND gi.invitee_id = (SELECT auth.uid())
      AND gi.status = 'pending'
  )
);

-- Narrow column grants and RLS for group operations. These policies allow only
-- the same self-service actions implemented by their former SECURITY DEFINER RPCs.
GRANT INSERT (name, description, created_by, is_public)
ON public.groups TO authenticated;
GRANT INSERT (group_id, user_id, is_admin)
ON public.group_members TO authenticated;
GRANT INSERT (group_id, inviter_id, invitee_id, status)
ON public.group_invitations TO authenticated;
GRANT UPDATE (status, responded_at)
ON public.group_invitations TO authenticated;

DROP POLICY IF EXISTS groups_insert_own ON public.groups;
CREATE POLICY groups_insert_own
ON public.groups FOR INSERT TO authenticated
WITH CHECK (created_by = (SELECT auth.uid()));

DROP POLICY IF EXISTS gm_insert_creator_admin ON public.group_members;
CREATE POLICY gm_insert_creator_admin
ON public.group_members FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND is_admin = true
  AND EXISTS (
    SELECT 1
    FROM public.groups g
    WHERE g.id = group_members.group_id
      AND g.created_by = (SELECT auth.uid())
  )
);

DROP POLICY IF EXISTS gm_insert_public_join ON public.group_members;
CREATE POLICY gm_insert_public_join
ON public.group_members FOR INSERT TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND is_admin = false
  AND EXISTS (
    SELECT 1
    FROM public.groups g
    WHERE g.id = group_members.group_id
      AND g.is_public = true
      AND NOT private.has_block((SELECT auth.uid()), g.created_by)
      AND NOT private.has_block(g.created_by, (SELECT auth.uid()))
  )
);

DROP POLICY IF EXISTS gi_insert_group_admin ON public.group_invitations;
CREATE POLICY gi_insert_group_admin
ON public.group_invitations FOR INSERT TO authenticated
WITH CHECK (
  inviter_id = (SELECT auth.uid())
  AND invitee_id <> (SELECT auth.uid())
  AND private.is_group_admin(group_id)
  AND NOT private.has_block(inviter_id, invitee_id)
  AND NOT private.has_block(invitee_id, inviter_id)
  AND NOT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = group_invitations.group_id
      AND gm.user_id = group_invitations.invitee_id
  )
);

DROP POLICY IF EXISTS gi_decline_own_pending ON public.group_invitations;
CREATE POLICY gi_decline_own_pending
ON public.group_invitations FOR UPDATE TO authenticated
USING (
  invitee_id = (SELECT auth.uid())
  AND status = 'pending'
)
WITH CHECK (
  invitee_id = (SELECT auth.uid())
  AND status = 'declined'
);

-- These read RPCs are now constrained by the existing participant/member RLS
-- plus the narrow relationship policies above.
ALTER FUNCTION public.list_conversations() SECURITY INVOKER;
ALTER FUNCTION public.list_my_groups() SECURITY INVOKER;
ALTER FUNCTION public.list_my_invitations() SECURITY INVOKER;
ALTER FUNCTION public.list_my_matches() SECURITY INVOKER;

-- These group RPCs use narrow INSERT/UPDATE grants and row policies.
ALTER FUNCTION public.create_group(text, text, boolean) SECURITY INVOKER;
ALTER FUNCTION public.create_group_invitation(uuid, uuid) SECURITY INVOKER;
ALTER FUNCTION public.decline_group_invitation(uuid) SECURITY INVOKER;
ALTER FUNCTION public.join_group(uuid) SECURITY INVOKER;

-- Preserve the existing empty search_path explicitly.
ALTER FUNCTION public.list_conversations() SET search_path = '';
ALTER FUNCTION public.list_my_groups() SET search_path = '';
ALTER FUNCTION public.list_my_invitations() SET search_path = '';
ALTER FUNCTION public.list_my_matches() SET search_path = '';
ALTER FUNCTION public.create_group(text, text, boolean) SET search_path = '';
ALTER FUNCTION public.create_group_invitation(uuid, uuid) SET search_path = '';
ALTER FUNCTION public.decline_group_invitation(uuid) SET search_path = '';
ALTER FUNCTION public.join_group(uuid) SET search_path = '';

-- The invitee needs to see the private group attached to their pending invite.
-- A LEFT JOIN preserves the pending invite without exposing a blocked inviter's
-- profile through the profile RLS policies.
CREATE OR REPLACE FUNCTION public.list_my_invitations()
RETURNS TABLE(
  id uuid,
  group_id uuid,
  group_name text,
  inviter_id uuid,
  inviter_nickname text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT
    gi.id,
    gi.group_id,
    g.name AS group_name,
    gi.inviter_id,
    p.nickname AS inviter_nickname,
    gi.created_at
  FROM public.group_invitations gi
  JOIN public.groups g ON g.id = gi.group_id
  LEFT JOIN public.profiles p ON p.id = gi.inviter_id
  WHERE gi.invitee_id = me
    AND gi.status = 'pending'
  ORDER BY gi.created_at DESC;
END;
$function$;
