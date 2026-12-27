-- Iskra account enforcement, independent appeals, chat safety triage,
-- first-party error telemetry and a privacy-minimized alert outbox.
-- No message is automatically removed and no account is automatically banned.

BEGIN;

CREATE TABLE IF NOT EXISTS private.account_enforcements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  enforcement_type text NOT NULL CHECK (enforcement_type IN ('suspension', 'ban')),
  reason_code text NOT NULL CHECK (
    reason_code IN ('harassment', 'threats', 'personal_data', 'spam', 'safety', 'other')
  ),
  public_message text NOT NULL CHECK (char_length(btrim(public_message)) BETWEEN 5 AND 240),
  moderator_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  starts_at timestamptz NOT NULL DEFAULT now(),
  ends_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT account_enforcements_period_check CHECK (
    (enforcement_type = 'suspension' AND ends_at IS NOT NULL AND ends_at > starts_at)
    OR (enforcement_type = 'ban' AND ends_at IS NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS account_enforcements_one_open_per_user_idx
  ON private.account_enforcements (target_user_id)
  WHERE target_user_id IS NOT NULL AND revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS account_enforcements_active_lookup_idx
  ON private.account_enforcements (target_user_id, ends_at DESC)
  WHERE revoked_at IS NULL;

CREATE TABLE IF NOT EXISTS private.account_enforcement_appeals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  enforcement_id uuid NOT NULL REFERENCES private.account_enforcements(id) ON DELETE RESTRICT,
  applicant_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  statement text NOT NULL CHECK (char_length(btrim(statement)) BETWEEN 30 AND 2000),
  status text NOT NULL DEFAULT 'submitted'
    CHECK (status IN ('submitted', 'reviewing', 'accepted', 'rejected')),
  reviewer_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  decision_note text CHECK (decision_note IS NULL OR char_length(decision_note) <= 500),
  created_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  CONSTRAINT account_enforcement_appeals_one_per_enforcement UNIQUE (enforcement_id)
);

CREATE INDEX IF NOT EXISTS account_enforcement_appeals_status_created_idx
  ON private.account_enforcement_appeals (status, created_at DESC);

-- This list is managed only by the database owner. An appeal must be decided
-- by a different, explicitly appointed adult reviewer, never the original actor.
CREATE TABLE IF NOT EXISTS private.account_safety_reviewers (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  enabled boolean NOT NULL DEFAULT true,
  appointed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  appointed_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS private.account_enforcement_audit (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  enforcement_id uuid REFERENCES private.account_enforcements(id) ON DELETE SET NULL,
  appeal_id uuid REFERENCES private.account_enforcement_appeals(id) ON DELETE SET NULL,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  action text NOT NULL CHECK (
    action IN ('applied', 'revoked', 'appeal_submitted', 'appeal_accepted', 'appeal_rejected')
  ),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS private.chat_safety_flags (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  message_type text NOT NULL CHECK (message_type IN ('direct', 'group')),
  message_id uuid NOT NULL,
  group_id uuid REFERENCES public.groups(id) ON DELETE SET NULL,
  author_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  category text NOT NULL CHECK (
    category IN ('personal_data_request', 'threat', 'personal_contact', 'external_link', 'secrecy_pressure')
  ),
  severity text NOT NULL CHECK (severity IN ('medium', 'high')),
  status text NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'reviewing', 'resolved', 'ignored')),
  reviewer_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  review_note text CHECK (review_note IS NULL OR char_length(review_note) <= 500),
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chat_safety_flags_message_category_unique UNIQUE (message_type, message_id, category)
);

CREATE INDEX IF NOT EXISTS chat_safety_flags_status_severity_created_idx
  ON private.chat_safety_flags (status, severity, created_at DESC);

CREATE TABLE IF NOT EXISTS private.chat_safety_flag_audit (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  flag_id uuid REFERENCES private.chat_safety_flags(id) ON DELETE SET NULL,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  action text NOT NULL CHECK (action IN ('reviewing', 'resolved', 'ignored', 'message_removed')),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- The outbox contains metadata only. It never contains message text, email,
-- nickname, account IDs or other user content.
CREATE TABLE IF NOT EXISTS private.moderation_alert_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  flag_id uuid NOT NULL UNIQUE REFERENCES private.chat_safety_flags(id) ON DELETE RESTRICT,
  severity text NOT NULL CHECK (severity IN ('high')),
  category text NOT NULL,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'processing', 'delivered', 'failed')),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  claimed_at timestamptz,
  delivered_at timestamptz,
  last_error_code text CHECK (last_error_code IS NULL OR char_length(last_error_code) <= 80),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS moderation_alert_outbox_pending_idx
  ON private.moderation_alert_outbox (created_at)
  WHERE status IN ('pending', 'processing');

