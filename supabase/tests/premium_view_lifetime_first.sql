-- Disposable PostgreSQL 15+ database only; creates public.subscriptions from
-- scratch, then applies the rollback file (the old view), the migration, the
-- rollback again and the migration again.
--   createdb premium_view_test
--   psql -d premium_view_test -X -v ON_ERROR_STOP=1 -f supabase/tests/premium_view_lifetime_first.sql
\set ON_ERROR_STOP on
set client_min_messages = warning;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  provider text not null,
  status text not null,
  tier integer,
  product_id text,
  price_id text,
  price_lookup_key text,
  "interval" text check ("interval" is null or "interval" in ('month', 'year', 'lifetime')),
  currency text,
  amount_cents integer,
  current_period_start timestamptz,
  current_period_end timestamptz,
  cancel_at timestamptz,
  canceled_at timestamptz,
  trial_end timestamptz,
  stripe_customer_id text,
  stripe_subscription_id text unique,
  rc_app_user_id text,
  rc_original_app_user_id text,
  raw jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.subscriptions enable row level security;
create policy own_rows on public.subscriptions for select to authenticated
  using (user_id = nullif(current_setting('request.jwt.claim.sub', true), '')::uuid);
grant select on public.subscriptions to authenticated, service_role;

\ir ../rollbacks/20261222120000_premium_view_lifetime_first_rollback.sql
grant select on public.user_premium_view to anon, authenticated, service_role;

create temp table shape as
select c.relowner, c.relacl, c.reloptions,
  (select array_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod) order by a.attnum)
   from pg_attribute a where a.attrelid = c.oid and a.attnum > 0) as cols
from pg_class c where c.oid = 'public.user_premium_view'::regclass;

create function pg_temp.u(n integer) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

insert into public.subscriptions
  (user_id, provider, status, product_id, "interval", current_period_start, current_period_end, cancel_at, stripe_customer_id, stripe_subscription_id) values
  -- 1: the reported case. Annual with renewal off, then Lifetime, plus both RevenueCat mirrors.
  (pg_temp.u(1), 'stripe', 'active', 'annual', 'year', now() - interval '6 months', now() + interval '6 months', now() + interval '6 months', 'cus_1', 'sub_1'),
  (pg_temp.u(1), 'stripe', 'active', 'life', 'lifetime', now() - interval '1 month', null, null, 'cus_1', 'cs_1'),
  (pg_temp.u(1), 'revenuecat', 'active', 'annual', null, now(), now() + interval '6 months', null, null, null),
  (pg_temp.u(1), 'revenuecat', 'active', 'life', null, now(), null, null, null, null),
  -- 2: a refunded Lifetime never beats the annual plan still running.
  (pg_temp.u(2), 'stripe', 'active', 'annual', 'year', now(), now() + interval '6 months', null, 'cus_2', 'sub_2'),
  (pg_temp.u(2), 'stripe', 'canceled', 'life', 'lifetime', now(), null, null, 'cus_2', 'cs_2'),
  -- 3: no Lifetime. A row without an interval must not jump ahead of the Stripe plan.
  (pg_temp.u(3), 'stripe', 'active', 'monthly', 'month', now(), now() + interval '1 month', null, 'cus_3', 'sub_3'),
  (pg_temp.u(3), 'apple', 'active', 'ios_annual', null, now(), now() + interval '11 months', null, null, null),
  -- 4: Lifetime recorded without a customer id, next to a gifted year.
  (pg_temp.u(4), 'stripe', 'active', null, 'year', now(), now() + interval '1 year', null, null, 'gift_4'),
  (pg_temp.u(4), 'stripe', 'active', 'life', 'lifetime', now(), null, null, null, 'cs_4'),
  -- 5: nothing active: the order among inactive rows is the old one.
  (pg_temp.u(5), 'stripe', 'canceled', 'annual', 'year', now() - interval '2 years', now() - interval '1 year', null, 'cus_5', 'sub_5'),
  (pg_temp.u(5), 'stripe', 'canceled', 'life', 'lifetime', now() - interval '3 years', null, null, 'cus_5', 'cs_5');

