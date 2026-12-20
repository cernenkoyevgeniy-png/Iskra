-- Require a separate, versioned personal-data consent alongside Community Rules.
-- This is applied only to the isolated Iskra test project during this task.

create table if not exists private.personal_data_consents (
  user_id uuid primary key references auth.users(id) on delete cascade,
  consent_version text not null,
  privacy_policy_version text not null,
  accepted_at timestamptz not null default now(),
  method text not null default 'signup_checkbox'
    check (method = 'signup_checkbox')
);

alter table private.personal_data_consents enable row level security;
revoke all on table private.personal_data_consents from public, anon, authenticated;

create or replace function private.enforce_community_rules_acceptance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  accepted_rules_version text;
  accepted_consent_version text;
  accepted_policy_version text;
begin
  accepted_rules_version := new.raw_user_meta_data ->> 'accepted_community_rules_version';
  accepted_consent_version := new.raw_user_meta_data ->> 'accepted_personal_data_consent_version';
  accepted_policy_version := new.raw_user_meta_data ->> 'accepted_privacy_policy_version';

  if accepted_rules_version is distinct from '1.0' then
    raise exception 'Acceptance of the current Iskra Community Rules is required'
      using errcode = '23514';
  end if;

  if accepted_consent_version is distinct from '1.0' then
    raise exception 'Separate acceptance of the Iskra personal data consent is required'
      using errcode = '23514';
  end if;

  if accepted_policy_version is distinct from '0.1' then
    raise exception 'Acknowledgement of the current Iskra privacy policy is required'
      using errcode = '23514';
  end if;

  insert into private.community_rule_acceptances (user_id, rules_version)
  values (new.id, accepted_rules_version)
  on conflict (user_id) do update
    set rules_version = excluded.rules_version,
        accepted_at = now();

  insert into private.personal_data_consents (
    user_id,
    consent_version,
    privacy_policy_version,
    method
  )
  values (
    new.id,
    accepted_consent_version,
    accepted_policy_version,
    'signup_checkbox'
  );

  return new;
end;
$$;

revoke all on function private.enforce_community_rules_acceptance() from public, anon, authenticated;
