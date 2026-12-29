-- Keep groups owned by an active member.
-- A group creator must leave through leave_group(), which transfers ownership
-- before removing the creator's membership. Direct DELETE must not bypass it.

-- Repair legacy groups whose created_by no longer belongs to the group.
DO $$
DECLARE
  orphan record;
BEGIN
  FOR orphan IN
    SELECT
      g.id AS group_id,
      COALESCE(
        (
          SELECT gm.user_id
          FROM public.group_members gm
          WHERE gm.group_id = g.id
            AND gm.is_admin = true
          ORDER BY gm.joined_at ASC, gm.user_id ASC
          LIMIT 1
        ),
        (
          SELECT gm.user_id
          FROM public.group_members gm
          WHERE gm.group_id = g.id
          ORDER BY gm.joined_at ASC, gm.user_id ASC
          LIMIT 1
        )
      ) AS successor_id
    FROM public.groups g
    WHERE NOT EXISTS (
      SELECT 1
      FROM public.group_members gm
      WHERE gm.group_id = g.id
        AND gm.user_id = g.created_by
    )
    FOR UPDATE
  LOOP
    IF orphan.successor_id IS NULL THEN
      -- A group without members is not recoverable and should not remain visible.
      DELETE FROM public.groups
      WHERE id = orphan.group_id;
    ELSE
      UPDATE public.group_members
      SET is_admin = true
      WHERE group_id = orphan.group_id
        AND user_id = orphan.successor_id
        AND is_admin = false;

      UPDATE public.groups
      SET created_by = orphan.successor_id
      WHERE id = orphan.group_id;
    END IF;
  END LOOP;
END;
$$;

-- Do not allow direct member deletion to remove the current creator.
-- The SECURITY DEFINER leave_group implementation is the only supported
-- creator-exit path; it promotes a successor and changes created_by atomically.
DROP POLICY IF EXISTS gm_delete_self_or_admin ON public.group_members;

CREATE POLICY gm_delete_self_or_admin
  ON public.group_members
  FOR DELETE
  TO authenticated
  USING (
    (
      group_members.user_id = (SELECT auth.uid())
      OR private.is_group_admin(group_members.group_id)
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.groups g
      WHERE g.id = group_members.group_id
        AND g.created_by = group_members.user_id
    )
  );

NOTIFY pgrst, 'reload schema';
