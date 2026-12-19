-- Regression test for incoming DM conversation listing and soft-deleted previews.
-- Uses existing test profiles; all fixture messages are rolled back.
BEGIN;
DO $test$
DECLARE
  v_sender uuid;
  v_recipient uuid;
  v_older_id uuid;
  v_deleted_id uuid;
  v_conversation record;
BEGIN
  SELECT a.id, b.id
    INTO v_sender, v_recipient
  FROM public.profiles a
  JOIN public.profiles b ON a.id <> b.id
  WHERE NOT EXISTS (
    SELECT 1 FROM public.blocks x
    WHERE (x.blocker_id = a.id AND x.blocked_id = b.id)
       OR (x.blocker_id = b.id AND x.blocked_id = a.id)
  )
  ORDER BY a.created_at, b.created_at
  LIMIT 1;

  IF v_sender IS NULL OR v_recipient IS NULL THEN
    RAISE EXCEPTION 'No suitable test profile pair available';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_sender::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);

  INSERT INTO public.direct_messages(sender_id, recipient_id, body, created_at)
  VALUES (v_sender, v_recipient, 'temporary unread DM', now() - interval '1 minute')
  RETURNING id INTO v_older_id;

  INSERT INTO public.direct_messages(sender_id, recipient_id, body, created_at)
  VALUES (v_sender, v_recipient, 'temporary deleted DM', now())
  RETURNING id INTO v_deleted_id;

  UPDATE public.direct_messages
  SET body = '', deleted_at = now()
  WHERE id = v_deleted_id;

  PERFORM set_config('request.jwt.claim.sub', v_recipient::text, true);

  SELECT * INTO v_conversation
  FROM public.list_conversations() c
  WHERE c.other_user_id = v_sender;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Incoming conversation was not returned';
  END IF;
  IF v_conversation.last_body <> 'Сообщение удалено' THEN
    RAISE EXCEPTION 'Expected deleted-message placeholder, got: %', v_conversation.last_body;
  END IF;
  IF v_conversation.unread <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one unread non-deleted message, got: %', v_conversation.unread;
  END IF;

  -- The sender must see the same deleted-message placeholder in the other direction.
  PERFORM set_config('request.jwt.claim.sub', v_sender::text, true);
  SELECT * INTO v_conversation
  FROM public.list_conversations() c
  WHERE c.other_user_id = v_recipient;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Outgoing conversation was not returned';
  END IF;
  IF v_conversation.last_body <> 'Сообщение удалено' THEN
    RAISE EXCEPTION 'Sender expected deleted-message placeholder, got: %', v_conversation.last_body;
  END IF;
  IF v_conversation.unread <> 0 THEN
    RAISE EXCEPTION 'Sender must not see unread messages from the other account, got: %', v_conversation.unread;
  END IF;
END;
$test$;
ROLLBACK;
