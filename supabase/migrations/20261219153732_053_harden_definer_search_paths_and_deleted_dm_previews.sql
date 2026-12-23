
-- 053: pin all authenticated SECURITY DEFINER RPCs to an empty search_path.
-- Every relation and auth helper in these functions is schema-qualified.
ALTER FUNCTION public.accept_group_invitation(uuid) SET search_path = '';
ALTER FUNCTION public.create_group_invitation(uuid, uuid) SET search_path = '';
ALTER FUNCTION public.create_group(text, text, boolean) SET search_path = '';
ALTER FUNCTION public.decline_group_invitation(uuid) SET search_path = '';
ALTER FUNCTION public.get_match_cards(integer) SET search_path = '';
ALTER FUNCTION public.get_profile_visible(uuid) SET search_path = '';
ALTER FUNCTION public.join_group(uuid) SET search_path = '';
ALTER FUNCTION public.list_conversations() SET search_path = '';
ALTER FUNCTION public.list_my_groups() SET search_path = '';
ALTER FUNCTION public.list_my_invitations() SET search_path = '';
ALTER FUNCTION public.list_my_matches() SET search_path = '';
ALTER FUNCTION public.list_recommended(integer) SET search_path = '';
ALTER FUNCTION public.list_reports(text) SET search_path = '';
ALTER FUNCTION public.record_swipe(uuid, text) SET search_path = '';
ALTER FUNCTION public.search_by_school(text, text, integer) SET search_path = '';
ALTER FUNCTION public.search_profiles(text, text[], integer) SET search_path = '';
ALTER FUNCTION public.search_public_groups(text, integer) SET search_path = '';
ALTER FUNCTION public.update_report_status(uuid, text, text) SET search_path = '';

-- Deleted messages remain in the conversation timeline as a placeholder,
-- and must not contribute to unread counts or blank the conversation preview.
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
        CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END AS other_id,
        last_msg.body AS last_body,
        last_msg.deleted_at AS last_deleted_at,
        last_msg.created_at AS last_at,
        COALESCE(unread.cnt, 0) AS unread,
        ROW_NUMBER() OVER (
          PARTITION BY CASE WHEN dm.sender_id = me THEN dm.recipient_id ELSE dm.sender_id END
          ORDER BY dm.created_at DESC, dm.id DESC
        ) AS rn
      FROM public.direct_messages dm
      JOIN LATERAL (
        SELECT m.body, m.deleted_at, m.created_at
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
