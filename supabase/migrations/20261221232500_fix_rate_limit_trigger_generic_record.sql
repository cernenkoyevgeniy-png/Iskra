-- Fix the generic trigger function: not every table using the rate limiter
-- has a message_type column. Convert NEW to JSON before inspecting optional data.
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
  v_uid uuid := auth.uid();
BEGIN
  IF v_action = 'group_message'
     AND COALESCE(to_jsonb(NEW) ->> 'message_type', 'user') = 'system' THEN
    RETURN NEW;
  END IF;

  IF v_action = 'direct_message' OR v_action = 'group_message' THEN
    v_user_id := NEW.sender_id;
  ELSIF v_action = 'report' THEN
    v_user_id := NEW.reporter_id;
  ELSIF v_action = 'group_create' THEN
    v_user_id := NEW.created_by;
  ELSIF v_action = 'group_invitation' THEN
    v_user_id := NEW.inviter_id;
  ELSIF v_action = 'group_join' THEN
    v_user_id := NEW.user_id;
  ELSIF v_action = 'match_swipe' THEN
    v_user_id := NEW.swiper_id;
  ELSE
    RAISE EXCEPTION 'Unknown rate-limit action';
  END IF;

  IF v_user_id IS NULL OR v_uid IS NULL OR v_user_id <> v_uid THEN
    RAISE EXCEPTION 'Invalid activity actor';
  END IF;

  IF v_action = 'direct_message' THEN
    v_limit := 12;
    v_window := interval '1 minute';
  ELSIF v_action = 'group_message' THEN
    v_limit := 20;
    v_window := interval '1 minute';
  ELSIF v_action = 'report' THEN
    v_limit := 5;
    v_window := interval '1 hour';
  ELSIF v_action = 'group_create' THEN
    v_limit := 5;
    v_window := interval '1 hour';
  ELSIF v_action = 'group_invitation' THEN
    v_limit := 20;
    v_window := interval '1 hour';
  ELSIF v_action = 'group_join' THEN
    v_limit := 10;
    v_window := interval '1 minute';
  ELSE
    v_limit := 60;
    v_window := interval '1 minute';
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
