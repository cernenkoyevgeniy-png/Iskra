-- Iskra 051 — optimize row-level security policy evaluation.
-- Wrap auth.uid()/auth.jwt() in scalar subqueries so Postgres can evaluate
-- request claims once per statement rather than once per candidate row.
-- Consolidate equivalent permissive policies without changing their OR logic.

ALTER POLICY profiles_select_visible ON public.profiles
USING (
  id = (SELECT auth.uid())
  OR (
    hidden_from_search = false
    AND NOT private.has_block(id, (SELECT auth.uid()))
    AND NOT private.has_block((SELECT auth.uid()), id)
  )
);

ALTER POLICY profiles_update_own ON public.profiles
USING (id = (SELECT auth.uid()))
WITH CHECK (id = (SELECT auth.uid()));

ALTER POLICY blocks_select_own ON public.blocks
USING (blocker_id = (SELECT auth.uid()));

ALTER POLICY blocks_delete_own ON public.blocks
USING (blocker_id = (SELECT auth.uid()));

ALTER POLICY gmr_select_own ON public.group_message_reads
USING (user_id = (SELECT auth.uid()));

ALTER POLICY msw_select_own ON public.match_swipes
USING (swiper_id = (SELECT auth.uid()));

ALTER POLICY matches_select_participant ON public.matches
USING (
  user_a = (SELECT auth.uid())
  OR user_b = (SELECT auth.uid())
);

ALTER POLICY reports_select_own ON public.reports
USING (
  reporter_id = (SELECT auth.uid())
  OR (SELECT auth.jwt() -> 'app_metadata' ->> 'role') = 'moderator'
);

ALTER POLICY rlog_select_moderator ON public.report_logs
USING (
  (SELECT auth.jwt() -> 'app_metadata' ->> 'role') = 'moderator'
);

ALTER POLICY dm_insert_own ON public.direct_messages
WITH CHECK (
  sender_id = (SELECT auth.uid())
  AND NOT private.has_block(recipient_id, (SELECT auth.uid()))
  AND NOT private.has_block((SELECT auth.uid()), recipient_id)
  AND (
    private.get_dm_privacy(recipient_id) = 'all'
    OR (
      private.get_dm_privacy(recipient_id) = 'matches'
      AND private.has_match((SELECT auth.uid()), recipient_id)
    )
    OR (
      private.get_dm_privacy(recipient_id) = 'none'
      AND private.has_prior_dm(recipient_id, (SELECT auth.uid()))
    )
  )
);

ALTER POLICY dm_select_participants ON public.direct_messages
USING (
  (
    sender_id = (SELECT auth.uid())
    OR recipient_id = (SELECT auth.uid())
  )
  AND NOT private.has_block(
    CASE
      WHEN sender_id = (SELECT auth.uid()) THEN recipient_id
      ELSE sender_id
    END,
    (SELECT auth.uid())
  )
  AND NOT private.has_block(
    (SELECT auth.uid()),
    CASE
      WHEN sender_id = (SELECT auth.uid()) THEN recipient_id
      ELSE sender_id
    END
  )
);

-- The old policies were permissive, so their effective behavior was OR.
-- One combined policy preserves the same sender-or-recipient row scope.
DROP POLICY IF EXISTS dm_update_recipient ON public.direct_messages;
DROP POLICY IF EXISTS dm_update_sender ON public.direct_messages;
CREATE POLICY dm_update_participant
ON public.direct_messages
FOR UPDATE
TO authenticated
USING (
  sender_id = (SELECT auth.uid())
  OR recipient_id = (SELECT auth.uid())
)
WITH CHECK (
  sender_id = (SELECT auth.uid())
  OR recipient_id = (SELECT auth.uid())
);

-- The old group SELECT policies were also permissive OR conditions.
-- Preserve creator access, public group discovery, and member access.
DROP POLICY IF EXISTS groups_select_creator ON public.groups;
DROP POLICY IF EXISTS groups_select_member ON public.groups;
DROP POLICY IF EXISTS groups_select_public ON public.groups;
CREATE POLICY groups_select_visible
ON public.groups
FOR SELECT
TO authenticated
USING (
  created_by = (SELECT auth.uid())
  OR is_public = true
  OR private.is_group_member(groups.id)
);

NOTIFY pgrst, 'reload schema';
