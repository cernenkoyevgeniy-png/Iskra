-- Existing user-uploaded photos must remain reviewable when publication is paused.
-- Pausing publishing blocks new uploads, not safety review of pending content.
-- Only the active, DB-assigned, verified adult moderator operator can decide.

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_match_comment_image(
  p_comment_id uuid,
  p_decision text,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_image_path text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;
  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Недопустимое решение';
  END IF;
  IF char_length(COALESCE(v_note, '')) > 500 THEN
    RAISE EXCEPTION 'Комментарий слишком длинный';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Модерация фото доступна только назначенному взрослому оператору';
  END IF;

  SELECT mc.image_path
    INTO v_image_path
  FROM public.match_comments mc
  WHERE mc.id = p_comment_id
    AND mc.image_status = 'pending'
  FOR UPDATE;
  IF NOT FOUND OR v_image_path IS NULL THEN
    RAISE EXCEPTION 'Фото не найдено или уже рассмотрено';
  END IF;

  INSERT INTO public.match_comment_image_moderation_logs (
    comment_id, moderator_id, decision, note, image_path
  )
  VALUES (p_comment_id, me, p_decision, v_note, v_image_path);

  UPDATE public.match_comments
  SET image_status = p_decision,
      image_reviewed_by = me,
      image_reviewed_at = now(),
      image_moderator_note = v_note,
      image_path = CASE WHEN p_decision = 'rejected' THEN NULL ELSE image_path END
  WHERE id = p_comment_id;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_review_match_comment_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_match_comment_image(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.review_match_comment_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_match_comment_image(uuid,text,text) TO authenticated;

NOTIFY pgrst, 'reload schema';
