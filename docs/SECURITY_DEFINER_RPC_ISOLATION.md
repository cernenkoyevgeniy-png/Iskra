# SECURITY DEFINER RPC isolation

Date: 2026-12-20

## Change

Nine client-facing RPCs that legitimately require elevated database access were refactored into private implementation functions. Their public names now resolve to SECURITY INVOKER wrappers with an empty `search_path`.

Private implementation functions:

- `private.iskra_rpc_accept_group_invitation`
- `private.iskra_rpc_get_match_cards`
- `private.iskra_rpc_get_profile_visible`
- `private.iskra_rpc_list_recommended`
- `private.iskra_rpc_list_reports`
- `private.iskra_rpc_record_swipe`
- `private.iskra_rpc_search_by_school`
- `private.iskra_rpc_search_profiles`
- `private.iskra_rpc_search_public_groups`

Public wrappers preserve RPC names, arguments, defaults, and return contracts. Anonymous execution is revoked; authenticated execution is retained for the app. Each private implementation retains the original authorization and privacy logic, uses `SECURITY DEFINER` with `search_path=''`, and is not executable by `anon`.

## Why the implementation itself is not SECURITY INVOKER

Some routines read columns intentionally withheld from authenticated users (for example school/grade/show_school), or perform writes that are deliberately unavailable through direct table privileges (accept invitation, create match, moderator report details). Removing elevated execution from the implementation would either break these flows or require broader table grants that could bypass field-level privacy.

## Verification

- `tests/sql/061-private-definer-rpc-wrapper-regression.sql` was executed on the isolated test project and completed without errors.
- Supabase Security Advisor no longer reports the nine public SECURITY DEFINER RPC findings.
- The RLS consolidation migration `20261220190110_consolidate_remaining_rls_policies` eliminated the five reported RLS performance warnings. Its structural regression test is `tests/sql/062-rls-policy-consolidation.sql`.
- All private tables have RLS enabled and no direct table grants for anon/authenticated.
- The `private` schema must remain absent from Supabase Data API Exposed schemas. That Dashboard setting is still a manual owner-side verification and is not proven by a NULL database setting.
- The public `avatars` bucket does not exist; the `avatars` bucket is private, with a 2 MiB limit and JPEG-only content.

The remaining Supabase Security Advisor warning is `auth_leaked_password_protection`; Supabase documents this feature as Pro-plan-and-above. Three private-table `rls_enabled_no_policy` entries are INFO findings and intentional because client roles have no table privileges. Eight unused-index INFO findings are left in place until workload evidence justifies index removal.

No production data or main branch changes are part of this change.


## Legacy service-role-only public helpers

Eight additional public `SECURITY DEFINER` helper functions were found in the catalog. They were not callable by `anon` or `authenticated`; only `service_role` had EXECUTE. Their table and function references are explicitly schema-qualified, so migration `20261220190741_harden_legacy_public_definer_search_paths` safely changed all eight to `SET search_path = ''` without changing their bodies or grants:

- `public.check_nickname_available(text)`
- `public.get_dm_privacy(uuid)`
- `public.handle_new_user()`
- `public.has_block(uuid, uuid)`
- `public.has_match(uuid, uuid)`
- `public.has_prior_dm(uuid, uuid)`
- `public.is_group_admin(uuid)`
- `public.is_group_member(uuid)`

The Auth user-creation trigger still points to `public.handle_new_user()`. Regression test `tests/sql/063-legacy-public-definer-search-path.sql` checks the pinned search path for every public SECURITY DEFINER function, verifies service-role-only grants for these eight helpers, and confirms that the Auth trigger remains attached.
