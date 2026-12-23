ALTER TABLE private.user_activity_rate_limits
  ADD CONSTRAINT user_activity_rate_limits_user_id_fkey
  FOREIGN KEY (user_id)
  REFERENCES auth.users(id)
  ON DELETE CASCADE;