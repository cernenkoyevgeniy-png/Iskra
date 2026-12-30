-- ISKRA: owner-controlled safety staff appointments and strict role separation.
-- Adult identity, age, consent and availability must be verified offline by the
-- project owner before this owner-only function is called. No identity documents
-- or sensitive verification material are stored in the database.
-- Public event publishing intentionally remains disabled after appointment.

BEGIN;

CREATE TABLE IF NOT EXISTS private.safety_staff_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  staff_role text NOT NULL CHECK (staff_role IN ('operator', 'appeal_reviewer')),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  previous_app_role text,
  verification_note text NOT NULL
    CHECK (char_length(btrim(verification_note)) BETWEEN 20 AND 500),
  appointed_by_db_role text NOT NULL,
  appointed_at timestamptz NOT NULL DEFAULT now(),
  is_active boolean NOT NULL DEFAULT true,
  revoked_by_db_role text,
  revoked_at timestamptz,
  revocation_note text CHECK (revocation_note IS NULL OR char_length(revocation_note) <= 500),
  CONSTRAINT safety_staff_assignment_revocation_state_check CHECK (
    (is_active AND revoked_at IS NULL AND revoked_by_db_role IS NULL)
    OR (NOT is_active AND revoked_at IS NOT NULL AND revoked_by_db_role IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS safety_staff_one_active_user_per_role_idx
  ON private.safety_staff_assignments (staff_role)
  WHERE is_active = true;

CREATE UNIQUE INDEX IF NOT EXISTS safety_staff_one_active_role_per_user_idx
  ON private.safety_staff_assignments (user_id)
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS safety_staff_assignment_history_idx
  ON private.safety_staff_assignments (appointed_at DESC);

ALTER TABLE private.safety_staff_assignments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.safety_staff_assignments FROM PUBLIC, anon, authenticated, service_role;

COMMENT ON TABLE private.safety_staff_assignments IS
  'Owner-managed appointment and revocation history for the distinct adult safety operator and independent appeal reviewer. No client or service-role access.';

-- Assignment is deliberately owner-only. The caller must have independently
-- verified both adults, their consent, scope of duties and availability.
CREATE OR REPLACE FUNCTION private.iskra_admin_assign_safety_team(
  p_operator_user_id uuid,
  p_reviewer_user_id uuid,
  p_operator_verification_note text,
  p_reviewer_verification_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_operator_previous_role text;
  v_reviewer_previous_role text;
  v_user_count integer;
  v_operator_note text := btrim(COALESCE(p_operator_verification_note, ''));
  v_reviewer_note text := btrim(COALESCE(p_reviewer_verification_note, ''));
BEGIN
  IF p_operator_user_id IS NULL OR p_reviewer_user_id IS NULL
     OR p_operator_user_id = p_reviewer_user_id THEN
    RAISE EXCEPTION 'Оператор и независимый рецензент должны быть разными пользователями';
  END IF;

  IF char_length(v_operator_note) NOT BETWEEN 20 AND 500
     OR char_length(v_reviewer_note) NOT BETWEEN 20 AND 500 THEN
    RAISE EXCEPTION 'Для каждого взрослого нужно записать подтверждение проверки длиной 20–500 символов';
  END IF;

  SELECT count(*) INTO v_user_count
  FROM auth.users u
  WHERE u.id IN (p_operator_user_id, p_reviewer_user_id)
    AND u.deleted_at IS NULL
    AND (u.banned_until IS NULL OR u.banned_until <= now());

  IF v_user_count <> 2 THEN
    RAISE EXCEPTION 'Обе учётные записи должны существовать и быть активными';
  END IF;

  IF EXISTS (
    SELECT 1 FROM private.safety_staff_assignments a WHERE a.is_active = true
  ) THEN
    RAISE EXCEPTION 'Сначала отзови действующие назначения через iskra_admin_revoke_safety_role';
  END IF;

  IF EXISTS (
    SELECT 1 FROM private.event_safety_config c
    WHERE c.singleton = true AND c.operator_user_id IS NOT NULL
  ) OR EXISTS (
    SELECT 1 FROM private.account_safety_reviewers r WHERE r.enabled = true
  ) THEN
    RAISE EXCEPTION 'Обнаружено старое назначение безопасности; сначала выполни ручную сверку закрытых таблиц';
  END IF;

  SELECT u.raw_app_meta_data ->> 'role'
    INTO v_operator_previous_role
  FROM auth.users u
  WHERE u.id = p_operator_user_id
  FOR UPDATE;

  SELECT u.raw_app_meta_data ->> 'role'
    INTO v_reviewer_previous_role
  FROM auth.users u
  WHERE u.id = p_reviewer_user_id
  FOR UPDATE;

  INSERT INTO private.safety_staff_assignments (
    staff_role, user_id, previous_app_role, verification_note, appointed_by_db_role
  ) VALUES
    ('operator', p_operator_user_id, v_operator_previous_role, v_operator_note, session_user::text),
    ('appeal_reviewer', p_reviewer_user_id, v_reviewer_previous_role, v_reviewer_note, session_user::text);

  UPDATE auth.users
  SET raw_app_meta_data = COALESCE(raw_app_meta_data, '{}'::jsonb)
        || jsonb_build_object('role', 'moderator'),
      updated_at = now()
  WHERE id IN (p_operator_user_id, p_reviewer_user_id);

  INSERT INTO private.event_safety_config (
    singleton, operator_user_id, operator_verified, publishing_enabled, updated_at
  ) VALUES (true, p_operator_user_id, true, false, now())
  ON CONFLICT (singleton) DO UPDATE
    SET operator_user_id = EXCLUDED.operator_user_id,
        operator_verified = true,
        publishing_enabled = false,
        updated_at = now();

  INSERT INTO private.account_safety_reviewers (user_id, enabled, appointed_by)
  VALUES (p_reviewer_user_id, true, NULL)
  ON CONFLICT (user_id) DO UPDATE
    SET enabled = true, appointed_by = NULL, appointed_at = now();

END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_admin_assign_safety_team(uuid, uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;

-- Revocation also restores the account's previous app_metadata.role and always
-- leaves public event publishing disabled. The other adult's role is untouched.
CREATE OR REPLACE FUNCTION private.iskra_admin_revoke_safety_role(
  p_staff_role text,
  p_revocation_note text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_assignment private.safety_staff_assignments%ROWTYPE;
  v_note text := btrim(COALESCE(p_revocation_note, ''));
BEGIN
  IF p_staff_role NOT IN ('operator', 'appeal_reviewer') THEN
    RAISE EXCEPTION 'Недопустимая роль безопасности';
  END IF;
  IF char_length(v_note) NOT BETWEEN 5 AND 500 THEN
    RAISE EXCEPTION 'Укажи причину отзыва полномочий';
  END IF;

  SELECT * INTO v_assignment
  FROM private.safety_staff_assignments a
  WHERE a.staff_role = p_staff_role AND a.is_active = true
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Активное назначение этой роли не найдено';
  END IF;

  IF p_staff_role = 'operator' THEN
    UPDATE private.event_safety_config
    SET operator_user_id = NULL,
        operator_verified = false,
        publishing_enabled = false,
        updated_at = now()
    WHERE singleton = true;
  ELSE
    UPDATE private.account_safety_reviewers
    SET enabled = false
    WHERE user_id = v_assignment.user_id;

    -- The pilot safety team is a two-adult control. Losing the independent
    -- reviewer closes public event publication until a complete team is reappointed.
    UPDATE private.event_safety_config
    SET publishing_enabled = false,
        updated_at = now()
    WHERE singleton = true;
  END IF;

  -- Revoke every existing login session as well as the database role. A
  -- previously issued JWT must not retain an active Auth session after staff
  -- access is removed; the client must sign in again if the account is reused.
  DELETE FROM auth.sessions s
  WHERE s.user_id = v_assignment.user_id;

  UPDATE auth.users
  SET raw_app_meta_data = CASE
        WHEN v_assignment.previous_app_role IS NULL
          THEN COALESCE(raw_app_meta_data, '{}'::jsonb) - 'role'
        ELSE jsonb_set(
          COALESCE(raw_app_meta_data, '{}'::jsonb),
          '{role}',
          to_jsonb(v_assignment.previous_app_role),
          true
        )
      END,
      updated_at = now()
  WHERE id = v_assignment.user_id;

  UPDATE private.safety_staff_assignments
  SET is_active = false,
      revoked_by_db_role = session_user::text,
      revoked_at = now(),
      revocation_note = v_note
  WHERE id = v_assignment.id;
END;
$function$;

REVOKE ALL ON FUNCTION private.iskra_admin_revoke_safety_role(text, text)
  FROM PUBLIC, anon, authenticated, service_role;

-- A role is valid only when both the existing functional allow-list and the
-- owner-controlled appointment record agree.
CREATE OR REPLACE FUNCTION private.is_verified_safety_operator()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND private.is_current_user_active()
    AND COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
    AND EXISTS (
      SELECT 1
      FROM private.event_safety_config c
      WHERE c.singleton = true
        AND c.operator_user_id = auth.uid()
        AND c.operator_verified = true
    )
    AND EXISTS (
      SELECT 1
      FROM private.safety_staff_assignments a
      WHERE a.staff_role = 'operator'
        AND a.user_id = auth.uid()
        AND a.is_active = true
    );
$function$;

CREATE OR REPLACE FUNCTION private.is_verified_appeal_reviewer()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND private.is_current_user_active()
    AND COALESCE(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'moderator'
    AND EXISTS (
      SELECT 1
      FROM private.account_safety_reviewers r
      WHERE r.user_id = auth.uid()
        AND r.enabled = true
    )
    AND EXISTS (
      SELECT 1
      FROM private.safety_staff_assignments a
      WHERE a.staff_role = 'appeal_reviewer'
        AND a.user_id = auth.uid()
        AND a.is_active = true
    );
$function$;

REVOKE ALL ON FUNCTION private.is_verified_safety_operator() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.is_verified_appeal_reviewer() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_verified_safety_operator() TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_verified_appeal_reviewer() TO authenticated;

-- Appeal content is visible only to the independently appointed reviewer.
-- The operator may not inspect or decide their own enforcement appeal.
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
     OR NOT private.is_verified_appeal_reviewer() THEN
    RAISE EXCEPTION 'Очередь апелляций доступна только независимому взрослому рецензенту';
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

-- Return only the current caller's role; no staff roster or identity data leaks.
CREATE OR REPLACE FUNCTION private.iskra_rpc_get_my_safety_role()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_operator boolean;
  v_reviewer boolean;
BEGIN
  IF auth.uid() IS NULL
     OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Требуется активная авторизованная сессия';
  END IF;

  v_operator := private.is_verified_safety_operator();
  v_reviewer := private.is_verified_appeal_reviewer();

  IF v_operator AND v_reviewer THEN
    RETURN 'conflict';
  ELSIF v_operator THEN
    RETURN 'operator';
  ELSIF v_reviewer THEN
    RETURN 'appeal_reviewer';
  END IF;
  RETURN 'none';
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_safety_role()
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.iskra_rpc_get_my_safety_role();
$function$;

REVOKE ALL ON FUNCTION private.iskra_rpc_get_my_safety_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_get_my_safety_role() TO authenticated;
REVOKE ALL ON FUNCTION public.get_my_safety_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_safety_role() TO authenticated;

-- The safety-staff assignment ledger is the source of truth for sanction
-- exemptions. Do not exempt every legacy JWT moderator claim: revoked or
-- historical moderator accounts without an active appointment remain subject
-- to the same account-safety enforcement as other users.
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
  IF EXISTS (
    SELECT 1
    FROM private.safety_staff_assignments a
    WHERE a.user_id = p_target_user_id
      AND a.is_active = true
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

REVOKE ALL ON FUNCTION private.iskra_rpc_apply_account_enforcement(uuid, text, integer, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_apply_account_enforcement(uuid, text, integer, text, text)
  TO authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;
