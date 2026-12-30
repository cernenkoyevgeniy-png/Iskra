-- Regression checks for consolidated permissive RLS policies.
-- Structural checks ensure all former OR branches remain represented.
-- Staff policies must use the current appointed role helpers, cached as InitPlans.
BEGIN;

DO $test$
DECLARE
  v_count integer;
  v_expr text;
BEGIN
  SELECT count(*), max(qual) INTO v_count, v_expr
  FROM pg_policies
  WHERE schemaname='public' AND tablename='profiles'
    AND cmd='SELECT' AND 'authenticated'=ANY(roles);
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one authenticated SELECT policy on profiles; got %',v_count;
  END IF;
  IF v_expr IS NULL
     OR position('hidden_from_search' IN v_expr)=0
     OR position('direct_messages' IN v_expr)=0
     OR position('matches' IN v_expr)=0
     OR position('group_invitations' IN v_expr)=0
     OR position('has_block' IN v_expr)=0 THEN
    RAISE EXCEPTION 'Consolidated profiles policy lost a visibility or block-check branch: %',v_expr;
  END IF;

  SELECT count(*), max(qual) INTO v_count, v_expr
  FROM pg_policies
  WHERE schemaname='public' AND tablename='groups'
    AND cmd='SELECT' AND 'authenticated'=ANY(roles);
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one authenticated SELECT policy on groups; got %',v_count;
  END IF;
  IF v_expr IS NULL
     OR position('created_by' IN v_expr)=0
     OR position('is_public' IN v_expr)=0
     OR position('is_group_member' IN v_expr)=0
     OR position('group_invitations' IN v_expr)=0 THEN
    RAISE EXCEPTION 'Consolidated groups policy lost a visibility branch: %',v_expr;
  END IF;

  SELECT count(*), max(with_check) INTO v_count, v_expr
  FROM pg_policies
  WHERE schemaname='public' AND tablename='group_members'
    AND cmd='INSERT' AND 'authenticated'=ANY(roles);
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one authenticated INSERT policy on group_members; got %',v_count;
  END IF;
  IF v_expr IS NULL
     OR position('created_by' IN v_expr)=0
     OR position('is_public' IN v_expr)=0
     OR position('has_block' IN v_expr)=0
     OR position('is_admin' IN v_expr)=0 THEN
    RAISE EXCEPTION 'Consolidated group_members policy lost an authorization branch: %',v_expr;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='public'
      AND policyname IN (
        'profiles_select_dm_peer',
        'profiles_select_match_peer',
        'profiles_select_pending_group_inviter',
        'groups_select_pending_invitation',
        'gm_insert_creator_admin',
        'gm_insert_public_join'
      )
  ) THEN
    RAISE EXCEPTION 'A superseded permissive RLS policy is still present';
  END IF;

  SELECT with_check INTO v_expr
  FROM pg_policies
  WHERE schemaname='public' AND tablename='report_logs'
    AND policyname='rlog_insert_moderator';
  IF v_expr IS NULL
     OR position('SELECT private.is_current_user_active()' IN v_expr)=0
     OR position('SELECT private.is_verified_safety_operator()' IN v_expr)=0 THEN
    RAISE EXCEPTION 'report_logs operator insert check must cache both active-session and assigned-operator guards as InitPlans: %',v_expr;
  END IF;

  SELECT qual || ' ' || with_check INTO v_expr
  FROM pg_policies
  WHERE schemaname='public' AND tablename='reports'
    AND policyname='reports_update_moderator';
  IF v_expr IS NULL
     OR position('SELECT private.is_current_user_active()' IN v_expr)=0
     OR position('SELECT private.is_verified_safety_operator()' IN v_expr)=0 THEN
    RAISE EXCEPTION 'reports operator update check must cache both active-session and assigned-operator guards as InitPlans: %',v_expr;
  END IF;

  IF NOT (
    SELECT relrowsecurity
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='profiles'
  ) OR NOT (
    SELECT relrowsecurity
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='groups'
  ) OR NOT (
    SELECT relrowsecurity
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='group_members'
  ) THEN
    RAISE EXCEPTION 'RLS must remain enabled on all affected tables';
  END IF;
END;
$test$;

ROLLBACK;
