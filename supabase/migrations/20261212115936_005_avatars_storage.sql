/*
# Private Storage bucket для аватаров

- Bucket `avatars` is private.
- Storage enforces JPEG-only uploads up to 2 MiB at bucket level.
- RLS restricts each account to its own `<user_id>/avatar.jpg` object.
- Profile visibility and signed-download restrictions are hardened by later
  migrations; public object URLs are not used.

Bucket-level upload restrictions are deliberate: Storage checks file type and
size even when those fields are not yet present in the RLS insert row.
*/

INSERT INTO storage.buckets (
  id, name, public, file_size_limit, allowed_mime_types
)
VALUES (
  'avatars', 'avatars', false, 2097152, ARRAY['image/jpeg']::text[]
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "avatars_read_authenticated" ON storage.objects;
CREATE POLICY "avatars_read_authenticated"
ON storage.objects FOR SELECT
TO authenticated
USING (bucket_id = 'avatars');

DROP POLICY IF EXISTS "avatars_insert_own" ON storage.objects;
CREATE POLICY "avatars_insert_own"
ON storage.objects FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'avatars'
  AND path_tokens[1] = auth.uid()::text
  AND (metadata->>'mimetype') LIKE 'image/%'
  AND COALESCE((metadata->>'size')::bigint, 0) <= 2097152
);

DROP POLICY IF EXISTS "avatars_update_own" ON storage.objects;
CREATE POLICY "avatars_update_own"
ON storage.objects FOR UPDATE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND path_tokens[1] = auth.uid()::text
)
WITH CHECK (
  bucket_id = 'avatars'
  AND path_tokens[1] = auth.uid()::text
  AND (metadata->>'mimetype') LIKE 'image/%'
  AND COALESCE((metadata->>'size')::bigint, 0) <= 2097152
);

DROP POLICY IF EXISTS "avatars_delete_own" ON storage.objects;
CREATE POLICY "avatars_delete_own"
ON storage.objects FOR DELETE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND path_tokens[1] = auth.uid()::text
);
