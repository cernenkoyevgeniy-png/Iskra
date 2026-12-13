-- Ensure account deletion removes retained per-user rate-limit metadata too.
-- This table is private and not directly accessible to client roles.
ALTER TABLE private.user_activity_rate_limits
  ADD CONSTRAINT user_activity_rate_limits_user_id_fkey
  FOREIGN KEY (user_id)
  REFERENCES auth.users(id)
  ON DELETE CASCADE;
