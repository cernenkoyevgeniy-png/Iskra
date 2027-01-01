# Iskra staging — verified technical status (31 December 2026)

This record captures read-only checks and four narrowly scoped security corrections made on the isolated staging project. It is not a production release approval.

## Target and isolation

- Project: `Iskra-staging`
- Project ref: `gukdrvrqjcffgtyzaqpn`
- Region: `eu-west-1`
- Supabase reported status: `ACTIVE_HEALTHY`
- The connected shared application project `exvtakhkwvfqhdsuajzk` was not modified.
- Production was not modified.

## Database migration state

The Supabase migration listing returned **123 applied migration entries**, latest:

- `20261231040000_fix_sport_community_city_fallback`

The four release-candidate migrations below were applied successfully to Iskra-staging by GitHub Actions run #1254 and independently confirmed through the hosted migration history and SQL privilege checks.

The release-candidate branch adds four pending repository migrations:

- `20261231010000_revoke_legacy_cityless_profile_search`
- `20261231020000_revoke_legacy_cityless_match_cards`
- `20261231030000_revoke_legacy_cityless_recommendations`
- `20261231040000_fix_sport_community_city_fallback`

All four repository migrations are now recorded in the hosted migration history with their exact repository versions. The deployment run and independent SQL confirmation are documented below.

## Staging security hotfix: legacy profile search

A staging-only permission check found that the old three-argument function
`public.search_profiles(text, text[], integer)` still had EXECUTE permission for `authenticated`.
The current client uses the four-argument city-scoped function, but the old overload could bypass the city filter.

The following permission revocation was applied to **Iskra-staging only**:

```sql
REVOKE ALL ON FUNCTION public.search_profiles(text, text[], integer)
  FROM PUBLIC, anon, authenticated;
```

The post-deployment staging database returned these verified privileges:

| Check | Result |
|---|---:|
| anon can execute legacy three-argument function | false |
| authenticated can execute legacy three-argument function | false |
| authenticated can execute four-argument city-scoped function | true |
| anon can execute four-argument city-scoped function | false |

The corresponding repository migration was applied by the pinned CLI workflow and is recorded as `20261231010000`. The revocation is idempotent and its SQL regression checks passed on the clean local database; the hosted privilege check above confirms the deployed state.


## Staging security hotfix: legacy city-less sports partner cards

A read-only privilege check found that the old one-argument function
`public.get_match_cards(integer)` remained executable by `authenticated`.
Its private implementation has no city predicate, while the current client
uses the two-argument city-scoped function.

The one-argument RPC was revoked on **Iskra-staging only**:

```sql
REVOKE ALL ON FUNCTION public.get_match_cards(integer)
  FROM PUBLIC, anon, authenticated;
```

A post-change privilege check confirmed:

| Check | Result |
|---|---:|
| anon can execute legacy one-argument RPC | false |
| authenticated can execute legacy one-argument RPC | false |
| authenticated can execute two-argument city-scoped RPC | true |
| anon can execute two-argument city-scoped RPC | false |

The repository migration `20261231020000` was applied and is recorded in hosted migration history. Its SQL regression checks passed on the clean local database; the hosted privilege check above confirms the deployed state.



## Staging security hotfix: legacy city-less recommendations

A read-only privilege and function-definition audit found that
`public.list_recommended(integer)` remained executable by `authenticated`.
Its private implementation has no city predicate; the current client uses the
two-argument city-scoped RPC.

The one-argument RPC was revoked on **Iskra-staging only**:

```sql
REVOKE ALL ON FUNCTION public.list_recommended(integer)
  FROM PUBLIC, anon, authenticated;
```

The post-change privilege check confirmed:

| Check | Result |
|---|---:|
| anon can execute legacy one-argument RPC | false |
| authenticated can execute legacy one-argument RPC | false |
| authenticated can execute two-argument city-scoped RPC | true |
| anon can execute two-argument city-scoped RPC | false |

The repository migration `20261231030000` was applied and is recorded in hosted migration history. Its SQL regression checks passed on the clean local database; the hosted privilege check above confirms the deployed state.



## Staging security hotfix: null-city public community discovery

A function-definition audit found that
`private.iskra_rpc_search_sport_communities(...)` treated a NULL or blank
`p_city` as “all cities”. A caller could therefore omit the city parameter
and receive public sports communities outside the caller's city.

The staging helper now reads the authenticated caller's profile city and uses
it whenever `p_city` is NULL or blank. The result query always applies an
equality predicate; there is no `v_city IS NULL OR ...` global bypass.

The post-change staging verification returned:

| Check | Result |
|---|---:|
| authenticated can execute public wrapper | true |
| anon can execute public wrapper | false |
| authenticated can execute private helper | true |
| anon can execute private helper | false |
| helper falls back to caller city | true |
| global NULL bypass remains | false |

The repository migration `20261231040000` was applied and is recorded in hosted migration history. The hosted helper definition confirms it falls back to the caller's city and always applies the exact city equality predicate; the former global NULL bypass is absent.


## Edge Functions and safety controls

