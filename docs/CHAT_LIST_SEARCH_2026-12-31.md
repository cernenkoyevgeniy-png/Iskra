# Chat list search and filtering — 31 December 2026

## Scope

The personal Chats list now supports immediate local filtering by the other participant's nickname and the latest-message preview, plus an unread-only filter. Search is case-insensitive, normalizes Unicode and treats Russian `ё` and `е` as equivalent. Multiple terms must all match the combined searchable metadata.

## Privacy and limits

- No new network request is made by typing; the filter operates only on the current user's existing `list_conversations` result.
- Message bodies are not copied into a new index, analytics service or external search provider.
- The filter searches only the latest-message preview returned for each conversation. It does not claim to search the full message history.
- A separate server-side full-history search should only be implemented with bounded queries, explicit participant/block checks, rate limits, and navigation to the exact matching message.

## Reliability improvement

The app previously ran two independent 30-second loops for the personal unread-message badge: the unified activity counter refresher also fetched the personal unread count, while a second effect fetched it again. The duplicate polling effect has been removed. The unified refresher now resets and updates both badge states together, preserving the unknown state on query failure.

## Verification

Regression tests cover local-only filtering, Russian text normalization, unread filtering, accessible controls, empty-state recovery, and a single owner for unread counter polling. No database migration or hosted data change is required.
