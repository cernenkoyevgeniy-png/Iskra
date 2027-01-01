-- ISKRA 20270101010000: cover nullable foreign keys used by account cleanup,
-- appeal/audit relationships and restricted moderation history.
-- Partial indexes omit NULLs while preserving FK SET NULL lookup performance.

CREATE INDEX IF NOT EXISTS account_enforcement_appeals_applicant_id_idx
  ON private.account_enforcement_appeals (applicant_id)
  WHERE applicant_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS account_enforcement_appeals_reviewer_id_idx
  ON private.account_enforcement_appeals (reviewer_id)
  WHERE reviewer_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS account_enforcement_audit_actor_id_idx
  ON private.account_enforcement_audit (actor_id)
  WHERE actor_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS account_enforcement_audit_appeal_id_idx
  ON private.account_enforcement_audit (appeal_id)
  WHERE appeal_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS account_enforcement_audit_enforcement_id_idx
  ON private.account_enforcement_audit (enforcement_id)
  WHERE enforcement_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS account_enforcements_moderator_id_idx
  ON private.account_enforcements (moderator_id)
  WHERE moderator_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS account_safety_reviewers_appointed_by_idx
  ON private.account_safety_reviewers (appointed_by)
  WHERE appointed_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS chat_safety_flag_audit_actor_id_idx
  ON private.chat_safety_flag_audit (actor_id)
  WHERE actor_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS chat_safety_flag_audit_flag_id_idx
  ON private.chat_safety_flag_audit (flag_id)
  WHERE flag_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS chat_safety_flags_author_id_idx
  ON private.chat_safety_flags (author_id)
  WHERE author_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS chat_safety_flags_group_id_idx
  ON private.chat_safety_flags (group_id)
  WHERE group_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS chat_safety_flags_reviewer_id_idx
  ON private.chat_safety_flags (reviewer_id)
  WHERE reviewer_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS user_activity_notifications_actor_id_idx
  ON private.user_activity_notifications (actor_id)
  WHERE actor_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS message_reports_group_id_idx
  ON public.message_reports (group_id)
  WHERE group_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS message_reports_message_author_id_idx
  ON public.message_reports (message_author_id)
  WHERE message_author_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS message_reports_moderator_id_idx
  ON public.message_reports (moderator_id)
  WHERE moderator_id IS NOT NULL;
