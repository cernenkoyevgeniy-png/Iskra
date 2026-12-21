-- Iskra: remove unnecessary client table privileges and make moderation audit append-only.
-- Scope: isolated test Supabase project and remediation branch only.

-- RLS does not protect TRUNCATE. These capabilities are not required by the client.
REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
  ON ALL TABLES IN SCHEMA public
  FROM authenticated;

-- Remove column-level REFERENCES grants as well as table-level grants.
DO $$
DECLARE
  item record;
BEGIN
  FOR item IN
    SELECT table_schema, table_name, column_name
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND grantee = 'authenticated'
      AND privilege_type = 'REFERENCES'
  LOOP
    EXECUTE format(
      'REVOKE REFERENCES (%I) ON TABLE %I.%I FROM authenticated',
      item.column_name,
      item.table_schema,
      item.table_name
    );
  END LOOP;
END;
$$;

-- Clients may create reports and read their own reports, but may not directly
-- mutate moderation decisions or append arbitrary audit-log entries.
DO $$
DECLARE
  item record;
BEGIN
  FOR item IN
    SELECT column_name
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND table_name = 'reports'
      AND grantee = 'authenticated'
      AND privilege_type = 'UPDATE'
  LOOP
    EXECUTE format(
      'REVOKE UPDATE (%I) ON TABLE public.reports FROM authenticated',
      item.column_name
    );
  END LOOP;

  FOR item IN
    SELECT column_name
    FROM information_schema.column_privileges
    WHERE table_schema = 'public'
      AND table_name = 'report_logs'
      AND grantee = 'authenticated'
      AND privilege_type = 'INSERT'
  LOOP
    EXECUTE format(
      'REVOKE INSERT (%I) ON TABLE public.report_logs FROM authenticated',
      item.column_name
    );
  END LOOP;
END;
$$;

-- Privileged implementation: performs the status transition and audit insert
-- atomically. It checks a trusted app_metadata claim, not user_metadata.
CREATE OR REPLACE FUNCTION private.iskra_rpc_update_report_status(
  p_report_id uuid,
  p_new_status text,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
    FROM public.reports AS r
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
$$;

REVOKE ALL ON FUNCTION private.iskra_rpc_update_report_status(uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_update_report_status(uuid, text, text)
  TO authenticated;

-- Keep the public API as SECURITY INVOKER; the narrow private function handles
-- the protected write after checking moderator authorization.
CREATE OR REPLACE FUNCTION public.update_report_status(
  p_report_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  PERFORM private.iskra_rpc_update_report_status(
    p_report_id,
    p_new_status,
    p_note
  );
END;
$$;

REVOKE ALL ON FUNCTION public.update_report_status(uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_report_status(uuid, text, text)
  TO authenticated;
