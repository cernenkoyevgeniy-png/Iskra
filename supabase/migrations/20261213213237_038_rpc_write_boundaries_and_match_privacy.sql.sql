-- Restrict mutation of workflow-owned records to their SECURITY DEFINER RPCs.
-- This migration is for the isolated Iskra test project first; production stays untouched.

-- Group membership is created only by create_group, join_group and
-- accept_group_invitation. The client may still remove members and promote
-- another member through narrowly-scoped DELETE/UPDATE permissions.
REVOKE INSERT ON TABLE public.group_members FROM authenticated;
REVOKE INSERT (group_id, user_id, is_admin, joined_at)
  ON TABLE public.group_members FROM authenticated;
DROP POLICY IF EXISTS gm_insert_self_public ON public.group_members;

-- Invitations must be immutable to clients. Accept/decline and creation happen
-- through server-side RPCs, which validate the current user and invitation.
REVOKE INSERT, UPDATE, DELETE ON TABLE public.group_invitations FROM authenticated;
REVOKE INSERT (id, group_id, inviter_id, invitee_id, status, created_at, responded_at)
  ON TABLE public.group_invitations FROM authenticated;
REVOKE UPDATE (id, group_id, inviter_id, invitee_id, status, created_at, responded_at)
  ON TABLE public.group_invitations FROM authenticated;
DROP POLICY IF EXISTS gi_insert_admin ON public.group_invitations;
DROP POLICY IF EXISTS gi_update_invited ON public.group_invitations;

-- Group creation is atomic: insert group + initial admin membership in one RPC.
-- The client does not need direct INSERT or UPDATE on groups.
REVOKE INSERT, UPDATE ON TABLE public.groups FROM authenticated;
REVOKE INSERT (id, name, avatar_url, description, created_by, created_at, is_public)
  ON TABLE public.groups FROM authenticated;
REVOKE UPDATE (id, name, avatar_url, description, created_by, created_at, is_public)
  ON TABLE public.groups FROM authenticated;
DROP POLICY IF EXISTS groups_insert_own ON public.groups;
DROP POLICY IF EXISTS groups_update_admin ON public.groups;

-- DMs use one-way soft deletion (body='', deleted_at set). Hard DELETE would
-- bypass the deletion marker and remove the message from both participants.
REVOKE DELETE ON TABLE public.direct_messages FROM authenticated;
DROP POLICY IF EXISTS dm_delete_sender ON public.direct_messages;

-- All swipes must pass through record_swipe, which validates blocks and profile
-- visibility before changing a swipe or creating a match.
REVOKE INSERT, UPDATE, DELETE ON TABLE public.match_swipes FROM authenticated;
REVOKE INSERT (swiper_id, target_id, action, created_at)
  ON TABLE public.match_swipes FROM authenticated;
REVOKE UPDATE (swiper_id, target_id, action, created_at)
  ON TABLE public.match_swipes FROM authenticated;
DROP POLICY IF EXISTS msw_insert_own ON public.match_swipes;
DROP POLICY IF EXISTS msw_update_own ON public.match_swipes;

-- Reports may be created by users, but moderation fields are server-owned.
-- The client can set only reporter, target and reason; status/decision metadata
-- retain database defaults and are changed only by update_report_status.
REVOKE INSERT, UPDATE, DELETE ON TABLE public.reports FROM authenticated;
REVOKE INSERT (id, reporter_id, reported_id, reason, status, created_at, moderator_id, resolved_at, moderator_note)
  ON TABLE public.reports FROM authenticated;
REVOKE UPDATE (status, moderator_id, resolved_at, moderator_note)
  ON TABLE public.reports FROM authenticated;
GRANT INSERT (reporter_id, reported_id, reason)
  ON TABLE public.reports TO authenticated;
DROP POLICY IF EXISTS reports_update_moderator ON public.reports;
ALTER POLICY reports_insert_own ON public.reports
  WITH CHECK (reporter_id = (select auth.uid()) AND reported_id <> (select auth.uid()));

-- Audit log writes are performed by the privileged moderation RPC only.
REVOKE INSERT, UPDATE, DELETE ON TABLE public.report_logs FROM authenticated;
DROP POLICY IF EXISTS rlog_insert_moderator ON public.report_logs;

-- SECURITY DEFINER RPC closes the last client-side bypass around Match privacy.
CREATE OR REPLACE FUNCTION public.record_swipe(p_target_id uuid, p_action text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $function$
DECLARE
  me uuid := auth.uid();
  recip_action text;
  new_match_id uuid;
  a uuid;
  b uuid;
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF p_target_id IS NULL OR me = p_target_id THEN
    RAISE EXCEPTION 'Недопустимый пользователь';
  END IF;

  IF p_action IS NULL OR p_action NOT IN ('like', 'skip') THEN
    RAISE EXCEPTION 'Недопустимое действие';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = p_target_id
      AND p.hidden_from_search = false
      AND p.hidden_from_match = false
  ) THEN
    RAISE EXCEPTION 'Профиль больше недоступен для поиска';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = p_target_id)
       OR (b.blocker_id = p_target_id AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Нельзя взаимодействовать с заблокированным пользователем';
  END IF;

  INSERT INTO public.match_swipes (swiper_id, target_id, action)
  VALUES (me, p_target_id, p_action)
  ON CONFLICT (swiper_id, target_id) DO UPDATE
    SET action = excluded.action, created_at = now();

  IF p_action <> 'like' THEN
    RETURN jsonb_build_object('matched', false, 'match_id', null);
  END IF;

  SELECT ms.action INTO recip_action
  FROM public.match_swipes ms
  WHERE ms.swiper_id = p_target_id AND ms.target_id = me;

  IF recip_action = 'like' THEN
    IF me < p_target_id THEN
      a := me;
      b := p_target_id;
    ELSE
      a := p_target_id;
      b := me;
    END IF;

    INSERT INTO public.matches (user_a, user_b)
    VALUES (a, b)
    ON CONFLICT (user_a, user_b) DO NOTHING
    RETURNING id INTO new_match_id;

    IF new_match_id IS NULL THEN
      SELECT m.id INTO new_match_id
      FROM public.matches m
      WHERE m.user_a = a AND m.user_b = b;
    END IF;

    RETURN jsonb_build_object('matched', true, 'match_id', new_match_id);
  END IF;

  RETURN jsonb_build_object('matched', false, 'match_id', null);
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.record_swipe(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_swipe(uuid, text) TO authenticated;
