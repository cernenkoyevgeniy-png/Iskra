CREATE OR REPLACE FUNCTION private.has_block(
  p_blocker uuid,
  p_blocked uuid
)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT CASE
    WHEN (SELECT auth.uid()) IS NULL THEN false
    WHEN p_blocker IS DISTINCT FROM (SELECT auth.uid())
      AND p_blocked IS DISTINCT FROM (SELECT auth.uid()) THEN false
    ELSE EXISTS (
      SELECT 1
      FROM public.blocks b
      WHERE b.blocker_id = p_blocker
        AND b.blocked_id = p_blocked
    )
  END;
$function$;

CREATE OR REPLACE FUNCTION private.can_send_direct_message(
  p_recipient_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_privacy text;
BEGIN
  IF me IS NULL OR p_recipient_id IS NULL OR me = p_recipient_id THEN
    RETURN false;
  END IF;

  IF private.has_block(me, p_recipient_id)
     OR private.has_block(p_recipient_id, me) THEN
    RETURN false;
  END IF;

  SELECT p.dm_privacy
  INTO v_privacy
  FROM public.profiles p
  WHERE p.id = p_recipient_id;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  CASE v_privacy
    WHEN 'all' THEN
      RETURN true;
    WHEN 'matches' THEN
      RETURN private.has_match(me, p_recipient_id);
    WHEN 'none' THEN
      RETURN private.has_prior_dm(p_recipient_id, me);
    ELSE
      RETURN false;
  END CASE;
END;
$function$;

-- Replace the policy that previously exposed four cross-user boolean/text
-- helper RPCs to authenticated callers if the private schema is accidentally
-- added to the Data API schema allowlist.
DROP POLICY IF EXISTS dm_insert_own ON public.direct_messages;
CREATE POLICY dm_insert_own
ON public.direct_messages
FOR INSERT
TO authenticated
WITH CHECK (
  sender_id = (SELECT auth.uid())
  AND private.can_send_direct_message(recipient_id)
);

-- These helpers are now internal implementation details of a SECURITY DEFINER
-- policy wrapper and must not be callable by API users directly.
REVOKE ALL ON FUNCTION private.get_dm_privacy(uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.has_match(uuid, uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.has_prior_dm(uuid, uuid)
  FROM PUBLIC, anon, authenticated;

-- The RLS policy must be able to invoke the scoped wrapper.
REVOKE ALL ON FUNCTION private.can_send_direct_message(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_send_direct_message(uuid)
  TO authenticated;

-- has_block is still needed in RLS and other policy-aware code, but now it
-- refuses arbitrary pair probes: at least one endpoint must be auth.uid().
REVOKE ALL ON FUNCTION private.has_block(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.has_block(uuid, uuid)
  TO authenticated;
