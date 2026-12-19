-- Regression checks for private, visibility-scoped profile avatars.
-- Run against an isolated Supabase test project. This test is read-only and rolls back.
BEGIN;

DO $$
DECLARE
  v_bucket_public boolean;
  v_read_policy text;
  v_insert_policy text;
  v_update_policy text;
  v_delete_policy text;
BEGIN
  SELECT public INTO v_bucket_public
  FROM storage.buckets
  WHERE id = 'avatars';

  IF v_bucket_public IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'avatars bucket must be private';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_avatar_url_path_check'
  ) THEN
    RAISE EXCEPTION 'profiles avatar path constraint is missing';
  END IF;

  SELECT qual INTO v_read_policy
  FROM pg_policies
  WHERE schemaname = 'storage'
    AND tablename = 'objects'
    AND policyname = 'avatars_read_visible_profiles';

  IF v_read_policy IS NULL
     OR position('allow_any_operation' in v_read_policy) = 0
     OR position('private.has_block' in v_read_policy) = 0
     OR position('hidden_from_search' in v_read_policy) = 0
     OR position('object.list' in v_read_policy) > 0 THEN
    RAISE EXCEPTION 'avatar read policy is missing visibility or operation scoping';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'avatars_read_authenticated'
  ) THEN
    RAISE EXCEPTION 'the old broad avatar read policy must be removed';
  END IF;

  SELECT with_check INTO v_insert_policy
  FROM pg_policies
  WHERE schemaname = 'storage'
    AND tablename = 'objects'
    AND policyname = 'avatars_insert_own';
  IF v_insert_policy IS NULL
     OR position('/avatar.jpg' in v_insert_policy) = 0
     OR position('image/jpeg' in v_insert_policy) = 0
     OR position('2097152' in v_insert_policy) = 0 THEN
    RAISE EXCEPTION 'avatar insert policy is not sufficiently restricted';
  END IF;

  SELECT qual INTO v_update_policy
  FROM pg_policies
  WHERE schemaname = 'storage'
    AND tablename = 'objects'
    AND policyname = 'avatars_update_own';
  IF v_update_policy IS NULL OR position('/avatar.jpg' in v_update_policy) = 0 THEN
    RAISE EXCEPTION 'avatar update policy is not path-restricted';
  END IF;

  SELECT qual INTO v_delete_policy
  FROM pg_policies
  WHERE schemaname = 'storage'
    AND tablename = 'objects'
    AND policyname = 'avatars_delete_own';
  IF v_delete_policy IS NULL OR position('/avatar.jpg' in v_delete_policy) = 0 THEN
    RAISE EXCEPTION 'avatar delete policy is not path-restricted';
  END IF;

  IF has_function_privilege('anon', 'private.has_block(uuid,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must not execute private block helper';
  END IF;
END;
$$;

ROLLBACK;
