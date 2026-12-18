-- Rollback of 20261218120000_app_patch_policy.
-- Run with: supabase db query --linked -f supabase/rollbacks/20261218120000_app_patch_policy_rollback.sql
-- Phones that read the table fail open: with it gone, every patch is silent
-- again. Writer token hashes are dropped with their schema; revoke the GitHub
-- secret APP_PATCH_POLICY_TOKEN too.
begin;

do $$
begin
  if exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public' and tablename = 'app_patch_policy'
  ) then
    alter publication supabase_realtime drop table public.app_patch_policy;
  end if;
end;
$$;

drop function if exists public.set_app_patch_policy(text, text, text, integer, text);
drop table if exists public.app_patch_policy;
drop table if exists app_patch_private.writers;
drop schema if exists app_patch_private;

commit;
