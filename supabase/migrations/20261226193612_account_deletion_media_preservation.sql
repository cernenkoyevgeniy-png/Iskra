-- Iskra: keep media retained for active reports and pending moderator cleanup
-- when the account that uploaded the object is deleted.
CREATE OR REPLACE FUNCTION public.list_account_deletion_protected_media_paths()
RETURNS TABLE (image_path text)
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT report.comment_image_path
  FROM public.match_comment_reports AS report
  WHERE report.comment_image_path IS NOT NULL
    AND report.comment_image_cleaned_at IS NULL
    AND report.status <> 'dismissed'

  UNION

  SELECT cleanup.image_path
  FROM private.iskra_rejected_match_image_cleanup AS cleanup
  WHERE cleanup.cleaned_at IS NULL;
$function$;

REVOKE ALL ON FUNCTION public.list_account_deletion_protected_media_paths()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.list_account_deletion_protected_media_paths()
  TO service_role;

COMMENT ON FUNCTION public.list_account_deletion_protected_media_paths()
  IS 'Service-role-only list of match-media objects that must be retained for active reports or pending adult moderation cleanup.';

NOTIFY pgrst, 'reload schema';
