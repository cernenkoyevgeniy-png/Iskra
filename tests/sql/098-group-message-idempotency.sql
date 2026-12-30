-- ISKRA 098: group-message retry keys are unique, immutable and least-privilege.
BEGIN;

DO $test$
DECLARE
  v_nullable text;
  v_default text;
  v_indexdef text;
BEGIN
  SELECT is_nullable, column_default
    INTO v_nullable, v_default
  FROM information_schema.columns
  WHERE table_schema = 'public'
    AND table_name = 'group_messages'
    AND column_name = 'client_message_id';

  IF v_nullable IS DISTINCT FROM 'NO' THEN
    RAISE EXCEPTION 'group_messages.client_message_id must be NOT NULL';
  END IF;
  IF COALESCE(v_default, '') NOT LIKE '%gen_random_uuid%' THEN
    RAISE EXCEPTION 'group_messages.client_message_id must default to gen_random_uuid()';
  END IF;

  SELECT indexdef INTO v_indexdef
  FROM pg_indexes
  WHERE schemaname = 'public'
    AND tablename = 'group_messages'
    AND indexname = 'gm_group_sender_client_message_id_uidx';

  IF v_indexdef IS NULL
     OR position('CREATE UNIQUE INDEX' IN upper(v_indexdef)) = 0
     OR position('(group_id, sender_id, client_message_id)' IN v_indexdef) = 0 THEN
    RAISE EXCEPTION 'group-message idempotency index is missing or has the wrong columns: %',
      COALESCE(v_indexdef, 'missing');
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = 'group_messages'
      AND t.tgname = 'group_messages_client_message_id_immutable'
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'group-message idempotency key immutability trigger is missing';
  END IF;

  IF NOT has_column_privilege(
    'authenticated', 'public.group_messages', 'client_message_id', 'INSERT'
  ) THEN
    RAISE EXCEPTION 'authenticated must have INSERT on the new group-message idempotency column';
  END IF;
  IF NOT has_column_privilege(
    'authenticated', 'public.direct_messages', 'client_message_id', 'INSERT'
  ) THEN
    RAISE EXCEPTION 'authenticated must have INSERT on the new direct-message idempotency column';
  END IF;
  IF has_table_privilege('authenticated', 'public.group_messages', 'INSERT')
     OR has_table_privilege('authenticated', 'public.direct_messages', 'INSERT') THEN
    RAISE EXCEPTION 'chat tables must not regain broad table-level INSERT';
  END IF;

  IF has_function_privilege(
    'authenticated',
    'private.prevent_group_message_idempotency_key_change()',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'Authenticated users must not execute the private group-message trigger helper directly';
  END IF;
END;
$test$;

ROLLBACK;
