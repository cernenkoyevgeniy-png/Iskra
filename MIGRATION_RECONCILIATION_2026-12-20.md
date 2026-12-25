# Migration history reconciliation — 25 December 2026

## Confirmed remote baseline

The connected Supabase test project `exvtakhkwvfqhdsuajzk` reported **77 applied migration records** on 25 December 2026. Comparing its exact version IDs with the repository's `iskra/audit-fixes` history showed a one-to-one 77/77 baseline.

The `iskra/visual-polish-2026-12-24` feature branch had drifted from that baseline: three already-applied files had been renamed to later timestamps, and four already-applied migrations were missing from its tree. This branch now restores the four files and uses the exact versions recorded by Supabase:

- `20261221205629_adjust_chat_rate_limits.sql`
- `20261221205721_fix_group_creator_exit_order.sql`
- `20261221205956_enforce_group_creator_successor.sql`
- `20261223200440_055_remove_school_data_from_discovery.sql`
- `20261223200716_056_block_school_profile_fields.sql`
- `20261223201428_057_case_insensitive_nickname_unique.sql`
- `20261223202438_058_remove_duplicate_nickname_index.sql`

The first three SQL bodies were SHA-identical to the files previously stored under the later local names. The four restored files were copied from the repository branch whose 77 migration names and version IDs matched the connected project's migration ledger.

## Pending branch migrations

The branch contains **20 additional migrations** after the applied baseline. Their filenames have been moved to versions later than `20261223202438`, preserving their intended order:

- Group ownership and existing-relationship privacy fixes.
- School/class discovery shutdown, safe blocked-user list and moderator report counter.
- Moscow city fields and supervised event infrastructure.
- Match board, comments, private image storage, reporting, image moderation, upload quotas, cleanup and active-account guards.

These 20 migrations are committed as pending source files only. They are **not** present in the connected Supabase migration ledger and have **not** been applied to any database in this work.

## Additional privacy correction

The post-baseline existing-relationship migration keeps a profile reachable through an existing direct-message, match or pending-invitation relationship after discovery is disabled. It now always returns `school = NULL`, `grade = NULL` and `show_school = false`. It does not undo the baseline's school-data removal.

The profile editor and client profile types no longer submit or expose school/class fields. This also prevents a normal profile update from failing on the database's revoked school-column write privileges.

## Safety and verification

- The connected Supabase database was only inspected with read-only queries.
- No migration was applied, no schema/table/function was changed and no user row was modified.
- The connected database currently has no `public.events`, `public.match_comments` or `private.event_safety_config` tables. The event/match UI therefore remains a Preview/code feature until the pending migrations are tested on an isolated staging database.
- Do not run `supabase db push` against the connected project as a shortcut. First verify `supabase migration list` shows the 77 remote versions aligned with the 77 baseline files, then use a disposable staging database to apply and test the 20 pending migrations in order.
- SQL regression files are source artifacts; they are not proof that the migrations ran successfully. They must be executed in an isolated staging environment before any release decision.
- Public match publishing must remain disabled until a trusted adult operator is independently assigned and verified by the database owner.
