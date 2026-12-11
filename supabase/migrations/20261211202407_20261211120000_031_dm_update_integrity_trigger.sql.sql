/*
# Enforce column-level integrity on direct_messages updates

1. Confirmed vulnerability
- RLS allowed BOTH the sender and the recipient to UPDATE a message row, and the
  UPDATE grant covers (body, read_at, deleted_at). A recipient could therefore
  rewrite the body of a message someone else sent (history tampering), and a
  sender could forge their own read receipts.

2. Fix
- Add a BEFORE UPDATE trigger on direct_messages enforcing:
  * the recipient (recipient_id = auth.uid()) may ONLY change read_at;
  * the sender (sender_id = auth.uid()) may change body/deleted_at but NEVER read_at;
  * nobody else can change anything (RLS already blocks non-participants).
- Raises a clear exception on violation. No data is changed or removed.
*/

CREATE OR REPLACE FUNCTION public.enforce_dm_update_rules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'public'
AS $function$
DECLARE
me uuid := auth.uid();
BEGIN
IF me IS NULL THEN
  RAISE EXCEPTION 'Не авторизован';
END IF;

IF NEW.sender_id <> OLD.sender_id OR NEW.recipient_id <> OLD.recipient_id THEN
  RAISE EXCEPTION 'Нельзя изменять участников сообщения';
END IF;

IF me = OLD.recipient_id THEN
  IF NEW.body IS DISTINCT FROM OLD.body
     OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN
    RAISE EXCEPTION 'Получатель может только отмечать сообщение прочитанным';
  END IF;
END IF;

IF me = OLD.sender_id THEN
  IF NEW.read_at IS DISTINCT FROM OLD.read_at THEN
    RAISE EXCEPTION 'Отправитель не может менять отметку прочтения';
  END IF;
END IF;

RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_enforce_dm_update_rules ON public.direct_messages;
CREATE TRIGGER trg_enforce_dm_update_rules
BEFORE UPDATE ON public.direct_messages
FOR EACH ROW EXECUTE FUNCTION public.enforce_dm_update_rules();
