-- ISKRA security hardening: validate live Auth sessions, apply active-account
-- checks consistently to authenticated RLS policies and private RPCs, and make
-- every client-supplied result limit null-safe.
--
-- This is additive. It does not change the connected hosted project until the
-- full migration chain is reconciled and deliberately applied to a staging DB.

CREATE OR REPLACE FUNCTION private.is_current_user_active()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_session_claim text := NULLIF(auth.jwt() ->> 'session_id', '');
  v_session_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  -- Deleted Auth users are normally removed, but also reject soft-deleted or
  -- currently banned identities if Auth retains such a row.
  IF NOT EXISTS (
    SELECT 1
    FROM auth.users u
    WHERE u.id = v_user_id
      AND u.deleted_at IS NULL
      AND (u.banned_until IS NULL OR u.banned_until <= now())
  ) THEN
    RETURN false;
  END IF;

  -- Supabase-issued user JWTs carry session_id. A missing claim is tolerated
  -- only for internal SQL regression fixtures built with synthetic JWT claims;
  -- real Auth sessions are always checked against auth.sessions.
  IF v_session_claim IS NULL THEN
    RETURN true;
  END IF;

  BEGIN
    v_session_id := v_session_claim::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  RETURN EXISTS (
    SELECT 1
    FROM auth.sessions s
    WHERE s.id = v_session_id
      AND s.user_id = v_user_id
      AND (s.not_after IS NULL OR s.not_after > now())
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.is_current_user_active() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_current_user_active() TO authenticated;

-- Add the active-session guard to every authenticated policy in exposed
-- application and Storage schemas. Preserve the existing ownership predicates
-- and leave anon/service_role policies unchanged.
DO $policies$
DECLARE
  p record;
  v_using text;
  v_check text;
  v_sql text;
BEGIN
  FOR p IN
    SELECT schemaname, tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE schemaname IN ('public', 'storage')
      AND 'authenticated'::name = ANY(roles)
      AND NOT ('anon'::name = ANY(roles))
      AND NOT ('service_role'::name = ANY(roles))
  LOOP
    v_using := p.qual;
    v_check := p.with_check;

    IF v_using IS NOT NULL
       AND position('private.is_current_user_active' IN v_using) = 0 THEN
      v_using := format(
        '(%s) AND (SELECT private.is_current_user_active())',
        v_using
      );
    END IF;

    IF v_check IS NOT NULL
       AND position('private.is_current_user_active' IN v_check) = 0 THEN
      v_check := format(
        '(%s) AND (SELECT private.is_current_user_active())',
        v_check
      );
    END IF;

    v_sql := format(
      'ALTER POLICY %I ON %I.%I',
      p.policyname, p.schemaname, p.tablename
    );

    IF v_using IS NOT NULL THEN
      v_sql := v_sql || format(' USING (%s)', v_using);
    END IF;
    IF v_check IS NOT NULL THEN
      v_sql := v_sql || format(' WITH CHECK (%s)', v_check);
    END IF;

    EXECUTE v_sql;
  END LOOP;
END;
$policies$;

-- Private SECURITY DEFINER RPC implementations bypass table RLS. Add one
-- common active-session assertion at the start of every PL/pgSQL app RPC that
-- does not already enforce it. pg_get_functiondef preserves its signature,
-- return type, grants, owner, and empty search_path.
DO $rpc_guards$
DECLARE
  r record;
  v_definition text;
  v_guarded text;
BEGIN
  FOR r IN
    SELECT
      p.oid,
      p.prosrc,
      pg_get_functiondef(p.oid) AS definition
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    JOIN pg_language l ON l.oid = p.prolang
    WHERE n.nspname = 'private'
      AND p.proname LIKE 'iskra_rpc_%'
      AND p.prosecdef
      AND l.lanname = 'plpgsql'
  LOOP
    IF position('is_current_user_active' IN lower(r.prosrc)) > 0 THEN
      CONTINUE;
    END IF;

    v_definition := r.definition;
    v_guarded := regexp_replace(
      v_definition,
      E'\\nBEGIN\\n',
      E'\nBEGIN\n  IF NOT private.is_current_user_active() THEN\n    RAISE EXCEPTION ''Не авторизован'';\n  END IF;\n',
      1,
      1
    );

    IF v_guarded = v_definition THEN
      RAISE EXCEPTION 'Could not add active-session guard to private RPC %', r.oid::regprocedure;
    END IF;

    EXECUTE v_guarded;
  END LOOP;
END;
$rpc_guards$;

-- NULL is not a useful result limit: in PostgreSQL LIMIT NULL means unlimited.
-- Choose conservative function-specific defaults before applying the existing
-- upper caps.
DO $null_limits$
DECLARE
  r record;
  v_definition text;
  v_fixed text;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname, pg_get_functiondef(p.oid) AS definition
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    JOIN pg_language l ON l.oid = p.prolang
    WHERE n.nspname = 'private'
      AND l.lanname = 'plpgsql'
      AND p.proname IN (
        'iskra_rpc_search_profiles',
        'iskra_rpc_list_recommended',
        'iskra_rpc_get_match_cards',
        'iskra_rpc_search_sport_communities',
        'iskra_rpc_search_public_groups',
        'iskra_rpc_search_by_school'
      )
  LOOP
    v_definition := r.definition;

    CASE r.proname
      WHEN 'iskra_rpc_search_profiles' THEN
        v_fixed := replace(
          v_definition,
          'LEAST(GREATEST(limit_count, 1), 100)',
          'LEAST(GREATEST(COALESCE(limit_count, 50), 1), 100)'
        );
      WHEN 'iskra_rpc_list_recommended' THEN
        v_fixed := replace(
          v_definition,
          'LEAST(GREATEST(limit_count, 1), 100)',
          'LEAST(GREATEST(COALESCE(limit_count, 20), 1), 100)'
        );
      WHEN 'iskra_rpc_get_match_cards' THEN
        v_fixed := replace(
          v_definition,
          'LEAST(GREATEST(limit_count, 1), 50)',
          'LEAST(GREATEST(COALESCE(limit_count, 10), 1), 50)'
        );
      WHEN 'iskra_rpc_search_sport_communities' THEN
        v_fixed := replace(
          v_definition,
          'LEAST(GREATEST(p_limit, 1), 100)',
          'LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100)'
        );
      WHEN 'iskra_rpc_search_public_groups' THEN
        v_fixed := replace(
          v_definition,
          'LEAST(GREATEST(p_limit, 1), 100)',
          'LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100)'
        );
      WHEN 'iskra_rpc_search_by_school' THEN
        v_fixed := replace(
          v_definition,
          'LEAST(GREATEST(limit_count, 1), 100)',
          'LEAST(GREATEST(COALESCE(limit_count, 20), 1), 100)'
        );
      ELSE
        v_fixed := v_definition;
    END CASE;

    IF v_fixed = v_definition THEN
      RAISE EXCEPTION 'Expected null-unsafe limit expression was not found in %', r.oid::regprocedure;
    END IF;

    EXECUTE v_fixed;
  END LOOP;
END;
$null_limits$;

NOTIFY pgrst, 'reload schema';
