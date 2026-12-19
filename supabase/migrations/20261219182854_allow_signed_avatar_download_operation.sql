DROP POLICY IF EXISTS avatars_read_visible_profiles ON storage.objects;

CREATE POLICY avatars_read_visible_profiles
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'avatars'
  AND name = path_tokens[1] || '/avatar.jpg'
  AND storage.allow_any_operation(ARRAY[
    'storage.object.sign',
    'storage.object.get_signed',
    'storage.object.get_authenticated',
    'storage.object.info_authenticated',
    'object.get_authenticated_info',
    'object.head_authenticated_info'
  ])
  AND (
    path_tokens[1] = (SELECT auth.uid())::text
    OR EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id::text = path_tokens[1]
        AND p.hidden_from_search = false
        AND NOT private.has_block(p.id, (SELECT auth.uid()))
        AND NOT private.has_block((SELECT auth.uid()), p.id)
    )
  )
);
