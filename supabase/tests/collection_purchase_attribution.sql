-- LOCAL FIXTURE ONLY: run in an empty disposable PostgreSQL database, e.g.
--   psql -v ON_ERROR_STOP=1 -d <scratch db> -f supabase/tests/collection_purchase_attribution.sql
-- Never run against a Supabase project. Everything happens inside begin...rollback.
-- Covers 20261204120000_collection_purchase_attribution.sql (CONTRACT §11.4, §11.5).
begin;
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
do $$ begin create role service_role bypassrls; exception when duplicate_object then null; end $$;
create schema auth;
create table auth.users(
  id uuid primary key,
  is_anonymous boolean not null default false,
  email text,
  email_confirmed_at timestamptz
);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
$$;
grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on function auth.uid(), auth.jwt() to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;

-- The affiliate tables as production has them (20260418000000, 20260418000001,
-- plus is_sandbox, platform and install_at).
create table public.affiliate_referrals (
  id uuid primary key default gen_random_uuid(),
  referred_user_id uuid not null unique references auth.users(id) on delete cascade,
  affiliate_code text not null,
  campaign_name text,
  network text,
  appsflyer_data jsonb default '{}'::jsonb,
  created_at timestamptz default now(),
  is_sandbox boolean not null default false,
  platform text,
  install_at timestamptz
);
create table public.affiliates (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  name text,
  email text,
  commission_rate numeric not null default 0.30,
  payout_details jsonb default '{}'::jsonb,
  is_active boolean default true,
  created_at timestamptz default now()
);

\ir ../migrations/20261202120000_collection_purchases.sql
\ir ../migrations/20261202130000_collection_purchases_mac_app_store.sql

-- a: affiliate "gotham" (active), author of book-a.
-- b: buyer referred by gotham.   c: buyer referred by "quiet" (inactive).
-- d: buyer with no referral.     e: affiliate whose email is unconfirmed.
-- f: anonymous.                  g: buyer with a sandbox referral to gotham.
insert into auth.users(id, is_anonymous, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', false, 'Gotham@Example.com ', now()),
  ('00000000-0000-0000-0000-00000000000b', false, 'b@example.com', now()),
  ('00000000-0000-0000-0000-00000000000c', false, 'quiet@example.com', now()),
  ('00000000-0000-0000-0000-00000000000d', false, 'd@example.com', now()),
  ('00000000-0000-0000-0000-00000000000e', false, 'e@example.com', null),
  ('00000000-0000-0000-0000-00000000000f', true, null, null),
  ('00000000-0000-0000-0000-000000000010', false, 'g@example.com', now());
insert into public.affiliates(code, email, is_active) values
  ('gotham', 'gotham@example.com', true),
  ('quiet', 'quiet@example.com', false),
  ('unverified', 'e@example.com', true);
insert into public.affiliate_referrals(referred_user_id, affiliate_code, is_sandbox) values
  ('00000000-0000-0000-0000-00000000000b', 'gotham', false),
  ('00000000-0000-0000-0000-00000000000c', 'quiet', false),
  ('00000000-0000-0000-0000-000000000010', 'gotham', true);

-- A purchase recorded before the migration is backfilled by it.
select public.collection_record_purchase(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-00000000000b', 'collection_id', 'book-old',
  'provider', 'app_store', 'product_id', 'col_0999', 'price_tier', 1,
  'list_usd_cents', 999, 'store_transaction_id', 'old-1',
  'granted_at', '2026-12-01T10:00:00Z'));

\ir ../migrations/20261204120000_collection_purchase_attribution.sql
-- Safe to re-run.
\ir ../migrations/20261204120000_collection_purchase_attribution.sql

do $$
declare
  v jsonb;
