-- Require explicit acceptance of the current Community Rules for every new Auth user.
-- The server records the accepted version and database timestamp in the private schema.

create table if not exists private.community_rule_acceptances (
  user_id uuid primary key references auth.users(id) on delete cascade,
  rules_version text not null,
  accepted_at timestamptz not null default now()
);

alter table private.community_rule_acceptances enable row level security;
revoke all on table private.community_rule_acceptances from public, anon, authenticated;

create or replace function private.enforce_community_rules_acceptance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  accepted_version text;
begin
  accepted_version := new.raw_user_meta_data ->> 'accepted_community_rules_version';

  if accepted_version is distinct from '1.0' then
    raise exception 'Acceptance of the current Iskra Community Rules is required'
      using errcode = '23514';
  end if;

  insert into private.community_rule_acceptances (user_id, rules_version)
  values (new.id, accepted_version);

  return new;
end;
$$;

revoke all on function private.enforce_community_rules_acceptance() from public, anon, authenticated;

drop trigger if exists enforce_community_rules_acceptance on auth.users;
create trigger enforce_community_rules_acceptance
  after insert on auth.users
  for each row
  execute function private.enforce_community_rules_acceptance();
