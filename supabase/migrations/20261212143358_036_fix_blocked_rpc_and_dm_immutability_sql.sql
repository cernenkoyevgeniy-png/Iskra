-- Fix symmetric block enforcement in privileged RPCs and make sent DMs immutable.
-- Apply to isolated staging first; do not apply to production without separate approval.

CREATE OR REPLACE FUNCTION public.list_conversations()
RETURNS TABLE (
  other_user_id uuid,
  other_nickname text,
  other_avatar text,
  last_body text,
  last_at timestamptz,
  unread bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT
    ranked.other_id,
    p.nickname,
    p.avatar_url,
    ranked.last_body,
    ranked.last_at,
    ranked.unread
  FROM (
    SELECT sub.*
    FROM (
      SELECT
        CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END AS other_id,
        last_msg.body AS last_body,
        last_msg.created_at AS last_at,
        COALESCE(unread.cnt, 0) AS unread,
        ROW_NUMBER() OVER (
          PARTITION BY CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END
          ORDER BY dm.created_at DESC, dm.id DESC
        ) AS rn
      FROM public.direct_messages dm
      JOIN LATERAL (
        SELECT m.body, m.created_at
        FROM public.direct_messages m
        WHERE (m.sender_id = me AND m.recipient_id = dm.recipient_id)
           OR (m.sender_id = dm.recipient_id AND m.recipient_id = me)
        ORDER BY m.created_at DESC, m.id DESC
        LIMIT 1
      ) last_msg ON true
      LEFT JOIN LATERAL (
        SELECT count(*)::bigint AS cnt
        FROM public.direct_messages u
        WHERE u.recipient_id = me
          AND u.sender_id = CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END
          AND u.read_at IS NULL
      ) unread ON true
      WHERE dm.sender_id = me OR dm.recipient_id = me
    ) sub
    WHERE sub.rn = 1
  ) ranked
  JOIN public.profiles p ON p.id = ranked.other_id
  WHERE NOT EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = ranked.other_id)
       OR (b.blocker_id = ranked.other_id AND b.blocked_id = me)
  )
  ORDER BY ranked.last_at DESC;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.list_conversations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_conversations() TO authenticated;

CREATE OR REPLACE FUNCTION public.list_my_matches()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  me uuid := auth.uid();
  me_interests text[];
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT p.interests INTO me_interests
  FROM public.profiles p
  WHERE p.id = me;

  IF me_interests IS NULL THEN
    me_interests := '{}'::text[];
  END IF;

  RETURN (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'match_id', m.id,
          'matched_at', m.created_at,
          'id', p.id,
          'nickname', p.nickname,
          'avatar_url', p.avatar_url,
          'bio', p.bio,
          'interests', p.interests,
          'common_interests',
            (SELECT count(*) FROM unnest(me_interests) AS i WHERE i = ANY(p.interests))
        )
        ORDER BY m.created_at DESC
      ),
      '[]'::jsonb
    )
    FROM public.matches m
    JOIN public.profiles p
      ON p.id = CASE WHEN m.user_a = me THEN m.user_b ELSE m.user_a END
    WHERE (m.user_a = me OR m.user_b = me)
      AND NOT EXISTS (
        SELECT 1
        FROM public.blocks b
        WHERE (b.blocker_id = me AND b.blocked_id = p.id)
           OR (b.blocker_id = p.id AND b.blocked_id = me)
      )
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.list_my_matches() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_matches() TO authenticated;

CREATE OR REPLACE FUNCTION public.enforce_dm_update_rules()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.recipient_id IS DISTINCT FROM OLD.recipient_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Нельзя изменять участников или дату сообщения';
  END IF;

  IF me = OLD.recipient_id THEN
    IF NEW.body IS DISTINCT FROM OLD.body
       OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
      RAISE EXCEPTION 'Получатель может только отмечать сообщение прочитанным';
    END IF;

    IF OLD.read_at IS NOT NULL AND NEW.read_at IS DISTINCT FROM OLD.read_at THEN
      RAISE EXCEPTION 'Нельзя сбрасывать или изменять отметку прочтения';
    END IF;
  ELSIF me = OLD.sender_id THEN
    IF NEW.read_at IS DISTINCT FROM OLD.read_at THEN
      RAISE EXCEPTION 'Отправитель не может менять отметку прочтения';
    END IF;

    IF OLD.deleted_at IS NOT NULL THEN
      IF NEW.body IS DISTINCT FROM OLD.body
         OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
        RAISE EXCEPTION 'Удалённое сообщение нельзя изменить или восстановить';
      END IF;
    ELSIF NEW.body IS DISTINCT FROM OLD.body
       OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
      IF NEW.deleted_at IS NULL OR NEW.body IS DISTINCT FROM '' THEN
        RAISE EXCEPTION 'Отправитель может только один раз удалить сообщение';
      END IF;
    END IF;
  ELSE
    RAISE EXCEPTION 'Нет доступа к сообщению';
  END IF;

  RETURN NEW;
END;
$$;

-- Trigger functions are invoked by the trigger, not exposed as callable RPCs.
REVOKE EXECUTE ON FUNCTION public.enforce_dm_update_rules() FROM PUBLIC, anon, authenticated;
