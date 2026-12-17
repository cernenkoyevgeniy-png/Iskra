# Iskra — final technical preflight
**Date:** 17 December 2026  
**Branch:** `iskra/privacy-and-launch-readiness`  
**Scope:** isolated Supabase test project `exvtakhkwvfqhdsuajzk`, Vercel Preview.  
**Production:** unchanged.

## Technical result

- 52 migrations registered and applied in the isolated test project.
- CI run #244: SUCCESS for unit tests, TypeScript, lint, dependency advisory inventory, production dependency audit, and production build. Integration job SKIPPED because disposable account secrets and opt-in variable are not configured.
- Vercel Preview deployment for commit `2f8fbaedfa900d97f6077c77fc5d75df7d216ed6`: READY.
- Supabase critical findings: 0.
- RLS InitPlan and duplicate permissive policy performance warnings: cleared after migrations 051–052.
- Two rollback-only SQL regression suites passed on the test database.
- Post-test cleanup verified: no audit users/profiles/groups/reports remain; all 15 public/private tables have RLS; no anon table grants remain.

## Migrations 047–052

| Migration | Purpose |
|---|---|
| 047 | Search limits, report column privacy, avatar upload limits |
| 048 | Move internal group helpers from public to private |
| 049 | Restrict default grants for future public objects created by postgres |
| 050 | Preserve group admin succession and remove empty groups |
| 051 | Optimize RLS initplans and consolidate equivalent policies |
| 052 | Final moderator JWT initplan optimization |

## Remaining advisor findings

- 18 authenticated SECURITY DEFINER application RPC warnings. These are intentional app endpoints; database inspection confirmed fixed search_path and auth.uid() checks, with moderator role checks on moderation RPCs. These still merit independent function-by-function review; the advisor warnings are not considered resolved.
- Leaked Password Protection disabled on current Free plan.
- 3 INFO warnings for private tables with RLS enabled and no policies (deny-all by design).
- 9 unused-index INFO suggestions; no indexes removed without real workload evidence.

## External/owner blockers

1. Confirm in Supabase Dashboard → Integrations → Data API that `private` is not an exposed schema. SQL access checks alone do not prove the PostgREST allowlist.
2. Provide an owned sender domain and DNS access; configure custom SMTP and test OTP, resend, and password recovery. Resend currently has no verified domains.
3. Configure two disposable Auth test accounts and GitHub Actions secrets; run the two-account integration job and browser UI tests.
4. Execute the full delete-account E2E test on a disposable account.
5. Decide whether public avatar reads are acceptable. The `avatars` bucket remains public; uploads are restricted to JPEG/2 MiB.
6. Complete operator identity, privacy notice/consent, legal bases, retention schedule, age/guardian model, data-region review and legal approval.
7. Appoint an adult child-safety owner and trained moderation coverage, including P0 escalation and appeals.
8. Decide the production data region after legal review; the test database is in Ireland (eu-west-1).

## Release decision

**Technical Preview: READY. Public school-user launch: NO-GO.**

Do not merge this branch to `main`, deploy it to production, or use the test database for real users until the owner/legal and operational blockers are closed.
