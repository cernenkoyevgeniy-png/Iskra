-- Consolidate equivalent permissive RLS policies without widening access.
-- All former policies were PERMISSIVE; their semantics were OR. The combined
-- predicates below preserve each original authorization branch exactly.

-- Profiles: retain owner visibility and the previous visible-profile rule,
-- while preserving access to an existing DM peer, match peer, or pending
-- group-invitation sender even when hidden_from_search is enabled.
DROP POLICY IF EXISTS profiles_select_dm_peer ON public.profiles;
DROP POLICY IF EXISTS profiles_select_match_peer ON public.profiles;
DROP POLICY IF EXISTS profiles_select_pending_group_inviter ON public.profiles;

ALTER POLICY profiles_select_visible ON public.profiles
USING (
  id = (SELECT auth.uid())
  OR (
    NOT private.has_block(id, (SELECT auth.uid()))
    AND NOT private.has_block((SELECT auth.uid()), id)
    AND (
      hidden_from_search = false
      OR EXISTS (
        SELECT 1
        FROM public.direct_messages dm
        WHERE
          (dm.sender_id = (SELECT auth.uid()) AND dm.recipient_id = profiles.id)
          OR
          (dm.recipient_id = (SELECT auth.uid()) AND dm.sender_id = profiles.id)
      )
      OR EXISTS (
        SELECT 1
        FROM public.matches m
        WHERE
          (m.user_a = (SELECT auth.uid()) AND m.user_b = profiles.id)
          OR
          (m.user_b = (SELECT auth.uid()) AND m.user_a = profiles.id)
      )
      OR EXISTS (
        SELECT 1
        FROM public.group_invitations gi
        WHERE gi.inviter_id = profiles.id
          AND gi.invitee_id = (SELECT auth.uid())
          AND gi.status = 'pending'
      )
    )
  )
);

-- Groups: preserve creator, public, member, and pending-invite visibility.
DROP POLICY IF EXISTS groups_select_pending_invitation ON public.groups;

ALTER POLICY groups_select_visible ON public.groups
USING (
  created_by = (SELECT auth.uid())
  OR is_public = true
  OR private.is_group_member(groups.id)
  OR EXISTS (
    SELECT 1
    FROM public.group_invitations gi
    WHERE gi.group_id = groups.id
      AND gi.invitee_id = (SELECT auth.uid())
      AND gi.status = 'pending'
  )
);

-- Group membership INSERT: preserve creator self-admin insertion and
-- unblocked self-join into public groups as mutually exclusive branches.
DROP POLICY IF EXISTS gm_insert_creator_admin ON public.group_members;
DROP POLICY IF EXISTS gm_insert_public_join ON public.group_members;

CREATE POLICY gm_insert_self_creator_or_public_join
ON public.group_members
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND (
    (
      is_admin = true
      AND EXISTS (
        SELECT 1
        FROM public.groups g
        WHERE g.id = group_members.group_id
          AND g.created_by = (SELECT auth.uid())
      )
    )
    OR
    (
      is_admin = false
      AND EXISTS (
        SELECT 1
        FROM public.groups g
        WHERE g.id = group_members.group_id
          AND g.is_public = true
          AND NOT private.has_block((SELECT auth.uid()), g.created_by)
          AND NOT private.has_block(g.created_by, (SELECT auth.uid()))
      )
    )
  )
);

-- Initplan warning: cache the JWT as a scalar subquery before extracting
-- trusted app_metadata. Do not use user-editable user_metadata for roles.
ALTER POLICY report_logs_insert_moderator ON public.report_logs
WITH CHECK (
  ((SELECT auth.jwt()) -> 'app_metadata' ->> 'role') = 'moderator'
);

ALTER POLICY reports_update_moderator ON public.reports
USING (
  ((SELECT auth.jwt()) -> 'app_metadata' ->> 'role') = 'moderator'
)
WITH CHECK (
  ((SELECT auth.jwt()) -> 'app_metadata' ->> 'role') = 'moderator'
);

NOTIFY pgrst, 'reload schema';
