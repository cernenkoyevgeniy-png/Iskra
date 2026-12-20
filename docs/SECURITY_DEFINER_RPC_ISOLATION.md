# SECURITY DEFINER RPC isolation

Date: 2026-12-20

## Change
The nine client-facing RPCs that legitimately require elevated database access were refactored into private implementation functions with the original authorization and privacy logic unchanged. Their public names now resolve to SECURITY INVOKER wrappers using an empty search_path.

Private implementation functions:
- private.iskra_rpc_accept_group_invitation
- private.iskra_rpc_get_match_cards
- private.iskra_rpc_get_profile_visible
- private.iskra_rpc_list_recommended
- private.iskra_rpc_list_reports
- private.iskra_rpc_record_swipe
- private.iskra_rpc_search_by_school
- private.iskra_rpc_search_profiles
- private.iskra_rpc_search_public_groups

Public wrappers remain the same RPC names, arguments, defaults, and return contracts. Anonymous execution is revoked; authenticated and service_role execution is retained. The private schema must remain absent from the Supabase Data API Exposed schemas. The anon role currently has no USAGE on private; authenticated retains schema usage needed by existing RLS helpers and wrappers.

## Why not convert the implementation itself to SECURITY INVOKER?
Some routines read columns intentionally withheld from authenticated users (e.g. school/grade/show_school), or perform writes that are deliberately unavailable through direct table privileges (accept invitation, create match, moderator report details). Removing elevated execution from the implementation would either break these flows or require broader table grants that could bypass field-level privacy.

## Verification
- Added tests/sql/061-private-definer-rpc-wrapper-regression.sql.
- Run the SQL regression file against the isolated staging project.
- Re-run Supabase Security Advisor; expected public SECURITY DEFINER RPC warning count: 0.
- Confirm private is not present in Data API Exposed schemas in Supabase Dashboard.

No production data or main branch changes are part of this change.
