# Iskra Sport

Iskra Sport is a sports-community web application. Its core product loop is intended to help people discover sports partners and communities, coordinate training, and communicate around shared sporting interests.

## Current release status

**Engineering Preview only — public launch is not approved.**

- New public registration is intentionally closed.
- Public match and event publication remains behind a database-controlled safety gate.
- The connected Supabase project used for preview/testing is not Production.
- A green build or test run does not replace safeguarding, legal, hosted end-to-end, or operational release approval.

See [the release-readiness checklist](docs/RELEASE_READINESS_2026-12-26.md) before changing any release setting.

## Technology

- React 18, TypeScript, and Vite
- Tailwind CSS and Lucide icons
- Supabase Auth, PostgreSQL, Row Level Security, Storage, and Edge Functions
- Vercel Preview deployments
- Node.js 26 in CI

## Local development

1. Install Node.js 26 and npm.
2. Install the locked dependencies:

   ```bash
   npm ci
   ```

3. Create an untracked `.env.local` file in the project root:

   ```dotenv
   VITE_SUPABASE_URL=https://<project-ref>.supabase.co
   VITE_SUPABASE_ANON_KEY=<publishable-or-legacy-anon-key>
   ```

   Use a dedicated development/test Supabase project. These are browser-side configuration values; never place a Supabase secret or `service_role` key in a `VITE_*` variable or commit credentials.

4. Start Vite:

   ```bash
   npm run dev
   ```

The app expects a Supabase project with the migrations in `supabase/migrations/` applied. Do not point local development at a Production database.

## Quality checks

Run the same core checks used by CI:

```bash
npm test
npm run typecheck
npm run lint -- --max-warnings=0
npm run build
```

The CI workflow also starts a fresh local Supabase database, applies the full migration chain, runs every SQL regression suite, and executes a disposable two-account client-session integration test.

The optional hosted staging integration job requires a separate staging project and two disposable test accounts. It must not be pointed at the connected preview project or at Production.

## Edge Function configuration

The `delete-account` Edge Function uses an exact origin allow-list. Configure `APP_ALLOWED_ORIGINS` in the Supabase Function environment with the canonical origin(s) for that deployment, separated by commas.

Examples of valid entries:

- `https://app.example.com`
- `https://review.example.com`
- `http://localhost:5173` for explicitly enabled local development

Do not use paths, wildcards, or short-lived Vercel deployment URLs as permanent defaults. An unset allow-list intentionally fails closed for browser-origin requests.

## Security and release boundaries

- Preserve the database-controlled adult-operator gate for in-person match/event publishing.
- Do not reopen public signup until the age/guardian model, consent and privacy materials, email delivery, moderation coverage, and hosted acceptance checks are approved.
- Keep Supabase's `private` schema out of PostgREST Exposed Schemas; verify this in the Dashboard and with negative REST tests.
- Never put service-role/secret keys in the browser bundle, Git history, or public issue comments.
- Do not apply migrations to a shared or Production database without a separately reviewed migration plan and backup/restore procedure.
- Keep this release PR in draft until operational and safeguarding gates have independently documented evidence.

## Repository map

- `src/components/` — application screens and shared UI
- `src/lib/` — Supabase client, typed services, and domain rules
- `supabase/migrations/` — ordered database migrations
- `supabase/functions/` — Edge Functions
- `tests/` — unit, integration, and SQL regression tests
- `docs/` — privacy, safety, moderation, integration, and release documentation