-- Every combination of two rows, for users 1000 and up: old and new may differ
-- only for a user who holds an active Lifetime.
with kinds as (
  select row_number() over () as k, * from (values ('stripe', 'cus'), ('stripe', null), ('apple', null), ('revenuecat', null)) p(provider, cus),
    (values ('active'), ('canceled'), ('past_due')) s(status),
    (values (null), ('year'), ('lifetime')) i(iv),
    (values (null::interval), (interval '5 days'), (interval '-5 days')) e(ends)
)
insert into public.subscriptions (user_id, provider, status, product_id, "interval", current_period_start, current_period_end, stripe_customer_id, updated_at)
select pg_temp.u((1000 + (a.k * 1000 + b.k))::integer), x.provider, x.status, x.product, x.iv, now() - interval '1 day', now() + x.ends, x.cus, now() - x.age
from kinds a join kinds b on a.k < b.k
cross join lateral (values (a.provider, a.status, 'p' || a.k, a.iv, a.ends, a.cus, interval '1 hour'),
                           (b.provider, b.status, 'p' || b.k, b.iv, b.ends, b.cus, interval '2 hours')) x(provider, status, product, iv, ends, cus, age);

create temp table before_ as select * from public.user_premium_view;
do $$ begin
  assert (select "interval" from before_ where user_id = pg_temp.u(1)) = 'year', 'the old view shows the reported bug';
end $$;

\ir ../migrations/20261222120000_premium_view_lifetime_first.sql

do $$
declare n integer;
begin
  assert (select "interval" = 'lifetime' and cancel_at is null and current_period_end is null and is_premium
          from public.user_premium_view where user_id = pg_temp.u(1)), 'Lifetime wins over a cancelled annual plan';
  assert (select "interval" from public.user_premium_view where user_id = pg_temp.u(2)) = 'year', 'a refunded Lifetime does not win';
  assert (select provider from public.user_premium_view where user_id = pg_temp.u(3)) = 'stripe', 'a null interval does not sort first';
  assert (select "interval" from public.user_premium_view where user_id = pg_temp.u(4)) = 'lifetime', 'Lifetime wins over a gifted year';
  assert (select "interval" from public.user_premium_view where user_id = pg_temp.u(5)) = 'year', 'inactive rows keep the old order';

  select count(*) into n from before_;
  assert n > 5000, 'matrix built: ' || n;
  assert n = (select count(*) from public.user_premium_view), 'same users';
  assert not exists (select 1 from before_ b join public.user_premium_view a using (user_id)
    where a.is_premium is distinct from b.is_premium), 'is_premium never changes';
  assert not exists (select 1 from before_ b join public.user_premium_view a using (user_id)
    where a is distinct from b and not (a.is_premium and a."interval" is not distinct from 'lifetime')),
    'only members who hold an active Lifetime change';
  assert not exists (select 1 from public.user_premium_view a join public.subscriptions s using (user_id)
    where s."interval" = 'lifetime' and s.status = 'active' and s.provider <> 'revenuecat'
      and (s.current_period_end is null or s.current_period_end > now())
      and a."interval" is distinct from 'lifetime'), 'an active Lifetime is always the row shown';

  assert (select (c.relowner, c.relacl, c.reloptions) is not distinct from (s.relowner, s.relacl, s.reloptions)
            and s.cols = (select array_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod) order by a.attnum)
                          from pg_attribute a where a.attrelid = c.oid and a.attnum > 0)
          from pg_class c, shape s where c.oid = 'public.user_premium_view'::regclass),
    'columns, owner, grants and security_invoker unchanged';
end $$;

-- RLS still applies to the caller: a member sees only their own row.
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
set role authenticated;
do $$ begin
  assert (select array_agg("interval") from public.user_premium_view) = array['lifetime'], 'own row only';
end $$;
reset role;

-- Rollback restores the old answers; the migration can be applied again.
\ir ../rollbacks/20261222120000_premium_view_lifetime_first_rollback.sql
do $$ begin
  assert not exists (select 1 from before_ b full join public.user_premium_view a using (user_id) where a is distinct from b), 'rollback is exact';
end $$;
\ir ../migrations/20261222120000_premium_view_lifetime_first.sql

select 'premium_view_lifetime_first tests passed' as result;
