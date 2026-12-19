-- 054: resolve the conversation peer before looking up the latest message.
-- This is important for incoming messages (where dm.recipient_id is me).
CREATE OR REPLACE FUNCTION public.list_conversations()
RETURNS TABLE(
  other_user_id uuid,
  other_nickname text,
  other_avatar text,
  last_body text,
  last_at timestamptz,
  unread bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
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
    ranked.other_id,
    p.nickname,
    p.avatar_url,
    CASE
      WHEN ranked.last_deleted_at IS NOT NULL THEN 'Сообщение удалено'
      ELSE COALESCE(ranked.last_body, '')
    END AS last_body,
    ranked.last_at,
    ranked.unread
  FROM (
    SELECT sub.*
    FROM (
      SELECT
        peer.other_id,
        last_msg.body AS last_body,
        last_msg.deleted_at AS last_deleted_at,
        last_msg.created_at AS last_at,
        COALESCE(unread.cnt, 0) AS unread,
        ROW_NUMBER() OVER (
          PARTITION BY peer.other_id
          ORDER BY dm.created_at DESC, dm.id DESC
        ) AS rn
      FROM public.direct_messages dm
      CROSS JOIN LATERAL (
        SELECT CASE
          WHEN dm.sender_id = me THEN dm.recipient_id
          ELSE dm.sender_id
        END AS other_id
      ) peer
      JOIN LATERAL (
        SELECT m.body, m.deleted_at, m.created_at
        FROM public.direct_messages m
        WHERE (m.sender_id = me AND m.recipient_id = peer.other_id)
           OR (m.sender_id = peer.other_id AND m.recipient_id = me)
        ORDER BY m.created_at DESC, m.id DESC
        LIMIT 1
      ) last_msg ON true
      LEFT JOIN LATERAL (
        SELECT count(*)::bigint AS cnt
        FROM public.direct_messages u
        WHERE u.recipient_id = me
          AND u.sender_id = peer.other_id
          AND u.read_at IS NULL
          AND u.deleted_at IS NULL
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
$function$;
