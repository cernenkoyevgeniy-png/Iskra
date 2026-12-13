-- Preserve moderation audit entries if a moderator account is deleted.
-- The report remains subject to its own retention/deletion policy.
ALTER TABLE public.report_logs
  ALTER COLUMN moderator_id DROP NOT NULL;

ALTER TABLE public.report_logs
  DROP CONSTRAINT report_logs_moderator_id_fkey;

ALTER TABLE public.report_logs
  ADD CONSTRAINT report_logs_moderator_id_fkey
  FOREIGN KEY (moderator_id)
  REFERENCES auth.users(id)
  ON DELETE SET NULL;
