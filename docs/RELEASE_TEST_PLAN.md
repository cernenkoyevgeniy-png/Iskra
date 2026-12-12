# Iskra — manual acceptance plan

This checklist is for the isolated `iskra/audit-fixes` preview only. It is not evidence that a flow has passed. Mark a case PASS only after performing it against the preview with disposable test accounts.

## Rules for the test session

- Use only fictional profiles and test email accounts. Do not enter real students' personal data.
- Do not use the production app or production database.
- Do not apply migrations 032–035 to any database until the staging project is confirmed and the migration review is complete.
- Capture the exact screen, expected result, actual result, and timestamp for each failure. Never share passwords, OTP codes, access tokens, or service keys.

## P0 — account access and session safety

- [ ] Register a new test account. Expected: after registration the app opens the email-code screen directly.
- [ ] Enter a valid code for the same email. Expected: confirmation succeeds and the authenticated profile loads.
- [ ] Enter an invalid code. Expected: clear error; account is not treated as confirmed.
- [ ] Use an expired code, request a new one once, and use only the newest code. Expected: no false success; rate-limit errors are displayed clearly.
- [ ] Register with leading/trailing spaces in the email and nickname. Expected: email is trimmed; nickname is trimmed consistently.
- [ ] Try a duplicate email and duplicate nickname. Expected: no duplicate profile; no private account-existence details are revealed.
- [ ] Sign in with the confirmed account. Refresh the browser while signed in. Expected: session and own profile remain consistent.
- [ ] Sign out and sign in as a second test user. Expected: the first user's profile never flashes or remains visible.
- [ ] Request password reset and complete the flow. Expected: only the password changes; the user returns to a valid session.
- [ ] Simulate a profile-load failure. Expected: an explicit retry and sign-out action; no endless spinner.

## P0 — privacy and access control

- [ ] With two test users, enable “hide from search” for one. Expected: the other user cannot find or open that profile through search/recommendations.
- [ ] Enable “hide from Match”. Expected: the profile does not appear in Match results.
- [ ] Keep school/class hidden. Expected: another user never receives those fields from search, recommendations, or profile RPC.
- [ ] Change DM privacy to “matches” and “none”. Expected: the server rejects disallowed first messages even if the client is bypassed.
- [ ] Block user A from user B. Test both directions. Expected: neither side can DM, view the blocked profile, invite the other, or continue accessing the conversation.
- [ ] Unblock. Expected: access returns only where the relevant privacy settings allow it.
- [ ] Open the blocked-users section. Expected: the own block rows load without requiring direct `profiles` table SELECT; a query failure must show an error, not a false empty list. Current UI identifies entries by a shortened user ID until a dedicated privacy-safe server RPC can return display names.
- [ ] Inspect network responses for profile RPCs. Expected: another user's internal privacy flags are not disclosed.
- [ ] Inspect all public tables. Expected: RLS is enabled and no cross-user reads or writes are possible.

## P1 — direct messages

- [ ] Send, receive, and refresh a direct conversation.
- [ ] Mark incoming messages as read; confirm the read state is visible only to the appropriate participants.
- [ ] Load older messages repeatedly. Expected: no duplicates or gaps, including messages with identical timestamps.
- [ ] Delete a sent message. Expected: the other participant sees the deletion marker; they cannot edit or delete the sender's message.
- [ ] As the sender, attempt to change the body of an existing message and clear `deleted_at` through a direct API request. Expected: both operations are rejected. Known gap in the current test DB trigger: sender-side body edits and undeletes are not yet blocked; treat this as a P1 release blocker until a reviewed migration fixes it.
- [ ] After blocking another user, inspect the conversation list response directly. Expected: no conversation preview or last-message body is returned for the blocked peer. Known gap: `list_conversations()` only checks one direction of the block relationship; server-side RPC fix required.
- [ ] After blocking a matched user, inspect `list_my_matches()` directly. Expected: blocked user's profile details are absent. Known gap: current SECURITY DEFINER RPC does not filter blocks; server-side RPC fix required.
- [ ] Try to access a conversation by changing the other user's ID in the client request. Expected: server rejects access.
- [ ] Trigger the per-user server rate limit. Expected: excess sends are rejected by the database, not merely hidden by the UI.

## P1 — groups

- [ ] Create a public group and find it from a second account.
- [ ] Join a public group and send/receive messages.
- [ ] Create a private group. Expected: it is not discoverable and only invited users can join.
- [ ] Invite a user, accept the invitation, and verify membership.
- [ ] Decline an invitation. Expected: the user is not added.
- [ ] Test member/admin permissions: ordinary members cannot invite, remove members, or promote themselves.
- [ ] Test removing a member and leaving a group.
- [ ] Load older group messages and test the server-side group-message rate limit.
- [ ] Test invitation flows with a block in each direction.

## P1 — reports and moderation

- [ ] Submit a report from a regular account. Expected: bounded reason text and a success/error result.
- [ ] Call the moderation RPC as a regular account. Expected: access is denied by the database.
- [ ] Open the moderation tab as a trusted moderator. Expected: only allowed report fields are returned.
- [ ] Change report status, reopen it, and add a note. Expected: status, resolution timestamp, and audit log remain consistent.
- [ ] Try an overlong note and an invalid status. Expected: server rejects both.
- [ ] Verify moderator authority comes only from trusted `app_metadata`, never editable user metadata.

## P1 — client and responsive behavior

- [ ] Check the full sign-up/sign-in/reset/verify sequence on desktop and a narrow mobile viewport.
- [ ] Press Enter in the message composer. Expected: one message is sent; Shift+Enter inserts a newline.
- [ ] Test empty messages, whitespace-only input, a 4,000-character message, a 4,001-character message, and emoji at the boundary.
- [ ] Use slow network and refresh during loading. Expected: no stale account data or duplicate message creation.
- [ ] Verify every action has visible loading, success, and error states.

## Release blockers not settled by this code branch

- Migrations 032–035 are staged in Git only; they have not been applied to a verified staging database.
- The private schema must be excluded from Supabase's exposed API schemas; its dashboard setting was not conclusively confirmed by read-only metadata checks.
- Fix and retest the P1 server-side privacy gaps in `list_conversations()` and `list_my_matches()` after blocks, plus sender edit/undelete in direct messages.
- A secure account-deletion path is not implemented. Do not launch until users can request and complete deletion safely.
- Production email delivery requires a properly configured SMTP provider and verified sender domain.
- Russian-user data residency and applicable personal-data / messaging-service obligations need a qualified legal review before a public launch.
- A real moderation rota and escalation procedure must exist before admitting school-age users.

## Result summary

| Area | Result | Evidence / issue |
|---|---|---|
| CI | PASS for app-code commit `54550c9` | Tests, typecheck, lint, dependency audit and production build all succeeded |
| Preview deployment | Not confirmed | Latest Vercel status was pending; Vercel API later returned 403 |
| Auth / email delivery | Not yet manually verified | OTP UI path updated; production delivery still requires SMTP and a real disposable-account test |
| RLS / RPC / migrations | Metadata audit completed on isolated test project; behavioral tests outstanding | m001–m035 recorded on test project; production not touched |
| DM / groups / moderation | Not yet end-to-end tested | Use two or more disposable test accounts |
| Account deletion | Blocked | Secure server-side flow missing |
| Public launch readiness | Blocked | Privacy RPC fixes, account deletion, SMTP, legal review and moderation gates |
