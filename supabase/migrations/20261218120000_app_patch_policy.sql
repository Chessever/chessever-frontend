-- Forced Shorebird patches (mobile 40.6.11 and later).
--
-- Patches are silent by default: Shorebird downloads them in the background
-- and the next cold start runs them. A row here makes one patch required for
-- one store build:
--
--   platform          'android' or 'ios'
--   release_version   the Shorebird release, "<versionName>+<buildNumber>",
--                     e.g. 40.6.11+4176 (what `shorebird releases list` shows)
--   required_patch    the lowest patch number a phone on that release must
--                     run; null means silent again
--
-- A phone on that release below required_patch downloads the patch at once
-- and shows a blocking "Restart" dialog. Builds before 40.6.11 never read
-- this table. A phone that cannot read it stays silent (fail open). Store-level
-- hard updates stay with Firebase Remote Config `min_app_version`.
--
-- Writes: the mobile-patch workflow calls set_app_patch_policy with a token
-- whose SHA-256 is in app_patch_private.writers (GitHub secret
-- APP_PATCH_POLICY_TOKEN, release environment). By hand:
--   update public.app_patch_policy set required_patch = null, updated_at = now()
--    where platform = 'ios' and release_version = '40.6.11+4176';
-- docs/ci/github-actions-release.md has the rest.
--
-- Additive: one table (readable by every client, in supabase_realtime), one
-- private schema with one table, one function. Nothing existing changes.
-- Rollback: supabase/rollbacks/20261218120000_app_patch_policy_rollback.sql

begin;

create table public.app_patch_policy (
  platform text not null check (platform in ('android', 'ios')),
  release_version text not null
    check (release_version ~ '^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$'),
  required_patch integer check (required_patch is null or required_patch >= 1),
  note text check (note is null or length(note) <= 500),
  updated_at timestamptz not null default now(),
  updated_by text,
  primary key (platform, release_version)
);

comment on table public.app_patch_policy is
  'Forced Shorebird patches: phones on (platform, release_version) below required_patch must restart into it. Null = silent.';

alter table public.app_patch_policy enable row level security;
revoke all on public.app_patch_policy from public, anon, authenticated;
grant select on public.app_patch_policy to anon, authenticated;
grant select, insert, update, delete on public.app_patch_policy to service_role;

create policy app_patch_policy_read on public.app_patch_policy
  for select to anon, authenticated using (true);

create schema if not exists app_patch_private;
revoke all on schema app_patch_private from public, anon, authenticated;

-- Holds only SHA-256 hashes of writer tokens, never a token.
create table app_patch_private.writers (
  token_sha256 text primary key check (token_sha256 ~ '^[0-9a-f]{64}$'),
  label text not null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);
alter table app_patch_private.writers enable row level security;
revoke all on app_patch_private.writers from public, anon, authenticated;

create function public.set_app_patch_policy(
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
        note = excluded.note,
        updated_at = now(),
        updated_by = excluded.updated_by
  returning p.* into v_row;
  return v_row;
end;
$$;

revoke all on function public.set_app_patch_policy(text, text, text, integer, text)
  from public;
-- Callable with the public key; the token is the authorization.
grant execute on function public.set_app_patch_policy(text, text, text, integer, text)
  to anon, authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public' and tablename = 'app_patch_policy'
     ) then
    alter publication supabase_realtime add table public.app_patch_policy;
  end if;
end;
$$;

commit;
