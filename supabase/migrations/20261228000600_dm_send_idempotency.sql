-- Make direct-message delivery retries idempotent.
-- Existing messages receive independent UUIDs; new clients supply one UUID per send.
ALTER TABLE public.direct_messages
  ADD COLUMN IF NOT EXISTS client_message_id uuid;

UPDATE public.direct_messages
SET client_message_id = gen_random_uuid()
WHERE client_message_id IS NULL;

ALTER TABLE public.direct_messages
  ALTER COLUMN client_message_id SET DEFAULT gen_random_uuid(),
  ALTER COLUMN client_message_id SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS dm_sender_client_message_id_uidx
  ON public.direct_messages (sender_id, client_message_id);

CREATE OR REPLACE FUNCTION private.prevent_direct_message_idempotency_key_change()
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

REVOKE ALL ON FUNCTION private.prevent_direct_message_idempotency_key_change()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS direct_messages_client_message_id_immutable
  ON public.direct_messages;

CREATE TRIGGER direct_messages_client_message_id_immutable
BEFORE UPDATE OF client_message_id ON public.direct_messages
FOR EACH ROW
EXECUTE FUNCTION private.prevent_direct_message_idempotency_key_change();

NOTIFY pgrst, 'reload schema';
