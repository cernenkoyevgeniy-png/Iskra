-- ISKRA regression: full-text search must preserve DM block and group-membership boundaries.
BEGIN;

DO $security$
DECLARE
  v_private oid := to_regprocedure('private.iskra_rpc_search_messages(text,text,integer,timestamp with time zone,uuid)');
  v_public oid := to_regprocedure('public.search_my_messages(text,text,integer,timestamp with time zone,uuid)');
  v_private_config text[];
  v_private_definer boolean;
  v_public_definer boolean;
  v_definition text;
  v_dm_index text;
  v_group_index text;
  v_action_check text;
BEGIN
  IF v_private IS NULL OR v_public IS NULL THEN
    RAISE EXCEPTION 'Message search RPCs are missing';
  END IF;

  SELECT p.prosecdef, p.proconfig
    INTO v_private_definer, v_private_config
  FROM pg_proc p WHERE p.oid = v_private;

  IF NOT v_private_definer
     OR NOT COALESCE(v_private_config @> ARRAY['search_path=""']::text[], false) THEN
    RAISE EXCEPTION 'Private message search must be SECURITY DEFINER with an empty search_path';
  END IF;

  SELECT p.prosecdef INTO v_public_definer
  FROM pg_proc p WHERE p.oid = v_public;

  IF v_public_definer THEN
    RAISE EXCEPTION 'Public message-search wrapper must be SECURITY INVOKER';
  END IF;

  IF has_function_privilege('anon', v_private, 'EXECUTE')
     OR has_function_privilege('anon', v_public, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_private, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_public, 'EXECUTE') THEN
    RAISE EXCEPTION 'Message-search RPC grants are not correctly scoped';
  END IF;

  SELECT indexdef INTO v_dm_index
  FROM pg_indexes
  WHERE schemaname = 'public'
    AND indexname = 'direct_messages_body_russian_fts_idx';

  SELECT indexdef INTO v_group_index
  FROM pg_indexes
  WHERE schemaname = 'public'
    AND indexname = 'group_messages_body_russian_fts_idx';

  IF v_dm_index IS NULL
     OR v_dm_index NOT ILIKE '%USING gin%'
     OR v_dm_index NOT ILIKE '%to_tsvector%'
     OR v_dm_index NOT ILIKE '%deleted_at IS NULL%' THEN
    RAISE EXCEPTION 'Direct-message GIN index must exclude deleted messages';
  END IF;

  IF v_group_index IS NULL
     OR v_group_index NOT ILIKE '%USING gin%'
     OR v_group_index NOT ILIKE '%to_tsvector%'
     OR v_group_index NOT ILIKE '%message_type = ''user''%' THEN
    RAISE EXCEPTION 'Group-message GIN index must cover user-authored messages only';
  END IF;

  SELECT pg_get_constraintdef(c.oid)
    INTO v_action_check
  FROM pg_constraint c
  WHERE c.conrelid = 'private.user_activity_rate_limits'::regclass
    AND c.conname = 'user_activity_rate_limits_action_check';

  IF v_action_check IS NULL OR v_action_check NOT LIKE '%message_search%' THEN
    RAISE EXCEPTION 'Message-search rate-limit action is not registered';
  END IF;

  v_definition := regexp_replace(lower(pg_get_functiondef(v_private)), E'\\s+', ' ', 'g');

  IF position('auth.uid()' IN v_definition) = 0
     OR position('private.is_current_user_active()' IN v_definition) = 0
     OR position('private.has_block( me, case when dm.sender_id = me then dm.recipient_id else dm.sender_id end )' IN v_definition) = 0
     OR position('private.has_block( case when dm.sender_id = me then dm.recipient_id else dm.sender_id end, me )' IN v_definition) = 0
     OR position('dm.deleted_at is null' IN v_definition) = 0
     OR position('public.group_members' IN v_definition) = 0
     OR position('membership.user_id = me' IN v_definition) = 0
     OR position('msg.message_type = ''user''' IN v_definition) = 0
     OR position('websearch_to_tsquery' IN v_definition) = 0
     OR position('p_before_created_at' IN v_definition) = 0
     OR position('message_search' IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Message-search implementation is missing required session, privacy, FTS, cursor or rate-limit guards';
  END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.direct_messages'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.group_messages'::regclass) THEN
    RAISE EXCEPTION 'Underlying message tables must keep RLS enabled';
  END IF;
END;
$security$;

ROLLBACK;
