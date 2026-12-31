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

The Supabase migration listing returned 119 applied migration entries, latest:

- `20261228000800_repair_group_invitation_lifecycle`

The release-candidate branch adds four pending repository migrations:

- `20261231010000_revoke_legacy_cityless_profile_search`
- `20261231020000_revoke_legacy_cityless_match_cards`
- `20261231030000_revoke_legacy_cityless_recommendations`
- `20261231040000_fix_sport_community_city_fallback`

None of these repository migrations is yet recorded in the staging migration history. The normal pinned Supabase CLI deployment must still apply all four and record their repository versions.

## Staging security hotfix: legacy profile search

A staging-only permission check found that the old three-argument function
`public.search_profiles(text, text[], integer)` still had EXECUTE permission for `authenticated`.
The current client uses the four-argument city-scoped function, but the old overload could bypass the city filter.

The following permission revocation was applied to **Iskra-staging only**:

```sql
REVOKE ALL ON FUNCTION public.search_profiles(text, text[], integer)
  FROM PUBLIC, anon, authenticated;
```

The staging database then returned these verified privileges:

| Check | Result |
|---|---:|
| anon can execute legacy three-argument function | false |
| authenticated can execute legacy three-argument function | false |
| authenticated can execute four-argument city-scoped function | true |
| anon can execute four-argument city-scoped function | false |

The corresponding repository migration contains the same revocation and regression checks. Because the staging correction was executed as a direct, narrowly scoped SQL hotfix, it has **not** been recorded as a repository migration yet. Applying the pending migration through the pinned CLI workflow remains required; the revocation is idempotent and the migration verifies the expected privileges.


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

The new repository migration repeats and verifies the permission change. As with
the profile-search hotfix above, this direct staging correction is not recorded
in migration history until the pinned Supabase CLI workflow applies the
corresponding repository migration.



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

The corresponding repository migration repeats and verifies the change. The
staging correction is not recorded in migration history until the pinned
Supabase CLI workflow applies the migration normally.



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

The new repository migration repeats and verifies the hotfix. As with the
three permission revocations above, this direct staging correction is not
recorded in migration history until the pinned Supabase CLI applies all four
pending repository migrations and records their exact versions.


## Edge Functions and safety controls

The hosted Edge Function listing returned:

- `delete-account`: ACTIVE, version 1, JWT verification enabled.
- `dispatch-moderation-alerts`: not deployed.

The safety configuration row currently reports:

- `operator_verified = false`
- `publishing_enabled = false`
- no operator configured

The safety-staff assignment ledger, moderation alert outbox, and chat-safety flag table were empty in the staging schema listing. No adult safety roles were appointed by this work.

## Supabase advisors

The staging advisor checks completed. No warning- or critical-severity findings were returned. Informational findings included 27 tables with RLS enabled and no policies, 15 unindexed foreign keys, and 64 unused-index notices.

The no-policy tables are intentionally deny-by-default for several private or unpublished features; do not add broad policies just to silence the advisor. Unused-index notices are not grounds for dropping indexes from an empty staging database.

## Still not validated

- The pending repository migration has not yet been applied through the pinned Supabase CLI workflow.
- No hosted two-account integration was run; disposable adult-controlled staging test accounts are not configured.
- The moderation-alert dispatcher has no approved receiver or secrets and remains undeployed.
- SMTP/recovery delivery and the account-deletion browser-origin path have not been acceptance-tested end to end.
- Backup/restore has not been tested.
- Adult safeguarding appointments and independent legal/privacy sign-off remain outstanding.

**Release decision: NO-GO.** Keep public signup and match/event publishing disabled. Local CI and this staging hotfix do not establish production readiness.


## Controlled migration deployment — direct staging database connection

The first migration-only gate (#1244) failed before `supabase db push` because
`supabase link` required the separate `project_admin_read` API permission.
The migration gate has now been changed to avoid that API call entirely.

The revised job:
- requires only the staging database password secret
  `ISKRA_STAGING_DB_PASSWORD`;
- constructs the PostgreSQL URL using the fixed project ref
  `gukdrvrqjcffgtyzaqpn`, the `eu-west-1` session pooler hostname, and port
  `5432`;
- validates protocol, hostname, username, database path, and the exact staging
  ref before connecting;
- runs `supabase db push --dry-run`, then applies migrations with
  `supabase db push --yes`, and finally prints
  `supabase migration list`;
- does not call `supabase link`, does not require the Supabase Management API
  token, and cannot use the shared-project ref
  `exvtakhkwvfqhdsuajzk`.

GitHub Actions push run #1252 passed `verify`, `local-database`, and
`staging-config-audit` on commit
`85e2686c1cff813fed36abcc335460220449f7bd`. The direct-connection
migration deployment is the next gated step and must be considered **pending**
until its own job and the hosted migration history confirm all four versions.

Until that confirmation, the hosted migration history remains at 119 applied
versions through `20261228000800_repair_group_invitation_lifecycle`. The four
new repository migrations above are not yet recorded in hosted history. The
four restrictive SQL hotfixes documented above remain active in isolated
Iskra-staging, but are not a substitute for the versioned migration chain.

The same gate does not deploy Edge Functions or run hosted two-account tests.
Production and the shared application project remain outside the target
allow-list. No production or shared-project changes were made.
