-- Rollback of 20261222180000_app_patch_policy_rules.
-- Rows only the new version can express are deleted: phones then carry on as
-- normal. Exact rows with required_patch stay. The audit trail is dropped.
begin;

drop trigger app_patch_policy_audit on public.app_patch_policy;
drop function public.set_app_patch_rule(
  text, text, text, text, integer, timestamptz, text, text);
delete from public.app_patch_policy where mode is not null;

alter table public.app_patch_policy
  drop constraint app_patch_policy_patch_needs_release,
  drop constraint app_patch_policy_acting_only,
  drop constraint app_patch_policy_platform_check,
  drop constraint app_patch_policy_release_version_check,
  drop column mode,
  drop column min_patch,
  drop column deadline,
  drop column message,
  add constraint app_patch_policy_platform_check
    check (platform in ('android', 'ios')),
  add constraint app_patch_policy_release_version_check
    check (release_version ~ '^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$');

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
        note = excluded.note,
        updated_at = now(),
        updated_by = excluded.updated_by
  returning p.* into v_row;
  return v_row;
end;
$$;

drop function app_patch_private.record_change();
drop table app_patch_private.audit;
drop function app_patch_private.valid_target(text);
revoke usage on schema app_patch_private from service_role;

commit;
