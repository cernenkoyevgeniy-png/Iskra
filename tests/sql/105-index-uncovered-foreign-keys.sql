-- ISKRA regression: every previously unindexed private/public FK has a
-- valid leading partial index that excludes NULL values.
BEGIN;

DO $test$
DECLARE
  v_missing text;
BEGIN
  WITH expected(table_name, column_name, index_name) AS (
    VALUES
      ('private.account_enforcement_appeals', 'applicant_id', 'account_enforcement_appeals_applicant_id_idx'),
      ('private.account_enforcement_appeals', 'reviewer_id', 'account_enforcement_appeals_reviewer_id_idx'),
      ('private.account_enforcement_audit', 'actor_id', 'account_enforcement_audit_actor_id_idx'),
      ('private.account_enforcement_audit', 'appeal_id', 'account_enforcement_audit_appeal_id_idx'),
      ('private.account_enforcement_audit', 'enforcement_id', 'account_enforcement_audit_enforcement_id_idx'),
      ('private.account_enforcements', 'moderator_id', 'account_enforcements_moderator_id_idx'),
      ('private.account_safety_reviewers', 'appointed_by', 'account_safety_reviewers_appointed_by_idx'),
      ('private.chat_safety_flag_audit', 'actor_id', 'chat_safety_flag_audit_actor_id_idx'),
      ('private.chat_safety_flag_audit', 'flag_id', 'chat_safety_flag_audit_flag_id_idx'),
      ('private.chat_safety_flags', 'author_id', 'chat_safety_flags_author_id_idx'),
      ('private.chat_safety_flags', 'group_id', 'chat_safety_flags_group_id_idx'),
      ('private.chat_safety_flags', 'reviewer_id', 'chat_safety_flags_reviewer_id_idx'),
      ('private.user_activity_notifications', 'actor_id', 'user_activity_notifications_actor_id_idx'),
      ('public.message_reports', 'group_id', 'message_reports_group_id_idx'),
      ('public.message_reports', 'message_author_id', 'message_reports_message_author_id_idx'),
      ('public.message_reports', 'moderator_id', 'message_reports_moderator_id_idx')
  )
  SELECT string_agg(e.table_name || '.' || e.column_name || ' (' || e.index_name || ')', ', ')
    INTO v_missing
  FROM expected e
  JOIN pg_class t ON t.oid = to_regclass(e.table_name)
  JOIN pg_attribute a
    ON a.attrelid = t.oid
   AND a.attname = e.column_name
   AND a.attnum > 0
   AND NOT a.attisdropped
  WHERE NOT EXISTS (
    SELECT 1
    FROM pg_index i
    JOIN pg_class idx ON idx.oid = i.indexrelid
    WHERE i.indrelid = t.oid
      AND idx.relname = e.index_name
      AND i.indisvalid
      AND i.indisready
      AND i.indnkeyatts >= 1
      AND i.indkey[0] = a.attnum
      AND i.indpred IS NOT NULL
      AND position(e.column_name || ' IS NOT NULL' IN pg_get_expr(i.indpred, i.indrelid)) > 0
  );

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Missing or invalid nullable-FK indexes: %', v_missing;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_constraint fk
    JOIN pg_namespace n ON n.oid = fk.connamespace
    WHERE fk.contype = 'f'
      AND n.nspname IN ('public', 'private')
      AND NOT EXISTS (
        SELECT 1
        FROM pg_index i
        WHERE i.indrelid = fk.conrelid
          AND i.indisvalid
          AND i.indisready
          AND i.indnkeyatts >= cardinality(fk.conkey)
          AND (
            SELECT array_agg(i.indkey[g.n]::int ORDER BY g.n)
            FROM generate_series(0, cardinality(fk.conkey) - 1) AS g(n)
          ) = fk.conkey::int[]
      )
  ) THEN
    RAISE EXCEPTION 'At least one FK in public/private still has no covering leading index';
  END IF;
END;
$test$;

ROLLBACK;