-- First-party telemetry deliberately excludes exception messages, stack traces,
-- URLs, request bodies, tokens, user-agent and arbitrary event payloads.
CREATE TABLE IF NOT EXISTS private.client_error_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  category text NOT NULL CHECK (category IN ('render', 'runtime', 'promise')),
  error_name text NOT NULL CHECK (char_length(error_name) BETWEEN 1 AND 80),
  component text NOT NULL CHECK (component IN ('AppErrorBoundary', 'window.error', 'window.unhandledrejection')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS client_error_events_created_idx
  ON private.client_error_events (created_at DESC);
CREATE INDEX IF NOT EXISTS client_error_events_user_created_idx
  ON private.client_error_events (user_id, created_at DESC);

DO $secure$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'account_enforcements',
    'account_enforcement_appeals',
    'account_safety_reviewers',
    'account_enforcement_audit',
    'chat_safety_flags',
    'chat_safety_flag_audit',
    'moderation_alert_outbox',
    'client_error_events'
  ]
  LOOP
    EXECUTE format('ALTER TABLE private.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE format('REVOKE ALL ON TABLE private.%I FROM PUBLIC, anon, authenticated', v_table);
  END LOOP;
END;
$secure$;

COMMENT ON TABLE private.account_enforcements IS
  'Private account restriction history. Active restrictions are enforced by private.is_current_user_active().';
COMMENT ON TABLE private.account_safety_reviewers IS
  'Database-owner-managed allow-list for independent adult appeal reviewers. No client role can modify it.';
COMMENT ON TABLE private.chat_safety_flags IS
  'Private, rules-based chat safety triage metadata. Raw message content is not copied into this table.';
COMMENT ON TABLE private.moderation_alert_outbox IS
  'Metadata-only outbox for high-priority safety alerts; dispatch is inactive until a secret and webhook are configured.';
COMMENT ON TABLE private.client_error_events IS
  'Privacy-minimized first-party error counts. Exception text, stack traces and request payloads are intentionally excluded.';

-- Account enforcement is checked by every existing active-account guard.
-- Existing issued JWTs cannot be retroactively revoked, so every request that
-- relies on RLS or a guarded RPC is denied while an enforcement is active.
-- Validate the signed-in identity/session independently from account
-- enforcement. This is reserved for the narrow restriction-status and appeal
-- paths, which must remain available while ordinary account access is blocked.
CREATE OR REPLACE FUNCTION private.is_current_auth_session_valid()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_session_claim text := NULLIF(auth.jwt() ->> 'session_id', '');
  v_session_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM auth.users u
    WHERE u.id = v_user_id
      AND u.deleted_at IS NULL
      AND (u.banned_until IS NULL OR u.banned_until <= now())
  ) THEN
    RETURN false;
  END IF;

  -- Supabase Auth access tokens always contain session_id. A missing claim
  -- is not a valid authenticated session and must fail closed.
  IF v_session_claim IS NULL THEN
    RETURN false;
  END IF;

  BEGIN
    v_session_id := v_session_claim::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  RETURN EXISTS (
    SELECT 1
    FROM auth.sessions s
    WHERE s.id = v_session_id
      AND s.user_id = v_user_id
      AND (s.not_after IS NULL OR s.not_after > now())
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.is_current_auth_session_valid() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.is_current_user_active()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL OR NOT private.is_current_auth_session_valid() THEN
    RETURN false;
  END IF;

  RETURN NOT EXISTS (
    SELECT 1
    FROM private.account_enforcements e
    WHERE e.target_user_id = v_user_id
      AND e.revoked_at IS NULL
      AND (e.ends_at IS NULL OR e.ends_at > now())
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.is_current_user_active() FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_current_user_active() TO authenticated;

CREATE OR REPLACE FUNCTION private.is_verified_safety_operator()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
    AND EXISTS (
      SELECT 1
      FROM private.event_safety_config c
      WHERE c.singleton = true
        AND c.operator_user_id = auth.uid()
        AND c.operator_verified = true
    );
$function$;

-- Route the legacy user-report queue through the same verified adult operator
-- gate as the newer match, message and account-safety queues.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_reports(p_status text DEFAULT NULL)
RETURNS TABLE (
  id uuid,
  reporter_id uuid,
  reported_id uuid,
  reason text,
  status text,
  created_at timestamptz,
  moderator_id uuid,
  resolved_at timestamptz,
  moderator_note text,
  reporter_nick text,
  reported_nick text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Очередь жалоб доступна только назначенному взрослому оператору';
  END IF;

  IF p_status IS NOT NULL AND p_status NOT IN ('', 'new', 'open', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый фильтр статуса';
  END IF;

  RETURN QUERY
  SELECT
    r.id, r.reporter_id, r.reported_id, r.reason, r.status, r.created_at,
    r.moderator_id, r.resolved_at, r.moderator_note,
    reporter.nickname AS reporter_nick,
    reported.nickname AS reported_nick
  FROM public.reports r
  LEFT JOIN public.profiles reporter ON reporter.id = r.reporter_id
  LEFT JOIN public.profiles reported ON reported.id = r.reported_id
  WHERE (p_status IS NULL OR p_status = '' OR r.status = p_status)
  ORDER BY r.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_update_report_status(
  p_report_id uuid,
  p_new_status text,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_old_status text;
  v_note text := NULLIF(btrim(left(COALESCE(p_note, ''), 1001)), '');
BEGIN
  IF me IS NULL
     OR NOT private.is_current_user_active()
     OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Изменять жалобы может только назначенный взрослый оператор';
  END IF;

  IF p_new_status IS NULL OR p_new_status NOT IN ('new', 'reviewing', 'resolved', 'dismissed') THEN
    RAISE EXCEPTION 'Недопустимый статус';
  END IF;
  IF v_note IS NOT NULL AND length(v_note) > 1000 THEN
    RAISE EXCEPTION 'Заметка не должна превышать 1000 символов';
  END IF;

  SELECT r.status INTO v_old_status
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
      resolved_at = CASE WHEN p_new_status IN ('resolved', 'dismissed') THEN now() ELSE NULL END
  WHERE id = p_report_id;

  INSERT INTO public.report_logs (
    report_id, moderator_id, action, previous_status, new_status, note
  ) VALUES (p_report_id, me, 'status_change', v_old_status, p_new_status, v_note);
END;
$function$;

CREATE OR REPLACE FUNCTION private.is_verified_appeal_reviewer()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
    AND EXISTS (
      SELECT 1
      FROM private.account_safety_reviewers r
      WHERE r.user_id = auth.uid()
        AND r.enabled = true
    );
$function$;

REVOKE ALL ON FUNCTION private.is_verified_safety_operator() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_verified_appeal_reviewer() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_verified_safety_operator() TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_verified_appeal_reviewer() TO authenticated;

CREATE OR REPLACE FUNCTION private.iskra_rpc_search_moderation_accounts(p_query text)
RETURNS TABLE (
  user_id uuid,
  nickname text,
  restriction_type text,
  restriction_ends_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_query text := lower(btrim(COALESCE(p_query, '')));
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Поиск аккаунтов доступен только назначенному взрослому оператору';
  END IF;
  IF char_length(v_query) < 2 OR char_length(v_query) > 40 THEN
    RAISE EXCEPTION 'Введи не менее двух символов никнейма';
  END IF;

  RETURN QUERY
  SELECT p.id, p.nickname, active.enforcement_type, active.ends_at
  FROM public.profiles p
  LEFT JOIN LATERAL (
    SELECT e.enforcement_type, e.ends_at
    FROM private.account_enforcements e
    WHERE e.target_user_id = p.id
      AND e.revoked_at IS NULL
      AND (e.ends_at IS NULL OR e.ends_at > now())
    ORDER BY e.created_at DESC
    LIMIT 1
  ) active ON true
  WHERE lower(p.nickname) LIKE '%' || replace(replace(replace(v_query, E'\\', E'\\\\'), '%', E'\\%'), '_', E'\\_') || '%' ESCAPE E'\\'
    AND p.id <> me
  ORDER BY p.nickname
  LIMIT 20;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_apply_account_enforcement(
  p_target_user_id uuid,
  p_enforcement_type text,
  p_duration_hours integer,
  p_reason_code text,
  p_public_message text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_id uuid;
  v_type text := lower(btrim(COALESCE(p_enforcement_type, '')));
  v_reason text := lower(btrim(COALESCE(p_reason_code, '')));
  v_public_message text := btrim(COALESCE(p_public_message, ''));
  v_ends_at timestamptz;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Ограничение аккаунта может назначить только проверенный взрослый оператор';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = me THEN
    RAISE EXCEPTION 'Нельзя применить ограничение к этому аккаунту';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = p_target_user_id AND u.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'Аккаунт не найден';
  END IF;
  -- Exempt only currently appointed safety staff. A stale legacy
  -- app_metadata.role='moderator' claim is not an active appointment and must
  -- not permanently exempt an ordinary account from server-enforced sanctions.
  IF EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true
      AND c.operator_user_id = p_target_user_id
      AND c.operator_verified = true
  ) OR EXISTS (
    SELECT 1 FROM private.account_safety_reviewers r
    WHERE r.user_id = p_target_user_id AND r.enabled = true
  ) THEN
    RAISE EXCEPTION 'Нельзя применять ограничение к назначенным сотрудникам безопасности';
  END IF;
  IF v_type NOT IN ('suspension', 'ban') THEN
    RAISE EXCEPTION 'Выбери корректный тип ограничения';
  END IF;
  IF v_reason NOT IN ('harassment', 'threats', 'personal_data', 'spam', 'safety', 'other') THEN
    RAISE EXCEPTION 'Выбери корректную причину';
  END IF;
  IF char_length(v_public_message) NOT BETWEEN 5 AND 240
     OR v_public_message ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com)'
     OR v_public_message ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Публичное объяснение слишком длинное или содержит ссылки/телефоны';
  END IF;
  IF v_type = 'suspension' THEN
    IF p_duration_hours IS NULL OR p_duration_hours NOT BETWEEN 1 AND 720 THEN
      RAISE EXCEPTION 'Срок временного ограничения должен быть от 1 до 720 часов';
    END IF;
    v_ends_at := now() + make_interval(hours => p_duration_hours);
  ELSE
    IF p_duration_hours IS NOT NULL THEN
      RAISE EXCEPTION 'Для постоянной блокировки срок не задаётся';
    END IF;
    v_ends_at := NULL;
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_target_user_id::text || ':account_enforcement', 0)
  );

  UPDATE private.account_enforcements e
  SET revoked_at = now()
  WHERE e.target_user_id = p_target_user_id
    AND e.revoked_at IS NULL;

  INSERT INTO private.account_enforcements (
    target_user_id, enforcement_type, reason_code, public_message,
    moderator_id, ends_at
  )
  VALUES (
    p_target_user_id, v_type, v_reason, v_public_message,
    me, v_ends_at
  )
  RETURNING id INTO v_id;

  INSERT INTO private.account_enforcement_audit (
    enforcement_id, actor_id, action, note
  ) VALUES (v_id, me, 'applied', v_reason);

  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_revoke_account_enforcement(
  p_enforcement_id uuid,
  p_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_user_id uuid;
  v_note text := btrim(COALESCE(p_note, ''));
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Снять ограничение может только назначенный взрослый оператор';
  END IF;
  IF char_length(v_note) NOT BETWEEN 5 AND 500 THEN
    RAISE EXCEPTION 'Укажи основание снятия ограничения';
  END IF;

  UPDATE private.account_enforcements e
  SET revoked_at = now()
  WHERE e.id = p_enforcement_id
    AND e.revoked_at IS NULL
  RETURNING e.target_user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Активное ограничение не найдено';
  END IF;

  INSERT INTO private.account_enforcement_audit (
    enforcement_id, actor_id, action, note
  ) VALUES (p_enforcement_id, me, 'revoked', v_note);
END;
$function$;

-- This RPC remains accessible to a restricted account so the user can see the
-- active restriction and submit an appeal without regaining ordinary app access.
CREATE OR REPLACE FUNCTION private.iskra_rpc_get_my_account_enforcement_status()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_enforcement record;
  v_appeal record;
BEGIN
  IF me IS NULL OR NOT private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Сессия недействительна или пользователь не авторизован';
  END IF;

  SELECT e.id, e.enforcement_type, e.public_message, e.ends_at, e.created_at
    INTO v_enforcement
  FROM private.account_enforcements e
  WHERE e.target_user_id = me
    AND e.revoked_at IS NULL
    AND (e.ends_at IS NULL OR e.ends_at > now())
  ORDER BY e.created_at DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('active', false);
  END IF;

  SELECT a.id, a.status, a.statement, a.decision_note, a.created_at, a.reviewed_at
    INTO v_appeal
  FROM private.account_enforcement_appeals a
  WHERE a.enforcement_id = v_enforcement.id
    AND a.applicant_id = me
  ORDER BY a.created_at DESC
  LIMIT 1;

  RETURN jsonb_build_object(
    'active', true,
    'enforcement_id', v_enforcement.id,
    'enforcement_type', v_enforcement.enforcement_type,
    'public_message', v_enforcement.public_message,
    'ends_at', v_enforcement.ends_at,
    'created_at', v_enforcement.created_at,
    'appeal', CASE WHEN v_appeal.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_appeal.id,
      'status', v_appeal.status,
      'statement', v_appeal.statement,
      'decision_note', v_appeal.decision_note,
      'created_at', v_appeal.created_at,
      'reviewed_at', v_appeal.reviewed_at
    ) END
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_create_account_enforcement_appeal(
  p_enforcement_id uuid,
  p_statement text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_statement text := btrim(COALESCE(p_statement, ''));
  v_appeal_id uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Сессия недействительна или пользователь не авторизован';
  END IF;
  IF char_length(v_statement) NOT BETWEEN 30 AND 2000 THEN
    RAISE EXCEPTION 'Объяснение должно содержать от 30 до 2000 символов';
  END IF;
  IF v_statement ~* '(https?://|www[.]|t[.]me|telegram|instagram|vk[.]com)'
     OR v_statement ~ '([+]?[0-9]([[:space:]()-]*[0-9]){8,})' THEN
    RAISE EXCEPTION 'Не добавляй ссылки или личные контакты в апелляцию';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_enforcement_id::text || ':account_appeal', 0)
  );

  IF NOT EXISTS (
    SELECT 1
    FROM private.account_enforcements e
    WHERE e.id = p_enforcement_id
      AND e.target_user_id = me
      AND e.revoked_at IS NULL
      AND (e.ends_at IS NULL OR e.ends_at > now())
  ) THEN
    RAISE EXCEPTION 'Активное ограничение для апелляции не найдено';
  END IF;

  INSERT INTO private.account_enforcement_appeals (enforcement_id, applicant_id, statement)
  VALUES (p_enforcement_id, me, v_statement)
  ON CONFLICT (enforcement_id) DO NOTHING
  RETURNING id INTO v_appeal_id;

  IF v_appeal_id IS NULL THEN
    RAISE EXCEPTION 'Апелляция по этому ограничению уже отправлена';
  END IF;

  INSERT INTO private.account_enforcement_audit (
    enforcement_id, appeal_id, actor_id, action
  ) VALUES (p_enforcement_id, v_appeal_id, me, 'appeal_submitted');

  RETURN v_appeal_id;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_account_enforcement_appeals()
RETURNS TABLE (
  appeal_id uuid,
  enforcement_type text,
  public_message text,
  appeal_status text,
  statement text,
  decision_note text,
  created_at timestamptz,
  reviewed_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
BEGIN
  IF me IS NULL OR NOT private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Сессия недействительна или пользователь не авторизован';
  END IF;

  RETURN QUERY
  SELECT a.id, e.enforcement_type, e.public_message, a.status,
         a.statement, a.decision_note, a.created_at, a.reviewed_at
  FROM private.account_enforcement_appeals a
  JOIN private.account_enforcements e ON e.id = a.enforcement_id
  WHERE a.applicant_id = me
  ORDER BY a.created_at DESC
  LIMIT 20;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_account_enforcement_appeals()
RETURNS TABLE (
  appeal_id uuid,
  enforcement_id uuid,
  applicant_id uuid,
  applicant_nickname text,
  enforcement_type text,
  public_message text,
  original_moderator_id uuid,
  statement text,
  appeal_status text,
  decision_note text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT private.is_current_user_active()
     OR NOT (private.is_verified_safety_operator() OR private.is_verified_appeal_reviewer()) THEN
    RAISE EXCEPTION 'Очередь апелляций доступна только назначенным взрослым сотрудникам безопасности';
  END IF;

  RETURN QUERY
  SELECT a.id, e.id, a.applicant_id, p.nickname,
         e.enforcement_type, e.public_message, e.moderator_id,
         a.statement, a.status, a.decision_note, a.created_at
  FROM private.account_enforcement_appeals a
  JOIN private.account_enforcements e ON e.id = a.enforcement_id
  LEFT JOIN public.profiles p ON p.id = a.applicant_id
  WHERE a.status IN ('submitted', 'reviewing')
  ORDER BY a.created_at ASC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_account_enforcement_appeal(
  p_appeal_id uuid,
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
  v_decision text := lower(btrim(COALESCE(p_decision, '')));
  v_note text := btrim(COALESCE(p_note, ''));
  v_enforcement_id uuid;
  v_original_moderator uuid;
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() OR NOT private.is_verified_appeal_reviewer() THEN
    RAISE EXCEPTION 'Апелляцию может рассматривать только отдельно назначенный взрослый рецензент';
  END IF;
  IF v_decision NOT IN ('accepted', 'rejected') THEN
    RAISE EXCEPTION 'Недопустимое решение по апелляции';
  END IF;
  IF char_length(v_note) NOT BETWEEN 5 AND 500 THEN
    RAISE EXCEPTION 'Укажи обоснование решения';
  END IF;

  SELECT a.enforcement_id, e.moderator_id
    INTO v_enforcement_id, v_original_moderator
  FROM private.account_enforcement_appeals a
  JOIN private.account_enforcements e ON e.id = a.enforcement_id
  WHERE a.id = p_appeal_id
    AND a.status IN ('submitted', 'reviewing')
  FOR UPDATE OF a;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Открытая апелляция не найдена';
  END IF;
  IF v_original_moderator = me THEN
    RAISE EXCEPTION 'Нельзя рассматривать собственное решение';
  END IF;

  UPDATE private.account_enforcement_appeals
  SET status = v_decision,
      reviewer_id = me,
      decision_note = v_note,
      reviewed_at = now()
  WHERE id = p_appeal_id;

  IF v_decision = 'accepted' THEN
    UPDATE private.account_enforcements
    SET revoked_at = now()
    WHERE id = v_enforcement_id
      AND revoked_at IS NULL;

    INSERT INTO private.account_enforcement_audit (
      enforcement_id, appeal_id, actor_id, action, note
    ) VALUES (v_enforcement_id, p_appeal_id, me, 'appeal_accepted', v_note);
  ELSE
    INSERT INTO private.account_enforcement_audit (
      enforcement_id, appeal_id, actor_id, action, note
    ) VALUES (v_enforcement_id, p_appeal_id, me, 'appeal_rejected', v_note);
  END IF;
END;
$function$;

-- Rules-based triage. This is intentionally a signal generator, not a verdict:
-- all flags enter a human-review queue and do not automatically remove content.
CREATE OR REPLACE FUNCTION private.iskra_classify_chat_content(p_body text)
RETURNS TABLE (category text, severity text)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $function$
  WITH body AS (
    SELECT lower(COALESCE(p_body, '')) AS value
  ),
  signals(category, severity, matched) AS (
    SELECT 'personal_data_request', 'high',
      value ~ '(где ты жив|где живешь|домашн[[:alpha:]]* адрес|скинь номер|номер телефона|код из смс|код подтверждения|пароль|паспорт|точн[[:alpha:]]* адрес|геолокаци[яи])'
    FROM body
    UNION ALL
    SELECT 'threat', 'high',
      value ~ '(убью|изобью|найду тебя|расправлюсь с тобой|порежу|пристрелю|угрожаю тебе)'
    FROM body
    UNION ALL
    SELECT 'secrecy_pressure', 'high',
      value ~ '(не говори родител|не рассказывай родител|никому не говори|держи это в секрете|удалим переписку|не показывай это взросл)'
    FROM body
    UNION ALL
    SELECT 'personal_contact', 'medium',
      value ~ '([a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}|[+]?[0-9]([[:space:]().-]*[0-9]){8,})'
    FROM body
    UNION ALL
    SELECT 'external_link', 'medium',
      value ~ '(https?://|www[.]|t[.]me/|telegram[.]me/|vk[.]com/|instagram[.]com/)'
    FROM body
  )
  SELECT signals.category, signals.severity
  FROM signals
  WHERE signals.matched;
$function$;

-- The classifier is an internal trigger helper, not a client-callable RPC.
REVOKE ALL ON FUNCTION private.iskra_classify_chat_content(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.iskra_rpc_triage_new_chat_message()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_payload jsonb := to_jsonb(NEW);
  v_message_type text;
  v_message_id uuid;
  v_group_id uuid;
  v_author_id uuid;
  v_body text;
  v_flag record;
  v_flag_id uuid;
BEGIN
  v_message_id := NULLIF(v_payload ->> 'id', '')::uuid;
  v_author_id := NULLIF(v_payload ->> 'sender_id', '')::uuid;
  v_group_id := NULLIF(v_payload ->> 'group_id', '')::uuid;
  v_body := COALESCE(v_payload ->> 'body', '');
  v_message_type := CASE WHEN TG_TABLE_NAME = 'direct_messages' THEN 'direct' ELSE 'group' END;

  IF v_message_id IS NULL OR v_author_id IS NULL OR btrim(v_body) = '' THEN
    RETURN NEW;
  END IF;
  IF v_message_type = 'group' AND COALESCE(v_payload ->> 'message_type', 'user') <> 'user' THEN
    RETURN NEW;
  END IF;

  FOR v_flag IN
    SELECT c.category, c.severity
    FROM private.iskra_classify_chat_content(v_body) c
  LOOP
    v_flag_id := NULL;
    INSERT INTO private.chat_safety_flags (
      message_type, message_id, group_id, author_id, category, severity
    )
    VALUES (
      v_message_type, v_message_id, v_group_id, v_author_id,
      v_flag.category, v_flag.severity
    )
    ON CONFLICT (message_type, message_id, category) DO NOTHING
    RETURNING id INTO v_flag_id;

    IF v_flag_id IS NOT NULL AND v_flag.severity = 'high' THEN
      INSERT INTO private.moderation_alert_outbox (flag_id, severity, category)
      VALUES (v_flag_id, 'high', v_flag.category)
      ON CONFLICT (flag_id) DO NOTHING;
    END IF;
  END LOOP;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS direct_messages_chat_safety_triage ON public.direct_messages;
CREATE TRIGGER direct_messages_chat_safety_triage
AFTER INSERT ON public.direct_messages
FOR EACH ROW EXECUTE FUNCTION private.iskra_rpc_triage_new_chat_message();

DROP TRIGGER IF EXISTS group_messages_chat_safety_triage ON public.group_messages;
CREATE TRIGGER group_messages_chat_safety_triage
AFTER INSERT ON public.group_messages
FOR EACH ROW EXECUTE FUNCTION private.iskra_rpc_triage_new_chat_message();

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_chat_safety_flags(p_status text DEFAULT 'new')
RETURNS TABLE (
  flag_id uuid,
  message_type text,
  message_id uuid,
  group_id uuid,
  author_id uuid,
  author_nickname text,
  message_body text,
  category text,
  severity text,
  flag_status text,
  created_at timestamptz,
  review_note text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Очередь автоматических сигналов доступна только назначенному взрослому оператору';
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('new', 'reviewing', 'resolved', 'ignored') THEN
    RAISE EXCEPTION 'Недопустимый статус фильтра';
  END IF;

  RETURN QUERY
  SELECT f.id, f.message_type, f.message_id, f.group_id, f.author_id,
         p.nickname,
         CASE
           WHEN f.message_type = 'direct' THEN (
             SELECT dm.body FROM public.direct_messages dm WHERE dm.id = f.message_id
           )
           ELSE (
             SELECT gm.body FROM public.group_messages gm WHERE gm.id = f.message_id
           )
         END,
         f.category, f.severity, f.status, f.created_at, f.review_note
  FROM private.chat_safety_flags f
  LEFT JOIN public.profiles p ON p.id = f.author_id
  WHERE p_status IS NULL OR f.status = p_status
  ORDER BY
    CASE f.severity WHEN 'high' THEN 0 ELSE 1 END,
    f.created_at DESC
  LIMIT 200;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_review_chat_safety_flag(
  p_flag_id uuid,
  p_new_status text,
  p_note text,
  p_remove_message boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_type text;
  v_message_id uuid;
  v_current_status text;
  v_note text := btrim(COALESCE(p_note, ''));
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Сигнал может обработать только назначенный взрослый оператор';
  END IF;
  IF p_new_status IS NULL OR p_new_status NOT IN ('reviewing', 'resolved', 'ignored') THEN
    RAISE EXCEPTION 'Недопустимый статус сигнала';
  END IF;
  IF char_length(v_note) < 5 OR char_length(v_note) > 500 THEN
    RAISE EXCEPTION 'Укажи краткое обоснование';
  END IF;
  IF p_remove_message AND p_new_status <> 'resolved' THEN
    RAISE EXCEPTION 'Удалить сообщение можно только при решении о нарушении';
  END IF;

  SELECT f.message_type, f.message_id, f.status
  INTO v_type, v_message_id, v_current_status
  FROM private.chat_safety_flags f
  WHERE f.id = p_flag_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Сигнал не найден';
  END IF;
  IF v_current_status IN ('resolved', 'ignored') THEN
    RAISE EXCEPTION 'Закрытый сигнал нельзя обработать повторно';
  END IF;

  IF p_remove_message THEN
    IF v_type = 'direct' THEN
      DELETE FROM public.direct_messages WHERE id = v_message_id;
    ELSE
      DELETE FROM public.group_messages WHERE id = v_message_id;
    END IF;
  END IF;

  UPDATE private.chat_safety_flags
  SET status = p_new_status,
      reviewer_id = me,
      review_note = v_note,
      reviewed_at = now()
  WHERE id = p_flag_id;

  INSERT INTO private.chat_safety_flag_audit (flag_id, actor_id, action, note)
  VALUES (
    p_flag_id, me,
    CASE WHEN p_remove_message THEN 'message_removed' ELSE p_new_status END,
    v_note
  );
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_report_client_error(
  p_category text,
  p_error_name text,
  p_component text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_category text := lower(btrim(left(COALESCE(p_category, ''), 40)));
  v_component text := btrim(left(COALESCE(p_component, ''), 80));
  -- Bound the input before regex processing so direct RPC callers cannot
  -- submit arbitrarily large strings for repeated sanitization.
  v_error_name text := left(
    NULLIF(regexp_replace(left(COALESCE(p_error_name, 'Error'), 120), '[^A-Za-z0-9_. -]', '', 'g'), ''),
    80
  );
  v_count integer;
BEGIN
  IF me IS NULL OR NOT private.is_current_auth_session_valid() THEN
    RAISE EXCEPTION 'Сессия недействительна или пользователь не авторизован';
  END IF;
  IF v_category NOT IN ('render', 'runtime', 'promise') THEN
    RAISE EXCEPTION 'Недопустимая категория события';
  END IF;
  IF v_component NOT IN ('AppErrorBoundary', 'window.error', 'window.unhandledrejection') THEN
    RAISE EXCEPTION 'Недопустимый источник события';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(me::text || ':client_error_events', 0)
  );

  SELECT count(*)::integer INTO v_count
  FROM private.client_error_events e
  WHERE e.user_id = me
    AND e.created_at >= now() - interval '1 hour';

  IF v_count >= 20 THEN
    RETURN;
  END IF;

  INSERT INTO private.client_error_events (user_id, category, error_name, component)
  VALUES (me, v_category, COALESCE(v_error_name, 'Error'), v_component);
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_client_error_summary()
RETURNS TABLE (
  category text,
  component text,
  error_name text,
  event_count bigint,
  last_seen timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Сводка ошибок доступна только назначенному взрослому оператору';
  END IF;

  RETURN QUERY
  SELECT e.category, e.component, e.error_name, count(*)::bigint, max(e.created_at)
  FROM private.client_error_events e
  WHERE e.created_at >= now() - interval '24 hours'
  GROUP BY e.category, e.component, e.error_name
  ORDER BY count(*) DESC, max(e.created_at) DESC
  LIMIT 50;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_list_moderation_alert_summary()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_pending bigint;
  v_processing bigint;
  v_failed bigint;
  v_delivered bigint;
BEGIN
  IF NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Сводка оповещений доступна только назначенному взрослому оператору';
  END IF;

  SELECT count(*) FILTER (WHERE status = 'pending'),
         count(*) FILTER (WHERE status = 'processing'),
         count(*) FILTER (WHERE status = 'failed'),
         count(*) FILTER (WHERE status = 'delivered')
  INTO v_pending, v_processing, v_failed, v_delivered
  FROM private.moderation_alert_outbox
  WHERE created_at >= now() - interval '7 days';

  RETURN jsonb_build_object(
    'pending', COALESCE(v_pending, 0),
    'processing', COALESCE(v_processing, 0),
    'failed', COALESCE(v_failed, 0),
    'delivered', COALESCE(v_delivered, 0),
    'configuration_state', 'requires_webhook_secrets_and_schedule'
  );
END;
$function$;

-- The service-role-only dispatcher claims a bounded batch. Edge Function code
-- sends metadata-only signed webhooks and then marks each item delivered/failed.
CREATE OR REPLACE FUNCTION private.iskra_rpc_dispatch_moderation_alerts(p_limit integer DEFAULT 20)
RETURNS TABLE (
  alert_id uuid,
  severity text,
  category text,
  occurred_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;

  -- A worker may crash before it can call mark_failed. Expire stale
  -- processing rows at the retry limit here so crashes cannot cause
  -- unbounded retries.
  UPDATE private.moderation_alert_outbox o
  SET status = 'failed',
      last_error_code = 'retry_limit_reached',
      claimed_at = NULL
  WHERE o.attempts >= 10
    AND (
      o.status = 'pending'
      OR (o.status = 'processing' AND o.claimed_at < now() - interval '10 minutes')
    );

  RETURN QUERY
  WITH claimed AS (
    SELECT o.id
    FROM private.moderation_alert_outbox o
    WHERE (o.status = 'pending' OR
       (o.status = 'processing' AND o.claimed_at < now() - interval '10 minutes'))
      AND o.attempts < 10
    ORDER BY o.created_at
    FOR UPDATE SKIP LOCKED
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50)
  )
  UPDATE private.moderation_alert_outbox o
  SET status = 'processing',
      claimed_at = now(),
      attempts = o.attempts + 1
  FROM claimed
  WHERE o.id = claimed.id
  RETURNING o.id, o.severity, o.category, o.created_at;
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_moderation_alert_delivered(p_alert_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;
  UPDATE private.moderation_alert_outbox
  SET status = 'delivered', delivered_at = now(), last_error_code = NULL
  WHERE id = p_alert_id AND status = 'processing';
END;
$function$;

CREATE OR REPLACE FUNCTION private.iskra_rpc_mark_moderation_alert_failed(
  p_alert_id uuid,
  p_error_code text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_error_code text := left(regexp_replace(COALESCE(p_error_code, 'delivery_failed'), '[^A-Za-z0-9_.-]', '', 'g'), 80);
BEGIN
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'service_role' THEN
    RAISE EXCEPTION 'Service role required';
  END IF;
  UPDATE private.moderation_alert_outbox
  SET status = CASE WHEN attempts >= 10 THEN 'failed' ELSE 'pending' END,
      last_error_code = COALESCE(NULLIF(v_error_code, ''), 'delivery_failed'),
      claimed_at = NULL
  WHERE id = p_alert_id AND status = 'processing';
END;
$function$;

-- Explicitly revoke default PUBLIC execution from every private function.
DO $grants$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS signature, p.proname
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'private'
      AND p.proname IN (
        'iskra_rpc_search_moderation_accounts',
        'iskra_rpc_apply_account_enforcement',
        'iskra_rpc_revoke_account_enforcement',
        'iskra_rpc_get_my_account_enforcement_status',
        'iskra_rpc_create_account_enforcement_appeal',
        'iskra_rpc_list_my_account_enforcement_appeals',
        'iskra_rpc_list_account_enforcement_appeals',
        'iskra_rpc_review_account_enforcement_appeal',
        'iskra_rpc_list_chat_safety_flags',
        'iskra_rpc_review_chat_safety_flag',
        'iskra_rpc_report_client_error',
        'iskra_rpc_list_client_error_summary',
        'iskra_rpc_list_moderation_alert_summary',
        'iskra_rpc_dispatch_moderation_alerts',
        'iskra_rpc_mark_moderation_alert_delivered',
        'iskra_rpc_mark_moderation_alert_failed',
        'iskra_rpc_triage_new_chat_message'
      )
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', r.signature);
    IF r.proname NOT IN (
      'iskra_rpc_dispatch_moderation_alerts',
      'iskra_rpc_mark_moderation_alert_delivered',
      'iskra_rpc_mark_moderation_alert_failed',
      'iskra_rpc_triage_new_chat_message'
    ) THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.signature);
    END IF;
  END LOOP;
END;
$grants$;

-- SECURITY INVOKER public RPC wrappers. Privilege checks live in the private
-- SECURITY DEFINER implementations.
CREATE OR REPLACE FUNCTION public.search_moderation_accounts(p_query text)
RETURNS TABLE (user_id uuid, nickname text, restriction_type text, restriction_ends_at timestamptz)
LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT * FROM private.iskra_rpc_search_moderation_accounts(p_query); $function$;

CREATE OR REPLACE FUNCTION public.apply_account_enforcement(
  p_target_user_id uuid, p_enforcement_type text, p_duration_hours integer,
  p_reason_code text, p_public_message text
)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$
  SELECT private.iskra_rpc_apply_account_enforcement(
    p_target_user_id, p_enforcement_type, p_duration_hours, p_reason_code, p_public_message
  );
$function$;

CREATE OR REPLACE FUNCTION public.revoke_account_enforcement(p_enforcement_id uuid, p_note text)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_revoke_account_enforcement(p_enforcement_id, p_note); $function$;

CREATE OR REPLACE FUNCTION public.get_my_account_enforcement_status()
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_get_my_account_enforcement_status(); $function$;

CREATE OR REPLACE FUNCTION public.create_account_enforcement_appeal(p_enforcement_id uuid, p_statement text)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_create_account_enforcement_appeal(p_enforcement_id, p_statement); $function$;

CREATE OR REPLACE FUNCTION public.list_my_account_enforcement_appeals()
RETURNS TABLE (
  appeal_id uuid, enforcement_type text, public_message text, appeal_status text,
  statement text, decision_note text, created_at timestamptz, reviewed_at timestamptz
)
LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT * FROM private.iskra_rpc_list_my_account_enforcement_appeals(); $function$;

CREATE OR REPLACE FUNCTION public.list_account_enforcement_appeals()
RETURNS TABLE (
  appeal_id uuid, enforcement_id uuid, applicant_id uuid, applicant_nickname text,
  enforcement_type text, public_message text, original_moderator_id uuid,
  statement text, appeal_status text, decision_note text, created_at timestamptz
)
LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT * FROM private.iskra_rpc_list_account_enforcement_appeals(); $function$;

CREATE OR REPLACE FUNCTION public.review_account_enforcement_appeal(
  p_appeal_id uuid, p_decision text, p_note text
)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_review_account_enforcement_appeal(p_appeal_id, p_decision, p_note); $function$;

CREATE OR REPLACE FUNCTION public.list_chat_safety_flags(p_status text DEFAULT 'new')
RETURNS TABLE (
  flag_id uuid, message_type text, message_id uuid, group_id uuid, author_id uuid,
  author_nickname text, message_body text, category text, severity text,
  flag_status text, created_at timestamptz, review_note text
)
LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT * FROM private.iskra_rpc_list_chat_safety_flags(p_status); $function$;

CREATE OR REPLACE FUNCTION public.review_chat_safety_flag(
  p_flag_id uuid, p_new_status text, p_note text, p_remove_message boolean DEFAULT false
)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$
  SELECT private.iskra_rpc_review_chat_safety_flag(p_flag_id, p_new_status, p_note, p_remove_message);
$function$;

CREATE OR REPLACE FUNCTION public.report_client_error(
  p_category text, p_error_name text, p_component text
)
RETURNS void LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$
  SELECT private.iskra_rpc_report_client_error(p_category, p_error_name, p_component);
$function$;

CREATE OR REPLACE FUNCTION public.list_client_error_summary()
RETURNS TABLE (category text, component text, error_name text, event_count bigint, last_seen timestamptz)
LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT * FROM private.iskra_rpc_list_client_error_summary(); $function$;

CREATE OR REPLACE FUNCTION public.list_moderation_alert_summary()
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_list_moderation_alert_summary(); $function$;

CREATE OR REPLACE FUNCTION public.dispatch_moderation_alerts(p_limit integer DEFAULT 20)
RETURNS TABLE (alert_id uuid, severity text, category text, occurred_at timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $function$ SELECT * FROM private.iskra_rpc_dispatch_moderation_alerts(p_limit); $function$;

CREATE OR REPLACE FUNCTION public.mark_moderation_alert_delivered(p_alert_id uuid)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_mark_moderation_alert_delivered(p_alert_id); $function$;

CREATE OR REPLACE FUNCTION public.mark_moderation_alert_failed(p_alert_id uuid, p_error_code text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $function$ SELECT private.iskra_rpc_mark_moderation_alert_failed(p_alert_id, p_error_code); $function$;

-- Public wrappers receive exact role-specific execution grants.
DO $wrapper_grants$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS signature
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN (
        'search_moderation_accounts',
        'apply_account_enforcement',
        'revoke_account_enforcement',
        'get_my_account_enforcement_status',
        'create_account_enforcement_appeal',
        'list_my_account_enforcement_appeals',
        'list_account_enforcement_appeals',
        'review_account_enforcement_appeal',
        'list_chat_safety_flags',
        'review_chat_safety_flag',
        'report_client_error',
        'list_client_error_summary',
        'list_moderation_alert_summary',
        'dispatch_moderation_alerts',
        'mark_moderation_alert_delivered',
        'mark_moderation_alert_failed'
      )
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', r.signature);
  END LOOP;
END;
$wrapper_grants$;

GRANT EXECUTE ON FUNCTION public.search_moderation_accounts(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.apply_account_enforcement(uuid, text, integer, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_account_enforcement(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_account_enforcement_status() TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_account_enforcement_appeal(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_my_account_enforcement_appeals() TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_account_enforcement_appeals() TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_account_enforcement_appeal(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_chat_safety_flags(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_chat_safety_flag(uuid, text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.report_client_error(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_client_error_summary() TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_moderation_alert_summary() TO authenticated;

GRANT EXECUTE ON FUNCTION public.dispatch_moderation_alerts(integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.mark_moderation_alert_delivered(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.mark_moderation_alert_failed(uuid, text) TO service_role;

-- Include high-priority automated chat signals in the existing moderator badge.
CREATE OR REPLACE FUNCTION private.iskra_rpc_count_new_reports()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_reports bigint := 0;
  v_comment_reports bigint := 0;
  v_match_reports bigint := 0;
  v_message_reports bigint := 0;
  v_chat_flags bigint := 0;
BEGIN
  IF NOT private.is_current_user_active() OR NOT private.is_verified_safety_operator() THEN
    RAISE EXCEPTION 'Счётчик жалоб доступен только назначенному взрослому оператору';
  END IF;

  SELECT count(*) INTO v_user_reports
  FROM public.reports r
  WHERE r.status IN ('new', 'open');

  SELECT count(*) INTO v_comment_reports
  FROM public.match_comment_reports r
  WHERE r.status = 'new';

  SELECT count(*) INTO v_match_reports
  FROM public.match_reports r
  WHERE r.status = 'new';

  SELECT count(*) INTO v_message_reports
  FROM public.message_reports r
  WHERE r.status IN ('new', 'reviewing');

  SELECT count(*) INTO v_chat_flags
  FROM private.chat_safety_flags f
  WHERE f.status = 'new' AND f.severity = 'high';

  RETURN v_user_reports + v_comment_reports + v_match_reports + v_message_reports + v_chat_flags;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_count_new_reports() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_count_new_reports() TO authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;
