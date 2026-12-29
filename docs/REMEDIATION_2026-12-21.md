# Iskra — remediation pass 21 December 2026

**Scope:** branch `iskra/fix-audit-findings-2026-12-21`, isolated Supabase project `exvtakhkwvfqhdsuajzk` (eu-west-1). The changes do not modify `main` or production.

## Applied to the isolated Supabase project

- Revoked `TRUNCATE`, `REFERENCES`, `TRIGGER` and `MAINTAIN` from `authenticated` on all existing public tables.
- Revoked column-level `REFERENCES` permissions from `authenticated`.
- Removed direct `UPDATE` privileges on `reports` and direct `INSERT` privileges on `report_logs`.
- Added `private.iskra_rpc_update_report_status`, a narrowly scoped `SECURITY DEFINER` function with an empty `search_path`, trusted `app_metadata.role` moderator check and atomic status-change/audit-log write.
- Kept `public.update_report_status` as a `SECURITY INVOKER` wrapper.

Post-migration read-only verification confirmed all four unnecessary table privileges are false on every public table, no direct report-update or report-log-insert column grants remain, and the public wrapper remains SECURITY INVOKER.

## Code-quality work

- Extracted the auth context hook into `src/lib/authContext.ts` so the provider module exports only a React component.
- Stabilized AuthProvider, chat and group data-loading callbacks with `useCallback` and complete effect dependencies.
- Debounced group discovery and invitation searches so queries refresh as the user types without issuing a request for every keystroke.
- Updated CI to Node 26 (matching the Vercel project setting), current checkout/setup-node major versions, and fail on any ESLint warning.

## Regression coverage

`tests/sql/064-hardened-moderation-audit-access.sql` checks the removed privileges, verifies the protected function and wrapper modes/grants, and attempts direct report mutation and audit insertion as an authenticated moderator identity. The test uses a transaction and rolls back.

## Still blocked by external owner / legal decisions

1. Confirm `private` is absent from Supabase Dashboard → API → Exposed schemas. SQL role grants do not prove the Dashboard allowlist.
2. Leaked-password protection is unavailable on the current Free plan; enablement requires a plan decision.
3. SMTP requires an owned sender domain, DNS access and real delivery tests. The connected Resend account currently has no domains.
4. Two-account integration and browser acceptance tests require disposable test identities and configured GitHub Actions secrets. CI's staging integration job is still opt-in.
5. The privacy policy, separate consent, community rules, operator identity, lawful bases, retention schedule, processing regions and minors/guardian model require a responsible adult operator and qualified legal review. Do not populate those facts with invented values.
6. Assign adult safeguarding and moderation coverage before allowing real school-age users to register.

This branch is for a protected technical preview only. No public launch, production deployment, or merge to `main` is authorized by this remediation pass.
