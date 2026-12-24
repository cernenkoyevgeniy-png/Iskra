-- Durable retry queue for rejected match-comment images.
-- A rejected image is detached from its comment immediately, but Storage removal
-- happens through the Storage API and can fail independently. Keep its path until
-- the assigned, verified adult operator confirms successful cleanup.

CREATE TABLE IF NOT EXISTS private.iskra_rejected_match_image_cleanup (
  image_path text PRIMARY KEY,
  comment_id uuid,
  requested_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  requested_at timestamptz NOT NULL DEFAULT now(),
  cleaned_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  cleaned_at timestamptz
);

CREATE INDEX IF NOT EXISTS iskra_rejected_match_image_cleanup_pending_idx
  ON private.iskra_rejected_match_image_cleanup (requested_at ASC)
  WHERE cleaned_at IS NULL;

ALTER TABLE private.iskra_rejected_match_image_cleanup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.iskra_rejected_match_image_cleanup FROM PUBLIC, anon, authenticated;

-- Preserve the existing adult-only Storage cleanup rules and add rejected-image
-- cleanup even after a comment is deleted (unlike the comment-linked log table).
CREATE OR REPLACE FUNCTION private.iskra_match_media_can_delete(p_name text)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND private.is_current_user_active()
    AND (
      (
        split_part(COALESCE(p_name, ''), '/', 1) = auth.uid()::text
        AND NOT EXISTS (
          SELECT 1 FROM public.events e WHERE e.image_path = p_name
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.match_comments mc WHERE mc.image_path = p_name
        )
      )
      OR (
        COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
        AND EXISTS (
          SELECT 1
          FROM private.event_safety_config c
          WHERE c.singleton = true
            AND c.operator_user_id = auth.uid()
            AND c.operator_verified = true
        )
        AND (
          EXISTS (
            SELECT 1
            FROM public.match_comment_image_moderation_logs l
            WHERE l.image_path = p_name
              AND l.decision = 'rejected'
          )
          OR EXISTS (
            SELECT 1
            FROM public.match_comment_reports r
            JOIN public.match_comment_report_logs l ON l.report_id = r.id
            WHERE r.comment_image_path = p_name
              AND r.status = 'resolved'
              AND l.action = 'comment_removed'
          )
          OR EXISTS (
            SELECT 1
            FROM private.iskra_rejected_match_image_cleanup q
            WHERE q.image_path = p_name
              AND q.cleaned_at IS NULL
          )
        )
      )
    );
$function$;

-- Replace the final photo-review RPC: maintain the active assigned-adult gate,
-- preserve the moderation audit, and persist the rejected file path atomically
-- before detaching it from the comment. No publishing_enabled check: safety
-- review and cleanup must continue while new publishing is paused.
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

  IF p_decision = 'rejected' THEN
    INSERT INTO private.iskra_rejected_match_image_cleanup (
      image_path, comment_id, requested_by
    )
    VALUES (v_image_path, p_comment_id, me)
    ON CONFLICT (image_path) DO NOTHING;
  END IF;

  UPDATE public.match_comments
  SET image_status = p_decision,
      image_reviewed_by = me,
      image_reviewed_at = now(),
      image_moderator_note = v_note,
      image_path = CASE WHEN p_decision = 'rejected' THEN NULL ELSE image_path END
  WHERE id = p_comment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_rejected_match_image_cleanup()