begin
  assert (select referral_code from public.collection_purchases
           where store_transaction_id = 'old-1') = 'gotham', 'backfill';

  -- Referred buyer: filled from affiliate_referrals.
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000b', 'collection_id', 'book-a',
    'collection_title', 'Book A', 'collection_slug', 'book-a',
    'author_user_id', '00000000-0000-0000-0000-00000000000a',
    'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'paid_usd_cents', 2999, 'net_usd_cents', 2099,
    'store_transaction_id', 't-b-a', 'granted_at', '2026-12-04T10:00:00Z'));
  assert v ->> 'outcome' = 'inserted', 'b inserted';
  assert v -> 'purchase' ->> 'referral_code' = 'gotham', 'b referred by gotham';

  -- Unreferred buyer of the same book, on Stripe.
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000d', 'collection_id', 'book-a',
    'author_user_id', '00000000-0000-0000-0000-00000000000a',
    'provider', 'stripe', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'paid_usd_cents', 2999,
    'stripe_checkout_session_id', 'cs_d', 'stripe_payment_intent_id', 'pi_d',
    'granted_at', '2026-12-05T10:00:00Z'));
  assert v -> 'purchase' ->> 'referral_code' is null, 'd has no referral';

  -- Referred by an inactive affiliate: still attributed (it is their buyer).
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000c', 'collection_id', 'book-z',
    'provider', 'play_store', 'product_id', 'col_0999', 'price_tier', 1,
    'list_usd_cents', 999, 'store_transaction_id', 't-c-z',
    'granted_at', '2026-12-04T11:00:00Z'));
  assert v -> 'purchase' ->> 'referral_code' = 'quiet', 'c referred by quiet';

  -- A sandbox referral never attributes a real purchase; a sandbox purchase
  -- takes the sandbox referral and is left out of the stats.
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-000000000010', 'collection_id', 'book-a',
    'author_user_id', '00000000-0000-0000-0000-00000000000a',
    'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'store_transaction_id', 't-g-real',
    'granted_at', '2026-12-04T12:00:00Z'));
  assert v -> 'purchase' ->> 'referral_code' is null, 'real purchase, sandbox referral';
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-000000000010', 'collection_id', 'book-s',
    'author_user_id', '00000000-0000-0000-0000-00000000000a',
    'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'store_transaction_id', 't-g-sandbox',
    'is_sandbox', true, 'granted_at', '2026-12-04T12:30:00Z'));
  assert v -> 'purchase' ->> 'referral_code' = 'gotham', 'sandbox purchase, sandbox referral';

  -- A credit (second purchase by b) keeps its referral; the stats skip it.
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000b', 'collection_id', 'book-a',
    'author_user_id', '00000000-0000-0000-0000-00000000000a',
    'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'store_transaction_id', 't-b-a-2',
    'granted_at', '2026-12-04T13:00:00Z'));
  assert v ->> 'outcome' = 'owned' and v -> 'purchase' ->> 'status' = 'credit', 'credit';
  assert v -> 'purchase' ->> 'referral_code' = 'gotham', 'credit keeps referral';

  -- A code the service role names is kept.
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000d', 'collection_id', 'book-y',
    'provider', 'play_store', 'product_id', 'col_0999', 'price_tier', 1,
    'list_usd_cents', 999, 'store_transaction_id', 't-d-y', 'referral_code', 'named',
    'granted_at', '2026-12-04T14:00:00Z'));
  assert v -> 'purchase' ->> 'referral_code' = 'named', 'given code kept';

  -- The old behaviours hold: the same transaction twice is "exists".
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000b', 'collection_id', 'book-a',
    'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'store_transaction_id', 't-b-a'));
  assert v ->> 'outcome' = 'exists', 'idempotent';
  -- A Stripe refund tombstone first, then the grant: refused.
  perform public.collection_stripe_reversal('pi_x', 'refunded', 'refund', '{}'::jsonb);
  v := public.collection_record_purchase(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-00000000000b', 'collection_id', 'book-x',
    'provider', 'stripe', 'product_id', 'col_0999', 'price_tier', 1,
    'list_usd_cents', 999, 'stripe_checkout_session_id', 'cs_x',
    'stripe_payment_intent_id', 'pi_x'));
  assert v ->> 'outcome' = 'refused', 'tombstone refuses';

  -- d's Stripe purchase of book-a is refunded.
  perform public.collection_stripe_reversal('pi_d', 'refunded', 'refund', '{}'::jsonb);
end;
$$;

-- Clients never read referral_code, and never call the internal helper.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
set local request.jwt.claims = '{"is_anonymous": false}';
do $$
begin
  perform referral_code from public.collection_purchases;
  raise exception 'authenticated can read referral_code';
exception when insufficient_privilege then null;
end;
$$;
do $$
begin
  assert (select count(*) from public.collection_purchases) >= 1, 'own rows still readable';
  perform public.collection_caller_affiliates();
  raise exception 'authenticated can call collection_caller_affiliates';
exception when insufficient_privilege then null;
end;
$$;
do $$
begin
  perform public.collection_record_purchase('{}'::jsonb, 'credit');
  raise exception 'authenticated can record purchases';
exception when insufficient_privilege then null;
end;
$$;

-- my_publisher_eligibility, as each caller.
do $$
begin
  assert public.my_publisher_eligibility()
         = '{"affiliate": false, "affiliateCode": null}'::jsonb, 'b is no affiliate';
end;
$$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$
begin
  -- Matched by the account's email, trimmed and case-folded.
  assert public.my_publisher_eligibility()
         = '{"affiliate": true, "affiliateCode": "gotham"}'::jsonb, 'a is gotham';
end;
$$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
do $$
begin
  assert public.my_publisher_eligibility() ->> 'affiliate' = 'false', 'inactive is not a publisher';