The hosted Edge Function listing returned:

- `delete-account`: ACTIVE, version 1, JWT verification enabled.
- `dispatch-moderation-alerts`: ACTIVE, version 1, JWT verification enabled. It is deployed in fail-closed mode: until a webhook URL, 32+ character signing secret, and exact hostname allow-list are configured, it returns `503` before claiming any outbox events. It has not been connected to an external receiver.

The safety configuration row currently reports:

- `operator_verified = false`
- `publishing_enabled = false`
- no operator configured

The safety-staff assignment ledger, moderation alert outbox, and chat-safety flag table were empty in the staging schema listing. No adult safety roles were appointed by this work.

## Supabase advisors

The staging advisor checks completed. No warning- or critical-severity findings were returned. Informational findings included 27 tables with RLS enabled and no policies, 15 unindexed foreign keys, and 64 unused-index notices.

The no-policy tables are intentionally deny-by-default for several private or unpublished features; do not add broad policies just to silence the advisor. Unused-index notices are not grounds for dropping indexes from an empty staging database.

## Still not validated

- The four repository migrations have been applied and verified on staging; hosted two-account acceptance is still pending.
- No hosted two-account integration was run; disposable adult-controlled staging test accounts are not configured.
- The moderation-alert dispatcher is deployed with JWT verification but has no approved receiver or webhook secrets; delivery remains disabled and the function fails closed.
- SMTP/recovery delivery and the account-deletion browser-origin path have not been acceptance-tested end to end.
- Backup/restore has not been tested.
- Adult safeguarding appointments and independent legal/privacy sign-off remain outstanding.

**Release decision: NO-GO.** Keep public signup and match/event publishing disabled. Local CI and this staging hotfix do not establish production readiness.


## Controlled migration deployment — SUCCESS

