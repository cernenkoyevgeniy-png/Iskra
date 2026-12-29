-- Index foreign-key columns introduced by Iskra Sport.
-- These indexes support joins and avoid full scans when referenced Auth/event
-- rows are updated or deleted. Partial indexes exclude nullable FK values.

CREATE INDEX IF NOT EXISTS event_safety_config_operator_user_id_idx
  ON private.event_safety_config (operator_user_id)
  WHERE operator_user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS iskra_rejected_match_image_cleanup_cleaned_by_idx
  ON private.iskra_rejected_match_image_cleanup (cleaned_by)
  WHERE cleaned_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS iskra_rejected_match_image_cleanup_requested_by_idx
  ON private.iskra_rejected_match_image_cleanup (requested_by)
  WHERE requested_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS event_moderation_logs_event_id_idx
  ON public.event_moderation_logs (event_id);

CREATE INDEX IF NOT EXISTS event_moderation_logs_moderator_id_idx
  ON public.event_moderation_logs (moderator_id)
  WHERE moderator_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS event_registrations_user_id_idx
  ON public.event_registrations (user_id);

CREATE INDEX IF NOT EXISTS events_created_by_idx
  ON public.events (created_by);

CREATE INDEX IF NOT EXISTS events_reviewed_by_idx
  ON public.events (reviewed_by)
  WHERE reviewed_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS match_comment_image_moderation_logs_comment_id_idx
  ON public.match_comment_image_moderation_logs (comment_id);

CREATE INDEX IF NOT EXISTS match_comment_image_moderation_logs_moderator_id_idx
  ON public.match_comment_image_moderation_logs (moderator_id)
  WHERE moderator_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS match_comment_report_logs_moderator_id_idx
  ON public.match_comment_report_logs (moderator_id)
  WHERE moderator_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS match_comment_report_logs_report_id_idx
  ON public.match_comment_report_logs (report_id);

CREATE INDEX IF NOT EXISTS match_comment_reports_moderator_id_idx
  ON public.match_comment_reports (moderator_id)
  WHERE moderator_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS match_comments_image_reviewed_by_idx
  ON public.match_comments (image_reviewed_by)
  WHERE image_reviewed_by IS NOT NULL;

NOTIFY pgrst, 'reload schema';
