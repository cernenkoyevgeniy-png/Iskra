-- Iskra: reliable group exit/events and own-avatar uploads.
-- Scope: isolated test Supabase project only.

-- System messages are displayed as neutral chat events and cannot be inserted
-- directly by browser clients.
ALTER TABLE public.group_messages
  ADD COLUMN IF NOT EXISTS message_type text NOT NULL DEFAULT 'user';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.group_messages'::regclass
      AND conname = 'group_messages_message_type_check'
  ) THEN
    ALTER TABLE public.group_messages
      ADD CONSTRAINT group_messages_message_type_check
      CHECK (message_type IN ('user', 'system'));
  END IF;
END;
$$;

GRANT SELECT (message_type) ON public.group_messages TO authenticated;
REVOKE INSERT (message_type) ON public.group_messages FROM authenticated;
REVOKE UPDATE (message_type) ON public.group_messages FROM authenticated;

-- System events are created only by a database trigger. Do not charge them
-- against the user's ordinary message rate limit.
CREATE OR REPLACE FUNCTION private.enforce_user_activity_rate_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid;
  v_action text := TG_ARGV[0];
  v_limit integer;
  v_window interval;
  v_count integer;
  v_uid uuid := auth.uid();
BEGIN
  IF v_action = 'group_message' AND NEW.message_type = 'system' THEN
    RETURN NEW;
  END IF;

  IF v_action = 'direct_message' OR v_action = 'group_message' THEN
    v_user_id := NEW.sender_id;
  ELSIF v_action = 'report' THEN
    v_user_id := NEW.reporter_id;
  ELSIF v_action = 'group_create' THEN
    v_user_id := NEW.created_by;
  ELSIF v_action = 'group_invitation' THEN
    v_user_id := NEW.inviter_id;
  ELSIF v_action = 'group_join' THEN
    v_user_id := NEW.user_id;
  ELSIF v_action = 'match_swipe' THEN
    v_user_id := NEW.swiper_id;
  ELSE
    RAISE EXCEPTION 'Unknown rate-limit action';
  END IF;

  IF v_user_id IS NULL OR v_uid IS NULL OR v_user_id <> v_uid THEN
    RAISE EXCEPTION 'Invalid activity actor';
  END IF;

  IF v_action = 'direct_message' THEN
    v_limit := 12;
    v_window := interval '1 minute';
  ELSIF v_action = 'group_message' THEN
    v_limit := 20;
    v_window := interval '1 minute';
  ELSIF v_action = 'report' THEN
    v_limit := 5;
    v_window := interval '1 hour';
  ELSIF v_action = 'group_create' THEN
    v_limit := 5;
    v_window := interval '1 hour';
  ELSIF v_action = 'group_invitation' THEN
    v_limit := 20;
    v_window := interval '1 hour';
  ELSIF v_action = 'group_join' THEN
    v_limit := 10;
    v_window := interval '1 minute';
  ELSE
    v_limit := 60;
    v_window := interval '1 minute';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_user_id::text || ':' || v_action, 0));

  SELECT count(*)::integer INTO v_count
  FROM private.user_activity_rate_limits
  WHERE user_id = v_user_id
    AND action = v_action
    AND created_at >= now() - v_window;

  IF v_count >= v_limit THEN
    RAISE EXCEPTION 'Слишком много действий. Попробуйте позже.'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO private.user_activity_rate_limits (user_id, action)
  VALUES (v_user_id, v_action);

  DELETE FROM private.user_activity_rate_limits
  WHERE user_id = v_user_id
    AND action = v_action
    AND created_at < now() - interval '24 hours';

  RETURN NEW;
END;
$function$;

-- Record a visible system message whenever an administrator removes another
-- member. Self-leave and group/account cascades do not generate a kick event.
CREATE OR REPLACE FUNCTION private.log_group_member_removal()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_nickname text;
  v_removed_nickname text;
BEGIN
  IF v_actor IS NULL
     OR v_actor = OLD.user_id
     OR NOT EXISTS (
       SELECT 1
       FROM public.groups g
       JOIN public.group_members gm ON gm.group_id = g.id
       WHERE g.id = OLD.group_id
         AND gm.user_id = v_actor
         AND gm.is_admin = true
     )
  THEN
    RETURN OLD;
  END IF;

  SELECT p.nickname INTO v_actor_nickname
  FROM public.profiles p
  WHERE p.id = v_actor;

  SELECT p.nickname INTO v_removed_nickname
  FROM public.profiles p
  WHERE p.id = OLD.user_id;

  INSERT INTO public.group_messages (group_id, sender_id, body, message_type)
  VALUES (
    OLD.group_id,
    v_actor,
    format(
      'Администратор %s исключил %s из группы.',
      COALESCE(NULLIF(btrim(v_actor_nickname), ''), 'Участник'),
      COALESCE(NULLIF(btrim(v_removed_nickname), ''), 'участника')
    ),
    'system'
  );

  RETURN OLD;
END;
$function$;

REVOKE ALL ON FUNCTION private.log_group_member_removal()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS zz_log_group_member_removal ON public.group_members;
CREATE TRIGGER zz_log_group_member_removal
AFTER DELETE ON public.group_members
FOR EACH ROW
EXECUTE FUNCTION private.log_group_member_removal();

-- Atomic leave operation: validates membership, removes the caller and transfers
-- the group's creator reference to the surviving administrator/member.
CREATE OR REPLACE FUNCTION public.leave_group(p_group_id uuid)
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

REVOKE ALL ON FUNCTION public.leave_group(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.leave_group(uuid) TO authenticated;

-- The bucket itself already enforces JPEG-only uploads and the 2 MB limit.
-- Keep RLS ownership/path checks, but do not depend on optional Storage metadata
-- fields being present at INSERT/UPSERT time.
DROP POLICY IF EXISTS avatars_insert_own ON storage.objects;
CREATE POLICY avatars_insert_own
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND private.is_current_user_active()
);

DROP POLICY IF EXISTS avatars_update_own ON storage.objects;
CREATE POLICY avatars_update_own
ON storage.objects
FOR UPDATE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND private.is_current_user_active()
)
WITH CHECK (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND private.is_current_user_active()
);

NOTIFY pgrst, 'reload schema';
