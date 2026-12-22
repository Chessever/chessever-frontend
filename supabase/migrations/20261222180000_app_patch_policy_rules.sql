-- Patch rules for ranges and all releases (mobile 40.10.0 and later).
--
-- Extends public.app_patch_policy (20261218120000). New rows can cover:
--   platform          'android', 'ios' or 'all'
--   release_version   one release '40.10.0+4260', a range of build numbers
--                     '4231-4260' / '4231-' / '-4260', or '*'
--   mode              off     beats every other row: nothing is forced
--                     silent  exempts what it covers from a wider row
--                     gentle  applied by itself once the app is off screen
--                     forced  also while open, at a safe moment
--                     null    a row of the first version: required_patch
--   min_patch         lowest patch to run, exact releases only (patch numbers
--                     belong to one release); null: the newest available
--   deadline          from then on a live game no longer holds it back
--   message           replaces the prompt's words
--
-- Builds 40.6.11 to 40.9.1 read required_patch of their exact release and
-- nothing else. That column still means the same and only the old function
-- writes it, so they behave as before; new rows never reach them.
--
-- Additive: columns, wider checks, one function, one audit table. Rollback:
-- supabase/rollbacks/20261222180000_app_patch_policy_rules_rollback.sql

begin;

set local lock_timeout = '5s';

create function app_patch_private.valid_target(p text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p = '*' then true
    when p ~ '^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$' then true
    when p ~ '^[0-9]{1,9}-[0-9]{1,9}$'
      then split_part(p, '-', 1)::int <= split_part(p, '-', 2)::int
    when p ~ '^([0-9]{1,9}-|-[0-9]{1,9})$' then true
    else false
  end;
$$;

alter table public.app_patch_policy
  drop constraint app_patch_policy_platform_check,
  drop constraint app_patch_policy_release_version_check,
  add column mode text
    check (mode in ('off', 'silent', 'gentle', 'forced')),
  add column min_patch integer check (min_patch >= 1),
  add column deadline timestamptz,
  add column message text check (length(message) between 1 and 200),
  add constraint app_patch_policy_platform_check
    check (platform in ('android', 'ios', 'all')),
  add constraint app_patch_policy_release_version_check
    check (app_patch_private.valid_target(release_version)),
  add constraint app_patch_policy_patch_needs_release
    check ((min_patch is null and required_patch is null)
           or (release_version like '%+%' and platform <> 'all')),
  add constraint app_patch_policy_acting_only
    check ((min_patch is null and deadline is null and message is null)
           or mode in ('gentle', 'forced'));

-- The checks run as whoever writes the row.
grant usage on schema app_patch_private to service_role;
grant execute on function app_patch_private.valid_target(text) to service_role;

create table app_patch_private.audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  db_role text not null default session_user,
  action text not null,
  before jsonb,
  after jsonb
);
alter table app_patch_private.audit enable row level security;
revoke all on app_patch_private.audit from public, anon, authenticated;

create function app_patch_private.record_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into app_patch_private.audit (action, before, after)
  values (
    lower(tg_op),
    case when tg_op <> 'INSERT' then to_jsonb(old) end,
    case when tg_op <> 'DELETE' then to_jsonb(new) end
  );
  return null;
end;
$$;
revoke all on function app_patch_private.record_change() from public;

create trigger app_patch_policy_audit
  after insert or update or delete on public.app_patch_policy
  for each row execute function app_patch_private.record_change();

-- One writer for every new rule. p_mode null removes the row.
create function public.set_app_patch_rule(
  p_token text,
  p_platform text,
  p_target text,
  p_mode text,
  p_min_patch integer default null,
  p_deadline timestamptz default null,
  p_message text default null,
  p_note text default null
)
returns setof public.app_patch_policy
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_writer text;
begin
  select w.label into v_writer
    from app_patch_private.writers w
   where w.revoked_at is null
     and w.token_sha256 = encode(
       extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex');
  if v_writer is null then
    raise exception 'app patch policy: not authorized' using errcode = '42501';
  end if;

  if p_mode is null then
    -- Who removed it, for the audit row the delete writes.
    update public.app_patch_policy
       set updated_by = v_writer, updated_at = now(), note = p_note
     where platform = p_platform and release_version = p_target;
    return query
      delete from public.app_patch_policy
       where platform = p_platform and release_version = p_target
      returning *;
    return;
  end if;

  -- required_patch goes: builds before 40.10.0 obey it alone, and a rule that
  -- replaces an old force must not leave it running there.
  return query
    insert into public.app_patch_policy as p
      (platform, release_version, required_patch, mode, min_patch, deadline,
       message, note, updated_at, updated_by)
    values
      (p_platform, p_target, null, p_mode, p_min_patch, p_deadline,
       nullif(btrim(p_message), ''), p_note, now(), v_writer)
    on conflict (platform, release_version) do update
      set required_patch = null,
          mode = excluded.mode,
          min_patch = excluded.min_patch,
          deadline = excluded.deadline,
          message = excluded.message,
          note = excluded.note,
          updated_at = now(),
          updated_by = excluded.updated_by
    returning p.*;
end;
$$;

revoke all on function public.set_app_patch_rule(
  text, text, text, text, integer, timestamptz, text, text)
  from public, authenticated;
-- Callable with the public key; the token is the authorization, as for
-- set_app_patch_policy.
grant execute on function public.set_app_patch_rule(
  text, text, text, text, integer, timestamptz, text, text)
  to anon, service_role;

-- The first function keeps its signature and meaning. It now also clears a
-- rule on the same row, so both generations of the app read one answer.
create or replace function public.set_app_patch_policy(
  p_token text,
  p_platform text,
  p_release_version text,
  p_required_patch integer,
  p_note text default null
)
returns public.app_patch_policy
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_writer text;
  v_row public.app_patch_policy;
begin
  select w.label into v_writer
    from app_patch_private.writers w
   where w.revoked_at is null
     and w.token_sha256 = encode(
       extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex');
  if v_writer is null then
    raise exception 'app patch policy: not authorized' using errcode = '42501';
  end if;

  insert into public.app_patch_policy as p
    (platform, release_version, required_patch, note, updated_at, updated_by)
  values
    (p_platform, p_release_version, p_required_patch, p_note, now(), v_writer)
  on conflict (platform, release_version) do update
    set required_patch = excluded.required_patch,
        mode = null,
        min_patch = null,
        deadline = null,
        message = null,
        note = excluded.note,
        updated_at = now(),
        updated_by = excluded.updated_by
  returning p.* into v_row;
  return v_row;
end;
$$;

commit;
