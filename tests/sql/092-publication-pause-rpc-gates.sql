-- ISKRA 092: fail-closed regression for public event and match publication.
-- Catalog-only assertions; no user rows or publication state are modified.
BEGIN;

DO $test$
DECLARE
  v_signature text;
  v_function_oid regprocedure;
  v_definition text;
  v_gate_rows integer;
  v_operator_helper text;
  v_required_gated_functions text[] := ARRAY[
    'private.iskra_rpc_list_events(text,text,integer)',
    'private.iskra_rpc_join_event(uuid)',
    'private.iskra_rpc_review_event(uuid,text,text,boolean,boolean)',
    'private.iskra_rpc_list_matches(text,text,integer)',
    'private.iskra_rpc_list_match_comments(uuid,integer,timestamptz,uuid)',
    'private.iskra_rpc_add_match_comment(uuid,text)',
    'private.iskra_rpc_list_match_interest_votes(uuid[])',
    'private.iskra_rpc_set_match_interest_vote(uuid,smallint)'
  ];
BEGIN
  v_operator_helper := pg_get_functiondef('private.is_verified_safety_operator()'::regprocedure);

  IF position('is_current_user_active' IN v_operator_helper) = 0
     OR position('safety_staff_assignments' IN v_operator_helper) = 0
     OR position('app_metadata' IN v_operator_helper) = 0
     OR position('operator_user_id' IN v_operator_helper) = 0
     OR position('operator_verified' IN v_operator_helper) = 0 THEN
    RAISE EXCEPTION 'Shared operator predicate must enforce live sessions and the owner-controlled assignment ledger';
  END IF;

  -- A fresh database must have exactly one closed publication gate.
  SELECT count(*)::integer
  INTO v_gate_rows
  FROM private.event_safety_config
  WHERE singleton = true
    AND operator_user_id IS NULL
    AND operator_verified IS FALSE
    AND publishing_enabled IS FALSE;

  IF v_gate_rows <> 1 THEN
    RAISE EXCEPTION
      'Fresh database must retain exactly one closed adult-safety publication gate; found %',
      v_gate_rows;
  END IF;

  -- Verify the internal implementations, not only the UI or public wrappers.
  -- Each of these server-side operations can reveal, publish, or interact with
  -- public event/match content and therefore must consult the owner-controlled gate.
  FOREACH v_signature IN ARRAY v_required_gated_functions LOOP
    v_function_oid := to_regprocedure(v_signature);

    IF v_function_oid IS NULL THEN
      RAISE EXCEPTION 'Required publication-gated RPC is missing: %', v_signature;
    END IF;

    v_definition := lower(pg_get_functiondef(v_function_oid));

    IF position('publishing_enabled' IN v_definition) = 0
       OR position('private.event_safety_config' IN v_definition) = 0 THEN
      RAISE EXCEPTION
        'RPC lost the owner-controlled publication gate: %',
        v_signature;
    END IF;
  END LOOP;


  -- Safety reporting and review must stay operational during a publication
  -- pause. They are protected by active-session and assigned-operator checks,
  -- not by the public visibility flag.
  FOREACH v_signature IN ARRAY ARRAY[
    'private.iskra_rpc_create_match_comment_report(uuid,text,text)',
    'private.iskra_rpc_review_match_comment_report(uuid,text,text,boolean)'
  ] LOOP
    v_function_oid := to_regprocedure(v_signature);
    IF v_function_oid IS NULL THEN
      RAISE EXCEPTION 'Safety reporting RPC is missing: %', v_signature;
    END IF;

    v_definition := lower(pg_get_functiondef(v_function_oid));

    IF v_signature = 'private.iskra_rpc_create_match_comment_report(uuid,text,text)' THEN
      -- Any active participant may submit a report; the target operator
      -- configuration must exist, but publication may remain paused.
      IF position('is_current_user_active' IN v_definition) = 0
         OR position('event_safety_config' IN v_definition) = 0
         OR position('operator_user_id' IN v_definition) = 0
         OR position('operator_verified' IN v_definition) = 0
         OR position('publishing_enabled' IN v_definition) > 0 THEN
        RAISE EXCEPTION
          'Report creation must remain available during the publication pause: %',
          v_signature;
      END IF;
    ELSE
      -- Staff review must use the live owner-controlled assignment predicate.
      IF position('private.is_verified_safety_operator' IN v_definition) = 0
         OR position('publishing_enabled' IN v_definition) > 0 THEN
        RAISE EXCEPTION
          'Safety report review must use the active operator predicate and remain available during publication pause: %',
          v_signature;
      END IF;
    END IF;
  END LOOP;

  -- User-owned pending submissions remain withdrawable while publication is
  -- paused. This is intentionally a personal cleanup action, not publication.
  v_function_oid := to_regprocedure(
    'private.iskra_rpc_cancel_my_match_submission(uuid)'
  );

  IF v_function_oid IS NULL THEN
    RAISE EXCEPTION 'Pending-match withdrawal RPC is missing';
  END IF;

  v_definition := lower(pg_get_functiondef(v_function_oid));
  IF position('created_by' IN v_definition) = 0
     OR position('status = ''cancelled''' IN v_definition) = 0 THEN
    RAISE EXCEPTION
      'Pending-match withdrawal must remain owner-scoped and available during publication pause';
  END IF;
END;
$test$;

ROLLBACK;
