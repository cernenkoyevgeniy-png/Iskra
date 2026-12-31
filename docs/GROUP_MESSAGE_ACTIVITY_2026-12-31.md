# Group-message activity integration — 31 December 2026

## Scope

The unified Activity Center now includes a synthetic unread row for each group where the current user has unread user-authored messages. The row contains the community name, latest message timestamp, and unread-message count. It never contains message text, and it does not persist one activity record per message.

## Read-state model

- Reuses the existing `public.group_message_reads` table and its per-user RLS policy.
- Adds a user-first index for the current user's receipt lookups.
- Clients cannot insert read receipts directly. The authenticated client calls `public.mark_my_group_messages_read(uuid)`; its SECURITY INVOKER wrapper calls a private, pinned SECURITY DEFINER implementation.
- The private implementation validates the active session and current group membership, records read receipts idempotently, excludes messages sent by the current user and system messages, and only considers messages posted at or after the member's `joined_at`.
- Opening a group chat marks unread messages as read. New incoming user messages are marked while the group view is visible; the realtime fallback refresh uses the same path.
- Activity Center's single-item action opens the exact group. Mark-all includes all currently unread group messages.

## Privacy and counting

- Activity list and count are scoped to `auth.uid()` and current group membership.
- Unread messages are aggregated into one row per group, so the global unread badge counts conversations while the row badge shows the number of messages.
- Neither `group_messages.body` nor report evidence, moderation notes, or other message payload is copied into activity rows.
- Messages older than a member's current `joined_at` are not shown as unread if they predate joining.

## Verification boundary

The migration and regression tests are committed to the existing draft PR. The staging migration must pass the complete CI verification and the pinned Iskra-staging migration job before this feature is considered deployed. No Production or shared Supabase project change is authorized by this change. Hosted two-account and interactive browser acceptance remain separate release gates.