RETURNS TABLE (
  image_path text,
  comment_id uuid,
  requested_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1
       FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Очередь очистки доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT q.image_path, q.comment_id, q.requested_at
  FROM private.iskra_rejected_match_image_cleanup q
  WHERE q.cleaned_at IS NULL
  ORDER BY q.requested_at ASC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_rejected_match_image_cleanup()
RETURNS TABLE (
  image_path text,
  comment_id uuid,
  requested_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_rejected_match_image_cleanup();
$wrapper$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_rejected_match_image_cleaned(
  p_image_path text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1
       FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Отметить очистку может только назначенный взрослый оператор';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'match-media'
      AND o.name = p_image_path
  ) THEN
    RAISE EXCEPTION 'Файл всё ещё присутствует в Storage; очистка не подтверждена';
  END IF;

  UPDATE private.iskra_rejected_match_image_cleanup q
  SET cleaned_by = me,
      cleaned_at = now()
  WHERE q.image_path = p_image_path
    AND q.cleaned_at IS NULL;

  IF NOT FOUND AND NOT EXISTS (
    SELECT 1
    FROM private.iskra_rejected_match_image_cleanup q
    WHERE q.image_path = p_image_path
      AND q.cleaned_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Файл не найден в очереди очистки';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_rejected_match_image_cleaned(
  p_image_path text
)
RETURNS void
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT private.iskra_rpc_mark_rejected_match_image_cleaned(p_image_path);
$wrapper$;

-- Existing pending-photo moderation also rejects inactive accounts. It remains
-- available during a publishing pause so the safety queue can be drained.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_pending_match_comment_images()
RETURNS TABLE (
  comment_id uuid,
  match_id uuid,
  match_title text,
  author_nickname text,
  body text,
  image_path text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для активных модераторов';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = me
      AND c.operator_verified = true
  ) THEN
    RAISE EXCEPTION 'Очередь фото доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT mc.id, e.id, e.title, p.nickname, mc.body, mc.image_path, mc.created_at
  FROM public.match_comments mc
  JOIN public.events e ON e.id = mc.event_id
  JOIN public.profiles p ON p.id = mc.author_id
  WHERE mc.image_status = 'pending'
    AND mc.image_path IS NOT NULL
    AND e.event_type = 'match'
    AND e.status = 'approved'
    AND e.city = 'Москва'
  ORDER BY mc.created_at ASC
  LIMIT 50;
END;
$function$;

-- Harden the older report-image cleanup acknowledgement as well: the client
-- cannot mark a report photo clean merely by calling the RPC. The object must
-- actually be absent from the private Storage bucket.
CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_match_comment_report_image_cleaned(
  p_report_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_image_path text;
  v_cleaned_at timestamptz;
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator'
     OR NOT EXISTS (
       SELECT 1 FROM private.event_safety_config c
       WHERE c.singleton = true
         AND c.operator_user_id = me
         AND c.operator_verified = true
     ) THEN
    RAISE EXCEPTION 'Очистка фото доступна только назначенному взрослому оператору';
  END IF;

  SELECT r.comment_image_path, r.comment_image_cleaned_at
    INTO v_image_path, v_cleaned_at
  FROM public.match_comment_reports r
  WHERE r.id = p_report_id
    AND r.comment_image_path IS NOT NULL
    AND r.status = 'resolved'
    AND EXISTS (
      SELECT 1 FROM public.match_comment_report_logs l
      WHERE l.report_id = r.id
        AND l.action = 'comment_removed'
    )
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Нет подтверждённой очистки фото для этой жалобы';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM storage.objects o
    WHERE o.bucket_id = 'match-media'
      AND o.name = v_image_path
  ) THEN
    RAISE EXCEPTION 'Файл всё ещё присутствует в Storage; очистка не подтверждена';
  END IF;

  IF v_cleaned_at IS NOT NULL THEN
    RETURN;
  END IF;

  UPDATE public.match_comment_reports
  SET comment_image_cleaned_at = now()
  WHERE id = p_report_id;

  INSERT INTO public.match_comment_report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (
    p_report_id, me, 'comment_image_cleaned', 'resolved', 'resolved',
    'Фото удалено из закрытого хранилища через Storage API'
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_match_media_can_delete(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_match_media_can_delete(text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.iskra_rpc_review_match_comment_image(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_review_match_comment_image(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION private.iskra_rpc_list_rejected_match_image_cleanup() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_rejected_match_image_cleanup() TO authenticated;
REVOKE ALL ON FUNCTION public.list_rejected_match_image_cleanup() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_rejected_match_image_cleanup() TO authenticated;
REVOKE ALL ON FUNCTION private.iskra_rpc_mark_rejected_match_image_cleaned(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_mark_rejected_match_image_cleaned(text) TO authenticated;
REVOKE ALL ON FUNCTION public.mark_rejected_match_image_cleaned(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_rejected_match_image_cleaned(text) TO authenticated;

NOTIFY pgrst, 'reload schema';
