-- LOCAL FIXTURE ONLY: run in an empty disposable PostgreSQL database.
--   createdb app_patch_policy_test
--   psql -v ON_ERROR_STOP=1 -d app_patch_policy_test -f supabase/tests/app_patch_policy.sql
-- Applies the migration and its rollback with stand-in Supabase roles.
\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role;
create schema extensions;
create extension pgcrypto with schema extensions;

\ir ../migrations/20261218120000_app_patch_policy.sql
\ir ../migrations/20261218120100_app_patch_policy_writer_grant.sql

insert into app_patch_private.writers (token_sha256, label) values
  (encode(extensions.digest('good-token', 'sha256'), 'hex'), 'ci'),
  (encode(extensions.digest('old-token', 'sha256'), 'hex'), 'revoked');
update app_patch_private.writers set revoked_at = now() where label = 'revoked';

do $$
declare
  v_row public.app_patch_policy;
  v_count integer;
begin
  -- A valid token writes, and a second call updates the same row.
  v_row := public.set_app_patch_policy('good-token', 'ios', '40.6.11+4176', 2, 'urgent');
  assert v_row.required_patch = 2 and v_row.updated_by = 'ci', 'first write';
  v_row := public.set_app_patch_policy('good-token', 'ios', '40.6.11+4176', 3);
  assert v_row.required_patch = 3 and v_row.note is null, 'upsert';
  -- Null un-forces.
  v_row := public.set_app_patch_policy('good-token', 'ios', '40.6.11+4176', null);
  assert v_row.required_patch is null, 'unforce';
  select count(*) into v_count from public.app_patch_policy;
  assert v_count = 1, 'one row per platform and release';

  -- Wrong, revoked and missing tokens are refused.
  begin
    perform public.set_app_patch_policy('bad-token', 'ios', '40.6.11+4176', 9);
    raise exception 'bad token accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_app_patch_policy('old-token', 'ios', '40.6.11+4176', 9);
    raise exception 'revoked token accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_app_patch_policy(null, 'ios', '40.6.11+4176', 9);
    raise exception 'null token accepted';
  exception when insufficient_privilege then null;
  end;

  -- Shape checks.
  begin
    perform public.set_app_patch_policy('good-token', 'web', '40.6.11+4176', 1);
    raise exception 'web accepted';
  exception when check_violation then null;
  end;
  begin
    perform public.set_app_patch_policy('good-token', 'ios', '40.6.11', 1);
    raise exception 'version without build accepted';
  exception when check_violation then null;
  end;
  begin
    perform public.set_app_patch_policy('good-token', 'ios', '40.6.11+4176', 0);
    raise exception 'patch 0 accepted';
  exception when check_violation then null;
  end;
end;
$$;

-- Clients read, never write, and never see writer hashes.
set role anon;
select count(*) = 1 as anon_reads from public.app_patch_policy \gset
do $$ begin
  begin
    insert into public.app_patch_policy (platform, release_version) values ('android', '1.0.0+1');
    raise exception 'anon insert accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from app_patch_private.writers;
    raise exception 'anon read writer hashes';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.set_app_patch_policy('bad-token', 'android', '1.0.0+1', 1);
    raise exception 'anon bad token accepted';
  exception when insufficient_privilege then null;
  end;
end $$;
-- The token, not the role, authorizes a write.
select (public.set_app_patch_policy('good-token', 'android', '40.6.11+4176', 1)).required_patch = 1 as anon_token_write \gset
reset role;
\if :anon_reads
\else
  \echo 'anon could not read app_patch_policy'
  select 1/0;
\endif
\if :anon_token_write
\else
  select 1/0;
\endif

do $$ begin
  assert not has_function_privilege('authenticated',
    'public.set_app_patch_policy(text,text,text,integer,text)', 'EXECUTE'), 'authenticated cannot call it';
  assert has_function_privilege('anon',
    'public.set_app_patch_policy(text,text,text,integer,text)', 'EXECUTE'), 'anon (CI) can';
end $$;

\ir ../rollbacks/20261218120000_app_patch_policy_rollback.sql
do $$ begin
  assert to_regclass('public.app_patch_policy') is null, 'rollback drops the table';
  assert to_regnamespace('app_patch_private') is null, 'rollback drops the schema';
end $$;
\echo 'app_patch_policy: all checks passed'
