# Project memory

## Product intent & audience

- **Iskra** — student social platform (Vite + React + Supabase) combining social networking and dating features.
- Core features: profiles, user search (by nickname, interests, school), matching/discovery, DMs + group chats, moderation (reports, bans, blocks), privacy controls for DMs.
- Project is in stabilization phase: full audit performed; user prioritizes security, mobile (iPhone) correctness, and not breaking existing features/data.

## Brand personality & voice

- Not explicitly established; product tone in UI is student-oriented, friendly (inferred).

## Visual design & UX direction

- Tailwind CSS + lucide-react icons throughout (per `.bolt/prompt`).
- Mobile-first shell (`AppShell`) with bottom tab navigation including a Match tab; respects iPhone safe-area (home indicator inset).
- Avatar upload supports HEIC; chat input avoids keyboard overlap issues.
- Realtime chat UX expected: live message delivery, soft-delete, read marks.

## Decisions, constraints & rationale

- Stack: React JSX, Tailwind, lucide-react, Supabase backend; `@/` path alias = `src/`. No extra UI/icon packages unless necessary.
- Database: 12 tables, all with RLS and per-verb policies. Helper security-definer functions: `has_block`, `has_match`, `has_prior_dm`, `get_dm_privacy`, `check_nickname_available`, `handle_new_user` (signup trigger), moderator functions `list_reports` / `update_report_status` (role-checked internally).
- DM privacy is user-configurable (everyone / matches / nobody), enforced server-side via RLS + helpers.
- Applied consolidated migrations: added DMs and group messages to realtime publication (was empty — live chat was broken); revoked anon/PUBLIC execute on helper functions and signup trigger; revoked profile DELETE privilege; added 12 missing FK indexes.
- Auth flow: signup with nickname-availability check, login, password reset via email link + new-password form.
- Convention: apply DB fixes via single consolidated migrations; verify each fix (advisors, rebuild, lint) before reporting success.

## Open questions & assumptions

- Remaining scale work (agreed non-blocking): pagination for ban/block lists, search, and feed; RLS policies call `auth.uid()` per-row — optimize for large user counts.
- Moderation has DB functions but no moderator UI panel yet.
- Privilege cleanup at DB level could go further (lint-level warnings remain).
- Current readiness estimate: 7.5/10; path to 9–10 = pagination, moderation panel, RLS optimization, privilege cleanup.
- Realtime requires RLS on published tables — keep that invariant when adding new tables.