/*
# Iskra 033 — server-side anti-spam rate limits

Limits are enforced in the database, not only in the browser:
- direct messages: 12 per user per minute
- group messages: 20 per user per minute
- reports: 5 per user per hour

Only event metadata is stored. Message/report contents are never copied.
No existing rows are deleted or changed.
*/

CREATE TABLE IF NOT EXISTS private.user_activity_rate_limits (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN ('direct_message', 'group_message', 'report')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS user_activity_rate_limits_lookup_idx
  ON private.user_activity_rate_limits (user_id, action, created_at DESC);

ALTER TABLE private.user_activity_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.user_activity_rate_limits FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.enforce_user_activity_rate_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid;
  v_action text := TG_ARGV[0];
  v_limit integer;
  v_window interval;
  v_count integer;
BEGIN
  IF v_action = 'direct_message' OR v_action = 'group_message' THEN
    v_user_id := NEW.sender_id;
  ELSIF v_action = 'report' THEN
    v_user_id := NEW.reporter_id;
  ELSE
    RAISE EXCEPTION 'Unknown rate-limit action';
  END IF;

  IF v_user_id IS NULL OR auth.uid() IS NULL OR v_user_id <> auth.uid() THEN
    RAISE EXCEPTION 'Invalid activity actor';
  END IF;

  IF v_action = 'direct_message' THEN
    v_limit := 12;
    v_window := interval '1 minute';
  ELSIF v_action = 'group_message' THEN
    v_limit := 20;
    v_window := interval '1 minute';
  ELSE
    v_limit := 5;
    v_window := interval '1 hour';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_user_id::text || ':' || v_action, 0));

  SELECT count(*)::integer INTO v_count
  FROM private.user_activity_rate_limits
  WHERE user_id = v_user_id
    AND action = v_action
    AND created_at >= now() - v_window;

  IF v_count >= v_limit THEN
    RAISE EXCEPTION 'Слишком много действий. Попробуйте позже.'
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO private.user_activity_rate_limits (user_id, action)
  VALUES (v_user_id, v_action);

  DELETE FROM private.user_activity_rate_limits
  WHERE user_id = v_user_id
    AND action = v_action
    AND created_at < now() - interval '24 hours';

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.enforce_user_activity_rate_limit() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS limit_direct_message_rate ON public.direct_messages;
CREATE TRIGGER limit_direct_message_rate
  BEFORE INSERT ON public.direct_messages
  FOR EACH ROW EXECUTE FUNCTION private.enforce_user_activity_rate_limit('direct_message');

DROP TRIGGER IF EXISTS limit_group_message_rate ON public.group_messages;
CREATE TRIGGER limit_group_message_rate
  BEFORE INSERT ON public.group_messages
  FOR EACH ROW EXECUTE FUNCTION private.enforce_user_activity_rate_limit('group_message');

DROP TRIGGER IF EXISTS limit_report_rate ON public.reports;
CREATE TRIGGER limit_report_rate
  BEFORE INSERT ON public.reports
  FOR EACH ROW EXECUTE FUNCTION private.enforce_user_activity_rate_limit('report');
