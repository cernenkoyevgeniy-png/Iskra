-- Reports created before the status vocabulary was standardized defaulted
-- to "open", while the moderator queue now filters by "new". Normalize these
-- existing rows and make every newly submitted report enter the new queue.
UPDATE public.reports
SET status = 'new'
WHERE status = 'open';

ALTER TABLE public.reports
  ALTER COLUMN status SET DEFAULT 'new';

NOTIFY pgrst, 'reload schema';
