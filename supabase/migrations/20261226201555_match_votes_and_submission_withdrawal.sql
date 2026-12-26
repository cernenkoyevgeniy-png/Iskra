-- Iskra Sport: aggregate match interest votes and allow authors to withdraw
-- their own match proposals while they are still pending moderation.
-- Individual voters are never exposed to other participants.

CREATE TABLE IF NOT EXISTS public.match_interest_votes (
  match_id uuid NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  vote smallint NOT NULL CHECK (vote IN (-1, 1)),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_interest_votes_pkey PRIMARY KEY (match_id, user_id)
);

CREATE INDEX IF NOT EXISTS match_interest_votes_user_updated_idx
  ON public.match_interest_votes (user_id, updated_at DESC);

ALTER TABLE public.match_interest_votes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.match_interest_votes FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_match_interest_votes(
  p_match_ids uuid[]
)
RETURNS TABLE (
  match_id uuid,
  positive_count integer,
  negative_count integer,
  my_vote smallint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_match_ids uuid[] := COALESCE(p_match_ids, ARRAY[]::uuid[]);
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF cardinality(v_match_ids) > 50 THEN
    RAISE EXCEPTION 'За один запрос можно загрузить не более 50 матчей';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT
    e.id,
    (
      SELECT count(*)::integer
      FROM public.match_interest_votes v
      WHERE v.match_id = e.id AND v.vote = 1
    ),
    (
      SELECT count(*)::integer
      FROM public.match_interest_votes v
      WHERE v.match_id = e.id AND v.vote = -1
    ),
    (
      SELECT v.vote
      FROM public.match_interest_votes v
      WHERE v.match_id = e.id AND v.user_id = me
    )
  FROM public.events e
  WHERE e.id = ANY(v_match_ids)
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now()
    AND NOT EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE (b.blocker_id = me AND b.blocked_id = e.created_by)
         OR (b.blocker_id = e.created_by AND b.blocked_id = me)
    )
  ORDER BY e.starts_at ASC, e.id ASC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_match_interest_votes(
  p_match_ids uuid[]
)
RETURNS TABLE (
  match_id uuid,
  positive_count integer,
  negative_count integer,
  my_vote smallint
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT *
  FROM private.iskra_rpc_list_match_interest_votes(p_match_ids);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_set_match_interest_vote(
  p_match_id uuid,
  p_vote smallint
)
RETURNS TABLE (
  match_id uuid,
  positive_count integer,
  negative_count integer,
  my_vote smallint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_created_by uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;
  IF p_vote IS NOT NULL AND p_vote NOT IN (-1, 1) THEN
    RAISE EXCEPTION 'Допустимы только реакции +1, -1 или снятие реакции';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id IS NOT NULL
      AND c.operator_verified = true
      AND c.publishing_enabled = true
  ) THEN
    RAISE EXCEPTION 'Голосование отключено до назначения взрослого оператора';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(me::text || ':match_vote:' || COALESCE(p_match_id::text, ''), 0)
  );

  SELECT e.created_by
  INTO v_created_by
  FROM public.events e
  WHERE e.id = p_match_id
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
    AND e.starts_at > now()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Матч недоступен для голосования';
  END IF;
  IF v_created_by = me THEN
    RAISE EXCEPTION 'Организатор не может голосовать за собственный матч';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.blocks b
    WHERE (b.blocker_id = me AND b.blocked_id = v_created_by)
       OR (b.blocker_id = v_created_by AND b.blocked_id = me)
  ) THEN
    RAISE EXCEPTION 'Голосование недоступно из-за настроек блокировки';
  END IF;

  IF p_vote IS NULL THEN
    DELETE FROM public.match_interest_votes
    WHERE public.match_interest_votes.match_id = p_match_id
      AND public.match_interest_votes.user_id = me;
  ELSE
    INSERT INTO public.match_interest_votes AS existing_vote (
      match_id, user_id, vote
    )
    VALUES (p_match_id, me, p_vote)
    ON CONFLICT (match_id, user_id)
    DO UPDATE SET
      vote = EXCLUDED.vote,
      updated_at = now()
    WHERE existing_vote.vote IS DISTINCT FROM EXCLUDED.vote;
  END IF;

  RETURN QUERY
  SELECT
    p_match_id,
    (
      SELECT count(*)::integer
      FROM public.match_interest_votes v
      WHERE v.match_id = p_match_id AND v.vote = 1
    ),
    (
      SELECT count(*)::integer
      FROM public.match_interest_votes v
      WHERE v.match_id = p_match_id AND v.vote = -1
    ),
    (
      SELECT v.vote
      FROM public.match_interest_votes v
      WHERE v.match_id = p_match_id AND v.user_id = me
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_match_interest_vote(
  p_match_id uuid,
  p_vote smallint
)
RETURNS TABLE (
  match_id uuid,
  positive_count integer,
  negative_count integer,
  my_vote smallint
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT *
  FROM private.iskra_rpc_set_match_interest_vote(p_match_id, p_vote);
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_cancel_my_match_submission(
  p_match_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_created_by uuid;
  v_status text;
  v_event_type text;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  SELECT e.created_by, e.status, e.event_type
  INTO v_created_by, v_status, v_event_type
  FROM public.events e
  WHERE e.id = p_match_id
  FOR UPDATE;

  IF NOT FOUND OR v_created_by <> me OR v_event_type <> 'match' THEN
    RAISE EXCEPTION 'Заявка не найдена или нет прав на её отзыв';
  END IF;
  IF v_status <> 'pending' THEN
    RAISE EXCEPTION 'Отозвать можно только заявку, которая ещё находится на проверке';
  END IF;

  UPDATE public.events
  SET status = 'cancelled',
      updated_at = now()
  WHERE id = p_match_id
    AND created_by = me
    AND event_type = 'match'
    AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Заявка уже изменилась. Обнови список и попробуй снова';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_my_match_submission(
  p_match_id uuid
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_cancel_my_match_submission(p_match_id);
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_match_interest_votes(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_match_interest_votes(uuid[]) TO authenticated;
REVOKE ALL ON FUNCTION public.list_match_interest_votes(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_match_interest_votes(uuid[]) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_set_match_interest_vote(uuid,smallint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_set_match_interest_vote(uuid,smallint) TO authenticated;
REVOKE ALL ON FUNCTION public.set_match_interest_vote(uuid,smallint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_match_interest_vote(uuid,smallint) TO authenticated;

REVOKE ALL ON FUNCTION private.iskra_rpc_cancel_my_match_submission(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_cancel_my_match_submission(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.cancel_my_match_submission(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_match_submission(uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
