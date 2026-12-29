/*
# Iskra 035 — harden moderator status transitions

- Lock the report row while applying a decision.
- Clear resolved_at when a report is reopened or returned to review.
- Bound moderator notes.
- Use an empty search_path and fully qualified objects in the SECURITY DEFINER RPC.
*/

CREATE OR REPLACE FUNCTION public.update_report_status(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_old_status text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF me IS NULL THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  IF COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') <> 'moderator' THEN
    RAISE EXCEPTION 'Доступ только для модераторов';
  END IF;

  IF p_new_status IS NULL OR p_new_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус';
  END IF;

  IF v_note IS NOT NULL AND length(v_note) > 1000 THEN
    RAISE EXCEPTION 'Заметка не должна превышать 1000 символов';
  END IF;

  SELECT r.status
  INTO v_old_status
  FROM public.reports r
  WHERE r.id = p_report_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Жалоба не найдена';
  END IF;

  UPDATE public.reports
  SET status = p_new_status,
      moderator_id = me,
      moderator_note = v_note,
      resolved_at = CASE
        WHEN p_new_status IN ('resolved', 'dismissed') THEN now()
        ELSE NULL
      END
  WHERE id = p_report_id;

  INSERT INTO public.report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  )
  VALUES (
    p_report_id, me, 'status_change', v_old_status, p_new_status, v_note
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.update_report_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_report_status(uuid, text, text) TO authenticated;
