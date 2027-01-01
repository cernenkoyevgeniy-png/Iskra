# Message history search — 31 December 2026

## Scope

The Chats area now searches message history across:
- personal/direct conversations;
- group/community conversations.

The user can choose **All**, **Personal**, or **Groups**. Search is performed in PostgreSQL with Russian full-text tokenization/stemming and GIN indexes. Results are ordered newest first, show a bounded 240-character preview, sender, conversation title and timestamp, and can be paged with a keyset cursor.

Selecting a result opens the exact direct or group conversation around the matching message. The client loads a window of up to 25 messages before and 25 after the hit. It highlights the target message and lets the user continue loading older or newer messages.

## Privacy and authorization

The public entry point is `public.search_my_messages(...)`, a SECURITY INVOKER function executable only by `authenticated`. It calls a private SECURITY DEFINER implementation with an empty `search_path`. The implementation checks `auth.uid()` and `private.is_current_user_active()` before querying.

Direct-message results are limited to messages where the current user is sender or recipient. A conversation is excluded when either participant has blocked the other. Direct messages with `deleted_at IS NOT NULL` are never indexed or returned.

Group results are limited to `message_type = 'user'` and to groups where the current user has an active membership row. System messages and messages from groups the user does not belong to are excluded.

The RPC returns only a short preview and navigation metadata. It does not create an external search index, copy message contents into an activity table, expose the private schema through the Data API, or return report evidence/moderation notes.

## Abuse and performance controls

- Query length: 2–100 characters.
- Default result page: 20; server-side maximum: 50.
- Per-user search rate limit: 60 requests per minute.
- Stable keyset pagination uses `created_at` and message UUID.
- GIN indexes cover non-deleted direct messages and user-authored group messages.
- The existing rate-limit ledger is reused; no new user-data table is created.

The indexes improve search reads but add write overhead to message inserts. Their effect should be monitored against representative traffic before wider rollout.

## Verification

- Unit tests cover the search contract, accessible controls, result navigation and the client-side context-window helpers.
- CI verifies TypeScript, lint, dependency audits and the production build.
- CI starts a fresh local Supabase stack, replays the complete migration chain from an empty database and runs every SQL regression suite.
- SQL regressions check authenticated-only execution, empty `search_path`, RLS remaining enabled, FTS indexes, block filtering in both directions, deleted/system-message exclusion, group membership isolation and cursor pagination.
- The functional SQL fixture uses synthetic accounts and a disposable group inside a transaction, then rolls everything back.

A passing local synthetic fixture is not the same as hosted two-account acceptance or signed-in browser E2E. Those remain separate release checks.

## Release boundary

This change is intended for the isolated Iskra-staging project only. The draft PR stays unmerged; Production and the shared Supabase project are not changed. Public signup and match/event publishing remain disabled.
