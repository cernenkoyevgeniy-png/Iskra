-- Give users a durable way to retry deletion of unreferenced media after a failed
-- comment or cover attachment. Paths are re-discovered from Storage, so UI state
-- loss or a page reload does not strand an orphaned upload.
CREATE OR REPLACE FUNCTION private.iskra_rpc_list_my_orphaned_match_media(
  p_limit integer DEFAULT 100
)
RETURNS TABLE (
  image_path text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  me uuid := auth.uid();
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 100), 1), 100);
BEGIN
  IF me IS NULL OR NOT private.is_current_user_active() THEN
    RAISE EXCEPTION 'Не авторизован';
  END IF;

  RETURN QUERY
  SELECT o.name, o.created_at
  FROM storage.objects o
  WHERE o.bucket_id = 'match-media'
    AND o.owner_id = me::text
    AND NOT EXISTS (
      SELECT 1 FROM public.events e WHERE e.image_path = o.name
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.match_comments mc WHERE mc.image_path = o.name
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.match_comment_reports r
      WHERE r.comment_image_path = o.name
        AND r.comment_image_cleaned_at IS NULL
        AND r.status <> 'dismissed'
    )
    AND NOT EXISTS (
      SELECT 1
      FROM private.iskra_rejected_match_image_cleanup q
      WHERE q.image_path = o.name
        AND q.cleaned_at IS NULL
    )
  ORDER BY o.created_at ASC, o.name ASC
  LIMIT v_limit;
END;
$function$;

CREATE OR REPLACE FUNCTION public.list_my_orphaned_match_media(
  p_limit integer DEFAULT 100
)
RETURNS TABLE (
  image_path text,
  created_at timestamptz
)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $wrapper$
  SELECT * FROM private.iskra_rpc_list_my_orphaned_match_media(p_limit);
$wrapper$;

REVOKE ALL ON FUNCTION private.iskra_rpc_list_my_orphaned_match_media(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.iskra_rpc_list_my_orphaned_match_media(integer) TO authenticated;
REVOKE ALL ON FUNCTION public.list_my_orphaned_match_media(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_orphaned_match_media(integer) TO authenticated;

NOTIFY pgrst, 'reload schema';