GitHub Actions [#1254](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52990224159) completed successfully against the fixed Iskra-staging project ref `gukdrvrqjcffgtyzaqpn`.

- `verify`: **SUCCESS** — unit tests, TypeScript, lint, dependency advisory checks, production dependency audit and production build.
- `local-database`: **SUCCESS** — isolated Supabase stack started; the complete repository migration chain applied to an empty database; all SQL regression scripts and the disposable local two-account integration passed; stack shut down.
- `staging-config-audit`: **SUCCESS** — hosted Auth reports public signup disabled and the Data API rejects the unexposed `private` schema.
- `staging-migrations`: **SUCCESS** — the direct PostgreSQL pooler connection passed its fixed-target checks, dry-run, migration application and final migration listing.
- PR CI [#1255](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/52990234062) also completed **SUCCESS** for the same commit.

Independent post-deployment checks against the hosted staging database confirmed:

| Check | Result |
|---|---:|
| Applied migration history | **123** |
| Latest hosted migration | `20261231040000` |
| Legacy `search_profiles(text,text[],integer)` executable by authenticated | false |
| City-scoped four-argument profile search executable by authenticated | true |
| Legacy `get_match_cards(integer)` executable by authenticated | false |
| City-scoped two-argument match cards executable by authenticated | true |
| Legacy `list_recommended(integer)` executable by authenticated | false |
| City-scoped two-argument recommendations executable by authenticated | true |
| Sport community search executable by authenticated / anon | true / false |
| Community helper falls back to caller city | true |
| Global NULL-city bypass | absent |

The isolated Supabase project remains `ACTIVE_HEALTHY`. The connected shared project and Production were not modified.

## Remaining operational and launch blockers

- `dispatch-moderation-alerts` is now ACTIVE v1 on Iskra-staging with JWT verification enabled. It was deployed without webhook secrets and therefore remains fail-closed; no outbox events can be dispatched until an approved adult-controlled receiver and the four staging-specific GitHub secrets are configured (allowed origins, webhook URL, signing secret, exact host allow-list). The signing secret must never be pasted into chat.
- No active Safety Operator or Independent Appeal Reviewer is appointed: the staging safety assignment ledger has zero active entries for both roles. `operator_verified=false` and `publishing_enabled=false` remain in the hosted event safety config.
- No hosted two-account integration was run. It requires two separate disposable staging accounts controlled by the responsible adult owner, with the two account email/password secrets and the explicit opt-in variable. Do not reuse real users.
- SMTP/recovery delivery and the account-deletion browser-origin path have not been accepted end to end.
- Backup/restore has not been tested.
- Adult safeguarding appointments and independent legal/privacy sign-off remain outstanding.

**Release decision: NO-GO.** Keep public signup and match/event publishing disabled. Local CI and the successful staging migration are meaningful technical progress, but do not establish production readiness.


## Preview wiring and remaining acceptance — 31 December 2026

The Vercel project `iskra-audit-preview` had no Preview environment variables attached to the current PR branch. Two public, branch-specific variables have now been created and independently re-listed:

- `VITE_SUPABASE_URL` → `https://gukdrvrqjcffgtyzaqpn.supabase.co`
- `VITE_SUPABASE_ANON_KEY` → the modern public Supabase publishable key for Iskra-staging.

Both variables have target `preview` and Git branch `iskra/ui-safety-role-gating-2026-12-31` only. No Production or other branch variable was updated. These are public client configuration values, not service-role secrets. The next Preview build must be checked to confirm the generated client bundle points to Iskra-staging.

### HTTP smoke test versus browser acceptance

A read-only fetch of the Preview root returned HTTP 200 and the expected Russian ISKRA SPORT HTML shell. Security headers were present, including CSP, HSTS, X-Content-Type-Options, X-Frame-Options, Referrer-Policy and a restrictive Permissions-Policy. This is only an HTTP/static-shell check.

A real browser session has **not** been run: no isolated hosted test users are configured, and no interactive browser automation was used. Therefore sign-in, session switching, /admin role denial, groups, DMs, message realtime, match/event interactions, mobile layout, account deletion, and password recovery are still not manually accepted. Do not equate Vercel READY or HTTP 200 with end-to-end browser acceptance.

### Other remaining items that require an owner or external professional

- **Disposable hosted accounts:** the Supabase connector in this workspace cannot create Auth users, and the GitHub connector cannot write repository Actions secrets. A project owner must create two synthetic, disposable staging accounts and store their credentials only as GitHub Actions secrets; do not send passwords in chat.
- **Email:** Resend read-only inventory returned no sender domains. Existing API-key metadata was left untouched. No domain, DNS, SMTP setting, sender identity or mail delivery was created or tested. The owner must provide a domain they control and an approved sender address before DNS and SMTP setup can proceed.
- **Backups:** the available Supabase connector exposes project restore but not backup creation/listing or a logical export. No restore was attempted. The project owner must create/export the backup through the supported owner-controlled backup path and verify restoration into an isolated target.
- **External approvals:** no two adult safeguarding roles are appointed. An independent qualified lawyer has not approved the operator, localization, messenger/ORI classification, minors/guardian model, notices, retention or final documents. See [LEGAL_COUNSEL_HANDOFF_2026-12-31.md](LEGAL_COUNSEL_HANDOFF_2026-12-31.md).

**Release decision remains NO-GO.** Public registration and match/event publishing remain disabled.


## Unified activity center migration — latest staging verification, 31 December 2026

The push-only staging migration gate in CI [#1333](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/53011814714) completed successfully and applied `20261231180000_unified_activity_center`. PR CI [#1334](https://github.com/cernenkoyevgeniy-png/Iskra/actions/runs/53011822421) completed `verify`, full local migration replay, SQL regressions and `staging-config-audit` successfully; its deployment job was skipped to prevent a duplicate apply.

Post-deployment read-only checks:
- Iskra-staging remains `ACTIVE_HEALTHY`.
- Migration history: **124** applied entries; latest `20261231180000_unified_activity_center`.
- Private activity table exists, RLS enabled, zero rows, and no direct SELECT for anon/authenticated/service_role.
- Four public RPC wrappers are SECURITY INVOKER, authenticated-only; private implementations are SECURITY DEFINER with empty search path.
- All nine activity triggers are enabled.
- Supabase advisor warning-level issues: **0**.

The unified feed is in-app only. No user notification records were seeded by deployment. Hosted two-account test and interactive browser E2E remain open; no real user data was used. Keep public signup and match/event publishing disabled.


## Current read-only snapshot — 1 January 2027 (supersedes earlier counts above)

Project `gukdrvrqjcffgtyzaqpn` remains `ACTIVE_HEALTHY`. The latest independent inventory confirms:

- **127** applied migrations; latest `20270101010000_index_uncovered_foreign_keys`.
- Security, performance and health advisor checks completed; **0 warning/critical** findings.
- **28** RLS-enabled tables without policies and **85** unused-index informational notices. Do not add blanket policies or delete low-usage indexes to silence these notices.
- **0** public tables without RLS; **0** private tables with anon/authenticated browser grants; **0** no-policy public tables with browser grants.
- The hosted Data API probe returned `406 / PGRST106` for `Accept-Profile: private`; the private schema is not exposed.
- **0** SECURITY DEFINER functions executable by anon; **88** are executable by authenticated and must continue to enforce per-user/object/role restrictions. No callable definer without an explicit search path was found.
- **0** uncovered foreign-key columns after migration `20270101010000_index_uncovered_foreign_keys`.
- Both storage buckets (`avatars`, `match-media`) are private, with 2 MiB object limits and JPEG MIME restrictions.
- Hosted Auth has public signup disabled. The staging Auth user count is **0**; the safety assignment ledger has **0** active assignments; `operator_verified=false` and `publishing_enabled=false`.
- `delete-account` and `dispatch-moderation-alerts` are ACTIVE v1 with JWT verification enabled; the moderation dispatcher remains fail-closed without owner-approved webhook configuration.

This snapshot does not constitute a penetration test or end-to-end acceptance. Hosted two-account tests, interactive desktop/mobile browser tests, SMTP/recovery, backup/restore, adult safeguarding appointments and independent legal/privacy sign-off remain uncompleted. Production and the shared project were not modified.