end;
$$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000e';
do $$
begin
  assert public.my_publisher_eligibility() ->> 'affiliate' = 'false', 'unconfirmed email is not a publisher';
end;
$$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000f';
set local request.jwt.claims = '{"is_anonymous": true}';
do $$
begin
  assert public.my_publisher_eligibility() ->> 'affiliate' = 'false', 'anonymous is not a publisher';
  perform public.affiliate_collection_stats(now() - interval '1 day', now());
  raise exception 'anonymous read stats';
exception when insufficient_privilege then null;
end;
$$;
reset role;
set local role anon;
do $$
begin
  perform public.my_publisher_eligibility();
  raise exception 'anon can call my_publisher_eligibility';
exception when insufficient_privilege then null;
end;
$$;
do $$
begin
  perform public.affiliate_collection_stats(now() - interval '1 day', now());
  raise exception 'anon can call affiliate_collection_stats';
exception when insufficient_privilege then null;
end;
$$;
reset role;

-- affiliate_collection_stats for gotham (a): authored book-a, referred b.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
set local request.jwt.claims = '{"is_anonymous": false}';
do $$
declare
  s jsonb := public.affiliate_collection_stats('2026-12-01T00:00:00Z', '2026-12-31T00:00:00Z');
  a jsonb := s -> 'authored';
  r jsonb := s -> 'referred';
begin
  assert s -> 'affiliate_codes' = '["gotham"]'::jsonb, 'codes';
  -- Authored book-a: b (app_store 2999, net 2099), d (stripe 2999, refunded),
  -- g's real purchase (app_store 2999, net unknown). Not the credit, not the
  -- sandbox book-s.
  assert (a -> 'totals') = '{"purchases": 3, "refunds": 1, "disputed": 0,
    "gross_usd_cents": 8997, "refunded_usd_cents": 2999, "net_usd_cents": 2099,
    "net_unknown": 1}'::jsonb, 'authored totals ' || (a -> 'totals')::text;
  assert (a -> 'by_provider' -> 'app_store' ->> 'purchases')::int = 2, 'authored app_store';
  assert (a -> 'by_provider' -> 'stripe' ->> 'refunds')::int = 1, 'authored stripe refund';
  assert jsonb_array_length(a -> 'collections') = 1, 'one authored collection';
  assert a -> 'collections' -> 0 ->> 'collection_id' = 'book-a', 'book-a';
  assert a -> 'collections' -> 0 ->> 'collection_title' = 'Book A', 'title';
  assert (a -> 'collections' -> 0 -> 'by_provider' -> 'stripe' ->> 'gross_usd_cents')::int = 2999,
    'per collection provider';
  assert a -> 'by_day' -> 0 ->> 'day' = '2026-12-04', 'first day';
  assert jsonb_array_length(a -> 'by_day') = 2, 'two days';
  -- Referred by gotham: b's book-old (999) and book-a (2999). Not c (quiet),
  -- not the sandbox purchase, not the credit.
  assert (r -> 'totals' ->> 'purchases')::int = 2, 'referred purchases ' || r::text;
  assert (r -> 'totals' ->> 'gross_usd_cents')::int = 3998, 'referred gross';
  assert jsonb_array_length(r -> 'collections') = 2, 'referred collections';

  -- The window is [from, to).
  s := public.affiliate_collection_stats('2026-12-04T10:00:00Z', '2026-12-04T11:00:00Z');
  assert (s -> 'authored' -> 'totals' ->> 'purchases')::int = 1, 'window';
  assert (s -> 'referred' -> 'totals' ->> 'purchases')::int = 1, 'window referred';
end;
$$;
do $$
begin
  perform public.affiliate_collection_stats('2026-12-02T00:00:00Z', '2026-12-01T00:00:00Z');
  raise exception 'reversed range accepted';
exception when invalid_parameter_value then null;
end;
$$;

-- Someone with no books and no affiliate row sees zeros, never others' sales.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000d';
do $$
declare
  s jsonb := public.affiliate_collection_stats('2026-12-01T00:00:00Z', '2026-12-31T00:00:00Z');
begin
  assert s -> 'affiliate_codes' = '[]'::jsonb, 'no codes';
  assert (s -> 'authored' -> 'totals' ->> 'purchases')::int = 0, 'nothing authored';
  assert (s -> 'referred' -> 'totals' ->> 'purchases')::int = 0, 'nothing referred';
  assert s -> 'authored' -> 'collections' = '[]'::jsonb, 'empty list';
  assert s -> 'authored' -> 'by_provider' = '{}'::jsonb, 'empty providers';
end;
$$;
reset role;

select 'collection_purchase_attribution.sql: all assertions passed' as result;
rollback;
