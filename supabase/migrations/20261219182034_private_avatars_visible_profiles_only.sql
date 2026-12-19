DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'avatars') THEN
    RAISE EXCEPTION 'avatars bucket is missing';
  END IF;
  IF to_regprocedure('storage.allow_any_operation(text[])') IS NULL THEN
    RAISE EXCEPTION 'operation-aware Storage policies are not available';
  END IF;
END;
$$;

-- Convert only the known legacy public URL format. Do not silently retain
-- arbitrary external URLs or paths owned by a different profile.
UPDATE public.profiles p
SET avatar_url = p.id::text || '/avatar.jpg'
  || COALESCE(substring(p.avatar_url from '[?]v=([0-9]{1,16})$'), '')
WHERE p.avatar_url ~ '^https?://[^/]+/storage/v1/object/public/avatars/'
  AND regexp_replace(
        substring(p.avatar_url from '/storage/v1/object/public/avatars/(.+)$'),
        '[?].*$',
        ''
      ) = p.id::text || '/avatar.jpg';

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.avatar_url IS NOT NULL
      AND p.avatar_url !~ ('^' || p.id::text || '/avatar[.]jpg([?]v=[0-9]{1,16})?$')
  ) THEN
    RAISE EXCEPTION 'profiles contains an unsupported avatar_url; refusing to loosen avatar path validation';
  END IF;
END;
$$;

ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_avatar_url_path_check;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_avatar_url_path_check
  CHECK (
    avatar_url IS NULL
    OR avatar_url ~ ('^' || id::text || '/avatar[.]jpg([?]v=[0-9]{1,16})?$')
  );

-- Public bucket URLs bypass Storage RLS. Make avatar downloads private.
UPDATE storage.buckets
SET public = false
WHERE id = 'avatars';

DROP POLICY IF EXISTS avatars_read_authenticated ON storage.objects;
CREATE POLICY avatars_read_visible_profiles
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'avatars'
  AND name = path_tokens[1] || '/avatar.jpg'
  -- Allow signing and authenticated object reads, but never object.list.
  AND storage.allow_any_operation(ARRAY[
    'storage.object.sign',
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

-- Restrict writes to exactly one JPEG avatar object per user.
DROP POLICY IF EXISTS avatars_insert_own ON storage.objects;
CREATE POLICY avatars_insert_own
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND (metadata ->> 'mimetype') = 'image/jpeg'
  AND COALESCE((metadata ->> 'size')::bigint, 0) <= 2097152
  AND private.is_current_user_active()
);

DROP POLICY IF EXISTS avatars_update_own ON storage.objects;
CREATE POLICY avatars_update_own
ON storage.objects
FOR UPDATE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND private.is_current_user_active()
)
WITH CHECK (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND (metadata ->> 'mimetype') = 'image/jpeg'
  AND COALESCE((metadata ->> 'size')::bigint, 0) <= 2097152
  AND private.is_current_user_active()
);

DROP POLICY IF EXISTS avatars_delete_own ON storage.objects;
CREATE POLICY avatars_delete_own
ON storage.objects
FOR DELETE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND name = (SELECT auth.uid())::text || '/avatar.jpg'
  AND private.is_current_user_active()
);
