-- LOCAL FIXTURE ONLY: run in an empty disposable PostgreSQL cluster.
--   createdb app_patch_rules_test
--   psql -v ON_ERROR_STOP=1 -d app_patch_rules_test -f supabase/tests/app_patch_policy_rules.sql
\set ON_ERROR_STOP on
create role anon;
create role authenticated;
create role service_role bypassrls;
create schema extensions;
create extension pgcrypto with schema extensions;
create publication supabase_realtime;

\ir ../migrations/20261218120000_app_patch_policy.sql
\ir ../migrations/20261218120100_app_patch_policy_writer_grant.sql
insert into app_patch_private.writers (token_sha256, label)
  values (encode(extensions.digest('good', 'sha256'), 'hex'), 'ci');
-- A row from before the migration survives it untouched.
select public.set_app_patch_policy('good', 'ios', '40.9.1+4232', 2);
\ir ../migrations/20261222180000_app_patch_policy_rules.sql

create function pg_temp.refused(p_sql text, p_state text) returns void
language plpgsql as $$
begin
  execute p_sql;
  raise exception 'accepted: %', p_sql using errcode = 'P0099';
exception when others then
  if sqlstate <> p_state then raise; end if;
end $$;

do $$
declare
  v public.app_patch_policy;
  bad text;
begin
  select * into v from public.app_patch_policy;
  assert v.required_patch = 2 and v.mode is null, 'old row kept';

  -- Every shape of target.
  perform public.set_app_patch_rule('good', 'all', '*', 'gentle');
  perform public.set_app_patch_rule('good', 'android', '4231-4260', 'forced',
    null, now() + interval '2 hours', ' Please update ', 'why');
  perform public.set_app_patch_rule('good', 'ios', '4231-', 'silent');
  perform public.set_app_patch_rule('good', 'ios', '-4231', 'silent');
  perform public.set_app_patch_rule('good', 'ios', '40.10.0+4260', 'forced', 3);
  select * into v from public.app_patch_policy where release_version = '4231-4260';
  assert v.message = 'Please update' and v.updated_by = 'ci', 'fields stored';

  foreach bad in array array['', '-', '4260-4231', '40.10.0', '4231', '**', 'latest', '9999999999-'] loop
    perform pg_temp.refused(format(
      'select public.set_app_patch_rule(''good'', ''ios'', %L, ''forced'')', bad), '23514');
  end loop;
  -- A patch number belongs to one release on one platform.
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','ios','*','forced',2)$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','ios','4231-','forced',2)$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','all','40.10.0+4260','forced',2)$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','ios','40.10.0+4260','forced',0)$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','ios','*','now')$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','web','*','forced')$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('good','ios','*','off',null,now())$q$, '23514');
  perform pg_temp.refused($q$select public.set_app_patch_rule('bad','ios','*','off')$q$, '42501');
  perform pg_temp.refused($q$select public.set_app_patch_rule(null,'ios','*','off')$q$, '42501');

  -- A new rule ends an old force, and the old function ends a new rule.
  perform public.set_app_patch_rule('good', 'ios', '40.9.1+4232', 'gentle');
  select * into v from public.app_patch_policy where release_version = '40.9.1+4232';
  assert v.required_patch is null and v.mode = 'gentle', 'rule replaces force';
  v := public.set_app_patch_policy('good', 'ios', '40.9.1+4232', 4);
  assert v.required_patch = 4 and v.mode is null, 'force replaces rule';

  -- Removing, twice.
  assert (select count(*) from public.set_app_patch_rule('good','all','*',null)) = 1;
  assert (select count(*) from public.set_app_patch_rule('good','all','*',null)) = 0;
  assert not exists (select 1 from public.app_patch_policy where release_version = '*');
  assert (select count(*) from app_patch_private.audit where action = 'delete'
            and before->>'updated_by' = 'ci') = 1, 'removal is on record';
end $$;

-- What a build from 40.6.11 to 40.9.1 asks, as the public role.
set role anon;
do $$ begin
  assert (select count(*) from public.app_patch_policy
           where platform = 'ios' and release_version = '40.10.0+4260'
             and required_patch is not null) = 0, 'new rules do not force old builds';
  assert (select required_patch from public.app_patch_policy
           where platform = 'ios' and release_version = '40.9.1+4232') = 4;
  perform pg_temp.refused($q$delete from public.app_patch_policy$q$, '42501');
  perform pg_temp.refused($q$insert into public.app_patch_policy (platform, release_version, mode) values ('all','*','forced')$q$, '42501');
  perform pg_temp.refused($q$select * from app_patch_private.audit$q$, '42501');
  perform public.set_app_patch_rule('good', 'all', '*', 'off');
end $$;
reset role;
-- The dashboard's role can still write rows by hand.
set role service_role;
insert into public.app_patch_policy (platform, release_version, mode) values ('android', '*', 'gentle');
reset role;
do $$ begin
  assert not has_function_privilege('authenticated',
    'public.set_app_patch_rule(text,text,text,text,integer,timestamptz,text,text)', 'EXECUTE');
end $$;

\ir ../rollbacks/20261222180000_app_patch_policy_rules_rollback.sql
do $$ begin
  assert (select count(*) from public.app_patch_policy) = 1, 'only the old force stays';
  assert (public.set_app_patch_policy('good', 'ios', '40.9.1+4232', null)).required_patch is null;
  perform pg_temp.refused($q$select public.set_app_patch_policy('good','ios','*',1)$q$, '23514');
end $$;
\ir ../rollbacks/20261218120000_app_patch_policy_rollback.sql
\echo 'app_patch_policy_rules: all checks passed'
