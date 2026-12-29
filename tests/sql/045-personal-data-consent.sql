-- Safe preflight for migration 045.
-- Run only against an isolated Iskra test project after migration 045 is applied.
-- This script creates no lasting rows: all inserts are rolled back.

begin;

do $$
declare
  rejected_id uuid := gen_random_uuid();
  accepted_id uuid := gen_random_uuid();
  rejected_without_consent boolean := false;
begin
  begin
    insert into auth.users (id, aud, role, email, raw_user_meta_data)
    values (
      rejected_id,
      'authenticated',
      'authenticated',
      'missing-consent-' || rejected_id::text || '@example.invalid',
      jsonb_build_object(
        'nickname', 'consent_miss',
        'accepted_community_rules_version', '1.0',
        'accepted_privacy_policy_version', '0.1'
      )
    );
  exception
    when check_violation then
      rejected_without_consent := true;
  end;

  if not rejected_without_consent then
    raise exception 'Expected signup without personal-data consent to be rejected';
  end if;

  insert into auth.users (id, aud, role, email, raw_user_meta_data)
  values (
    accepted_id,
    'authenticated',
    'authenticated',
    'consent-ok-' || accepted_id::text || '@example.invalid',
    jsonb_build_object(
      'nickname', 'consent_ok',
      'accepted_community_rules_version', '1.0',
      'accepted_personal_data_consent_version', '1.0',
      'accepted_privacy_policy_version', '0.1'
    )
  );

  if not exists (
    select 1
    from private.personal_data_consents
    where user_id = accepted_id
      and consent_version = '1.0'
      and privacy_policy_version = '0.1'
      and method = 'signup_checkbox'
      and accepted_at is not null
  ) then
    raise exception 'Expected server-side personal-data consent record';
  end if;

  if not exists (
    select 1
    from private.community_rule_acceptances
    where user_id = accepted_id
      and rules_version = '1.0'
      and accepted_at is not null
  ) then
    raise exception 'Expected Community Rules acceptance record';
  end if;
end;
$$;

rollback;
