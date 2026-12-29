-- Add durable idempotency keys to group messages and grant only the
-- newly introduced columns. Migration 040 intentionally removed table-level
-- INSERT and allowed a reviewed column list; keep that least-privilege model.
ALTER TABLE public.group_messages
  ADD COLUMN IF NOT EXISTS client_message_id uuid;

UPDATE public.group_messages
SET client_message_id = gen_random_uuid()
WHERE client_message_id IS NULL;

ALTER TABLE public.group_messages
  ALTER COLUMN client_message_id SET DEFAULT gen_random_uuid(),
  ALTER COLUMN client_message_id SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS gm_group_sender_client_message_id_uidx
  ON public.group_messages (group_id, sender_id, client_message_id);

CREATE OR REPLACE FUNCTION private.prevent_group_message_idempotency_key_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF NEW.client_message_id IS DISTINCT FROM OLD.client_message_id THEN
    RAISE EXCEPTION 'Нельзя изменять идентификатор отправки сообщения';
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.prevent_group_message_idempotency_key_change()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS group_messages_client_message_id_immutable
  ON public.group_messages;

CREATE TRIGGER group_messages_client_message_id_immutable
BEFORE UPDATE OF client_message_id ON public.group_messages
FOR EACH ROW
EXECUTE FUNCTION private.prevent_group_message_idempotency_key_change();

-- Add INSERT privilege only for the newly added columns. Do not restore
-- table-level INSERT on either messaging table.
GRANT INSERT (client_message_id)
  ON TABLE public.direct_messages TO authenticated;
GRANT INSERT (client_message_id)
  ON TABLE public.group_messages TO authenticated;

NOTIFY pgrst, 'reload schema';
