-- LOCAL FIXTURE ONLY: run in an empty disposable PostgreSQL database, e.g.
--   psql -v ON_ERROR_STOP=1 -d <scratch db> -f supabase/tests/collection_purchases.sql
-- Never run against a Supabase project. Everything happens inside begin...rollback.
begin;
-- Roles are cluster-wide; tolerate a scratch cluster that already has them.
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
do $$ begin create role service_role bypassrls; exception when duplicate_object then null; end $$;
create schema auth;
create table auth.users(id uuid primary key, is_anonymous boolean not null default false);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
$$;
grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on function auth.uid(), auth.jwt() to anon, authenticated, service_role;
-- No grant on auth.users to service_role: on Supabase it has none, so the
-- write functions (security definer) must not need one.
-- What Supabase's default privileges do to every new table; the migration must undo it.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;

\ir ../migrations/20261202120000_collection_purchases.sql

insert into auth.users(id, is_anonymous) values
  ('00000000-0000-0000-0000-00000000000a', false),
  ('00000000-0000-0000-0000-00000000000b', false),
  ('00000000-0000-0000-0000-00000000000c', true);

-- Phone intents written before the Mac App Store migration must survive it.
insert into public.collection_purchase_intents
  (id, user_id, collection_id, collection_slug, product_id, price_tier, price_kind, channel)
values
  ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-00000000000a',
   'pre-mac-ios', 'pre-mac-ios', 'col_0999', 1, 'full', 'app_store'),
  ('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-00000000000a',
   'pre-mac-play', 'pre-mac-play', 'col_39999', 40, 'full', 'play_store');

\ir ../migrations/20261202130000_collection_purchases_mac_app_store.sql
-- Applied twice: the Mac App Store migration is safe to re-run.
\ir ../migrations/20261202130000_collection_purchases_mac_app_store.sql

do $$
begin
  assert (select count(*) from public.collection_purchase_intents
           where id in ('00000000-0000-0000-0000-0000000000e1',
                        '00000000-0000-0000-0000-0000000000e2')
             and status = 'pending') = 2, 'phone intents kept by the Mac migration';
  -- Exactly the two checks this migration owns, the originals replaced, none doubled.
  assert (select array_agg(conname::text order by conname) from pg_constraint
           where conrelid = 'public.collection_purchase_intents'::regclass and contype = 'c'
             and conname in ('collection_purchase_intents_channel_check',
                             'collection_purchase_intents_product_id_check'))
         = array['collection_purchase_intents_channel_check',
                 'collection_purchase_intents_product_id_check'],
    'Mac migration checks';
  assert (select count(*) from pg_constraint c
            join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
           where c.conrelid = 'public.collection_purchase_intents'::regclass
             and c.contype = 'c' and a.attname = 'channel') = 2,
    'one channel check plus the product_id check that reads channel';
end;
$$;

set local role service_role;

do $$
declare
  a constant uuid := '00000000-0000-0000-0000-00000000000a';
  b constant uuid := '00000000-0000-0000-0000-00000000000b';
  r jsonb;
  intent1 uuid;
  intent2 uuid;
  credit_id uuid;
  row_id uuid;
begin
  -- Ladder and shape checks.
  begin
    insert into public.collection_purchases(user_ref, provider, product_id, price_tier, list_usd_cents, status, collection_id)
    values ('x', 'stripe', 'col_2999', 3, 3000, 'active', 'c');
    raise exception 'off-ladder price accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.collection_purchases(user_ref, provider, product_id, price_tier, list_usd_cents, status, collection_id)
    values ('x', 'app_store', 'col_2999', 3, 2999, 'credit', 'c');
    raise exception 'credit with a collection accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.collection_purchases(user_ref, provider, product_id, price_tier, list_usd_cents, status)
    values ('x', 'app_store', 'col_2999', 3, 2999, 'active');
    raise exception 'active without a collection accepted';
  exception when check_violation then null;
  end;
  -- A refunded credit closes with its collection still null.
  insert into public.collection_purchases(user_ref, provider, product_id, price_tier, list_usd_cents, status)
  values ('x', 'app_store', 'col_2999', 3, 2999, 'refunded');

  -- open_intent: no credit, so a pending intent.
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-1', 'collection_slug', 'book-one',
    'collection_title', 'Book One', 'product_id', 'col_2999', 'price_tier', 3,
    'price_kind', 'full', 'channel', 'app_store'));
  assert r ->> 'outcome' = 'intent', 'pending intent: ' || r::text;
  intent1 := (r -> 'intent' ->> 'id')::uuid;
  assert (r -> 'intent' ->> 'expires_at')::timestamptz > now() + interval '6 days', 'intents live a week';
  -- Several open intents per user and product are allowed.
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-2', 'collection_slug', 'book-two',
    'product_id', 'col_2999', 'price_tier', 3, 'price_kind', 'full', 'channel', 'app_store'));
  intent2 := (r -> 'intent' ->> 'id')::uuid;
  assert intent2 is not null and intent2 <> intent1, 'second open intent';

  -- record_purchase: a claim grants and marks the intent claimed.
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'user_ref', a::text, 'collection_id', 'book-1', 'collection_slug', 'book-one',
    'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3, 'price_kind', 'full',
    'list_usd_cents', 2999, 'store_transaction_id', 'apple-1', 'rc_transaction_id', 'rc-1',
    'intent_id', intent1, 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'inserted', 'grant: ' || r::text;
  row_id := (r -> 'purchase' ->> 'id')::uuid;
  assert (select status from public.collection_purchase_intents where id = intent1) = 'claimed';
  assert (select purchase_id from public.collection_purchase_intents where id = intent1) = row_id;

  -- The same transaction again, by either id: exists, nothing new.
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-2', 'provider', 'app_store', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'store_transaction_id', 'apple-1', 'rc_transaction_id', 'rc-1', 'intent_id', intent2,
    'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'exists' and (r -> 'purchase' ->> 'id')::uuid = row_id, 'double claim: ' || r::text;
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-2', 'provider', 'app_store', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'rc_transaction_id', 'rc-1', 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'exists', 'double claim by rc id';
  assert (select status from public.collection_purchase_intents where id = intent2) = 'pending';

  -- A second purchase of an owned collection becomes a credit.
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-1', 'provider', 'play_store', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'store_transaction_id', 'GPA.1', 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'owned' and r -> 'purchase' ->> 'status' = 'credit'
     and r -> 'purchase' ->> 'collection_id' is null, 'owned becomes credit: ' || r::text;
  credit_id := (r -> 'purchase' ->> 'id')::uuid;

  -- The credit is spent on the next intent for the same product, by updating it.
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-3', 'collection_slug', 'book-three',
    'collection_title', 'Book Three', 'author_ref', 'account:x', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'channel', 'play_store'));
  assert r ->> 'outcome' = 'credit' and (r -> 'purchase' ->> 'id')::uuid = credit_id, 'credit spent: ' || r::text;
  assert (select status from public.collection_purchases where id = credit_id) = 'active';
  assert (select store_transaction_id from public.collection_purchases where id = credit_id) = 'GPA.1',
    'the spent credit keeps its store id, so a refund still finds it';
  assert (select count(*) from public.collection_purchases where user_id = a) = 2, 'no new row';
  -- Already owned: open_intent says so.
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-3', 'collection_slug', 'book-three',
    'product_id', 'col_2999', 'price_tier', 3, 'price_kind', 'full', 'channel', 'play_store'));
  assert r ->> 'outcome' = 'owned';

  -- Claiming an intent that another transaction already claimed keeps a credit.
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-1', 'provider', 'app_store', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'store_transaction_id', 'apple-2', 'intent_id', intent1, 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'intent_taken' and r -> 'purchase' ->> 'status' = 'credit', 'intent taken: ' || r::text;

  -- A webhook credit with no intent is applied by the client's later claim.
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'provider', 'app_store', 'product_id', 'col_2999', 'price_tier', 3,
    'list_usd_cents', 2999, 'store_transaction_id', 'apple-3', 'status', 'credit'), 'credit');
  assert r ->> 'outcome' = 'inserted';
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-2', 'collection_slug', 'book-two', 'provider', 'app_store',
    'product_id', 'col_2999', 'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'store_transaction_id', 'apple-3', 'rc_transaction_id', 'rc-3', 'intent_id', intent2,
    'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'credit_applied' and r -> 'purchase' ->> 'collection_id' = 'book-2', 'credit applied: ' || r::text;
  assert (select status from public.collection_purchase_intents where id = intent2) = 'claimed';

  -- Store refund: refunded, never re-activated by a later claim.
  r := public.collection_store_reversal(jsonb_build_object('store_transaction_id', 'apple-1'), 'REFUND');
  assert r ->> 'outcome' = 'refunded', 'refund: ' || r::text;
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-1', 'provider', 'app_store', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'store_transaction_id', 'apple-1', 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'exists' and r -> 'purchase' ->> 'status' = 'refunded', 'no re-activation';
  -- A refund that beats the claim leaves a tombstone the claim cannot pass.
  r := public.collection_store_reversal(jsonb_build_object(
    'store_transaction_id', 'apple-9', 'user_id', a, 'provider', 'app_store',
    'product_id', 'col_0999', 'price_tier', 1), 'CUSTOMER_SUPPORT');
  assert r ->> 'outcome' = 'tombstone' and r -> 'purchase' ->> 'collection_id' is null;
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', a, 'collection_id', 'book-9', 'provider', 'app_store', 'product_id', 'col_0999',
    'price_tier', 1, 'price_kind', 'full', 'list_usd_cents', 999,
    'store_transaction_id', 'apple-9', 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'exists' and r -> 'purchase' ->> 'status' = 'refunded', 'tombstone wins';
  assert not exists (select 1 from public.user_collection_ownership where collection_id = 'book-9');
  -- A refunded credit just closes.
  r := public.collection_store_reversal(jsonb_build_object('store_transaction_id', 'apple-2'), 'REFUND');
  assert r ->> 'outcome' = 'refunded' and r -> 'purchase' ->> 'collection_id' is null;

  -- Sandbox: an expired sandbox grant stops counting and does not block a re-buy.
  insert into public.collection_purchases(user_id, user_ref, collection_id, provider, product_id,
    price_tier, list_usd_cents, store_transaction_id, status, is_sandbox, expires_at, granted_at)
  values (b, b::text, 'book-s', 'app_store', 'col_0999', 1, 999, 'sb-1', 'active', true,
          now() - interval '1 second', now() - interval '8 days');
  assert not exists (select 1 from public.user_collection_ownership where user_id = b),
    'expired sandbox grants are not ownership';
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-s', 'provider', 'app_store', 'product_id', 'col_0999',
    'price_tier', 1, 'price_kind', 'full', 'list_usd_cents', 999, 'store_transaction_id', 'sb-2',
    'status', 'active', 'is_sandbox', true, 'expires_at', now() + interval '7 days'), 'credit');
  assert r ->> 'outcome' = 'inserted', 'sandbox re-buy: ' || r::text;
  assert (select revoke_reason from public.collection_purchases where store_transaction_id = 'sb-1') = 'sandbox_expired';
  -- Sandbox credits are spent only when allowed.
  insert into public.collection_purchases(user_id, user_ref, provider, product_id, price_tier,
    list_usd_cents, store_transaction_id, status, is_sandbox)
  values (b, b::text, 'app_store', 'col_1999', 2, 1999, 'sb-3', 'credit', true);
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-t', 'collection_slug', 'book-t', 'product_id', 'col_1999',
    'price_tier', 2, 'price_kind', 'full', 'channel', 'app_store'), false);
  assert r ->> 'outcome' = 'intent', 'sandbox credit not spent for normal users';
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-u', 'collection_slug', 'book-u', 'product_id', 'col_1999',
    'price_tier', 2, 'price_kind', 'full', 'channel', 'app_store'), true);
  assert r ->> 'outcome' = 'credit', 'sandbox credit spent for allowlisted testers';

  -- Stripe: grant, duplicate, refund tombstone, dispute lifecycle.
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-w', 'provider', 'stripe', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'stripe_checkout_session_id', 'cs_1', 'stripe_payment_intent_id', 'pi_1', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'inserted';
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-w', 'provider', 'stripe', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'stripe_checkout_session_id', 'cs_2', 'stripe_payment_intent_id', 'pi_2', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'owned' and r -> 'purchase' ->> 'status' = 'duplicate'
     and r -> 'purchase' ->> 'collection_id' = 'book-w', 'stripe double payment: ' || r::text;
  -- Refund of the duplicate changes nothing.
  r := public.collection_stripe_reversal('pi_2', 'refunded', 'refund');
  assert r ->> 'outcome' = 'unchanged';
  -- Dispute, then won: active again.
  r := public.collection_stripe_reversal('pi_1', 'disputed', 'dispute');
  assert r ->> 'outcome' = 'changed';
  assert not exists (select 1 from public.user_collection_ownership where user_id = b and collection_id = 'book-w');
  r := public.collection_stripe_reversal('pi_1', 'dispute_won', 'won');
  assert (select status from public.collection_purchases where stripe_payment_intent_id = 'pi_1') = 'active';
  -- Dispute, re-buy, then won: duplicate plus refund.
  r := public.collection_stripe_reversal('pi_1', 'disputed', 'dispute');
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-w', 'provider', 'stripe', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'stripe_checkout_session_id', 'cs_3', 'stripe_payment_intent_id', 'pi_3', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'inserted', 're-buy while disputed';
  r := public.collection_stripe_reversal('pi_1', 'dispute_won', 'won');
  assert jsonb_array_length(r -> 'refund_needed') = 1, 'won after re-buy asks for a refund';
  assert (select status from public.collection_purchases where stripe_payment_intent_id = 'pi_1') = 'duplicate';
  -- Lost: revoked.
  r := public.collection_stripe_reversal('pi_3', 'disputed', 'dispute');
  r := public.collection_stripe_reversal('pi_3', 'dispute_lost', 'dispute_lost');
  assert (select status from public.collection_purchases where stripe_payment_intent_id = 'pi_3') = 'revoked';
  -- A refund before the grant: tombstone, then the grant is refused.
  r := public.collection_stripe_reversal('pi_4', 'refunded', 'refund', jsonb_build_object(
    'user_id', b, 'collection_slug', 'book-x', 'product_id', 'col_0999', 'price_tier', 1));
  assert r ->> 'outcome' = 'tombstone';
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-x', 'provider', 'stripe', 'product_id', 'col_0999',
    'price_tier', 1, 'price_kind', 'full', 'list_usd_cents', 999,
    'stripe_checkout_session_id', 'cs_4', 'stripe_payment_intent_id', 'pi_4', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'refused', 'refunded before grant: ' || r::text;
  -- A dispute before the grant carries the collection (check) and also refuses.
  r := public.collection_stripe_reversal('pi_5', 'disputed', 'dispute', jsonb_build_object(
    'user_id', b, 'collection_id', 'book-y', 'product_id', 'col_0999', 'price_tier', 1));
  assert r ->> 'outcome' = 'tombstone';
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-y', 'provider', 'stripe', 'product_id', 'col_0999',
    'price_tier', 1, 'price_kind', 'full', 'list_usd_cents', 999,
    'stripe_checkout_session_id', 'cs_5', 'stripe_payment_intent_id', 'pi_5', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'refused';
  -- A lost dispute that beat the grant keeps refusing it.
  r := public.collection_stripe_reversal('pi_6', 'disputed', 'dispute', jsonb_build_object(
    'user_id', b, 'collection_id', 'book-z', 'product_id', 'col_0999', 'price_tier', 1));
  r := public.collection_stripe_reversal('pi_6', 'dispute_lost', 'dispute_lost');
  assert (select status from public.collection_purchases where stripe_payment_intent_id = 'pi_6') = 'revoked';
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-z', 'provider', 'stripe', 'product_id', 'col_0999',
    'price_tier', 1, 'price_kind', 'full', 'list_usd_cents', 999,
    'stripe_checkout_session_id', 'cs_6', 'stripe_payment_intent_id', 'pi_6', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'refused', 'lost dispute before grant: ' || r::text;
  -- Won: the tombstone steps aside and the grant lands.
  r := public.collection_stripe_reversal('pi_5', 'dispute_won', 'won');
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'book-y', 'provider', 'stripe', 'product_id', 'col_0999',
    'price_tier', 1, 'price_kind', 'full', 'list_usd_cents', 999,
    'stripe_checkout_session_id', 'cs_5', 'stripe_payment_intent_id', 'pi_5', 'status', 'active'), 'duplicate');
  assert r ->> 'outcome' = 'inserted', 'grant after a won early dispute: ' || r::text;
end;
$$;

-- Mac App Store (CONTRACT §9): channel mac_app_store with mac_col_ ids.
do $$
declare
  b constant uuid := '00000000-0000-0000-0000-00000000000b';
  r jsonb;
  mac_intent uuid;
  credit_id uuid;
begin
  -- The intent checks: each channel keeps to its own product ids.
  begin
    r := public.collection_open_intent(jsonb_build_object(
      'user_id', b, 'collection_id', 'mac-x', 'collection_slug', 'mac-x', 'product_id', 'col_2999',
      'price_tier', 3, 'price_kind', 'full', 'channel', 'mac_app_store'));
    raise exception 'a Mac intent on a col_ id accepted';
  exception when check_violation then null;
  end;
  begin
    r := public.collection_open_intent(jsonb_build_object(
      'user_id', b, 'collection_id', 'mac-x', 'collection_slug', 'mac-x', 'product_id', 'mac_col_2999',
      'price_tier', 3, 'price_kind', 'full', 'channel', 'app_store'));
    raise exception 'a phone intent on a mac_ id accepted';
  exception when check_violation then null;
  end;
  begin
    r := public.collection_open_intent(jsonb_build_object(
      'user_id', b, 'collection_id', 'mac-x', 'collection_slug', 'mac-x', 'product_id', 'col_2999',
      'price_tier', 3, 'price_kind', 'full', 'channel', 'stripe'));
    raise exception 'a stripe intent accepted';
  exception when check_violation then null;
  end;

  -- A Mac intent, then the claim: provider mac_app_store, ownership as anywhere.
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', b, 'collection_id', 'mac-1', 'collection_slug', 'mac-one', 'product_id', 'mac_col_2999',
    'price_tier', 3, 'price_kind', 'full', 'channel', 'mac_app_store'));
  assert r ->> 'outcome' = 'intent' and r -> 'intent' ->> 'channel' = 'mac_app_store', 'mac intent: ' || r::text;
  mac_intent := (r -> 'intent' ->> 'id')::uuid;
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'user_ref', b::text, 'collection_id', 'mac-1', 'collection_slug', 'mac-one',
    'provider', 'mac_app_store', 'product_id', 'mac_col_2999', 'price_tier', 3, 'price_kind', 'full',
    'list_usd_cents', 2999, 'store_transaction_id', 'mas-1', 'rc_transaction_id', 'rc-mas-1',
    'intent_id', mac_intent, 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'inserted' and r -> 'purchase' ->> 'provider' = 'mac_app_store', 'mac grant: ' || r::text;
  assert (select status from public.collection_purchase_intents where id = mac_intent) = 'claimed';
  assert exists (select 1 from public.user_collection_ownership
                  where user_id = b and collection_id = 'mac-1' and provider = 'mac_app_store');

  -- A second Mac purchase of the owned book waits as a Mac credit...
  r := public.collection_record_purchase(jsonb_build_object(
    'user_id', b, 'collection_id', 'mac-1', 'provider', 'mac_app_store', 'product_id', 'mac_col_2999',
    'price_tier', 3, 'price_kind', 'full', 'list_usd_cents', 2999,
    'store_transaction_id', 'mas-2', 'status', 'active'), 'credit');
  assert r ->> 'outcome' = 'owned' and r -> 'purchase' ->> 'status' = 'credit', 'mac credit: ' || r::text;
  credit_id := (r -> 'purchase' ->> 'id')::uuid;
  -- ...which a phone intent at the same price never spends...
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', b, 'collection_id', 'mac-2', 'collection_slug', 'mac-two', 'product_id', 'col_2999',
    'price_tier', 3, 'price_kind', 'full', 'channel', 'app_store'));
  assert r ->> 'outcome' = 'intent', 'phone intent leaves the mac credit: ' || r::text;
  assert (select status from public.collection_purchases where id = credit_id) = 'credit';
  -- ...and the next Mac intent does.
  r := public.collection_open_intent(jsonb_build_object(
    'user_id', b, 'collection_id', 'mac-3', 'collection_slug', 'mac-three', 'product_id', 'mac_col_2999',
    'price_tier', 3, 'price_kind', 'full', 'channel', 'mac_app_store'));
  assert r ->> 'outcome' = 'credit' and (r -> 'purchase' ->> 'id')::uuid = credit_id, 'mac credit spent: ' || r::text;
  assert r -> 'intent' ->> 'channel' = 'mac_app_store' and r -> 'intent' ->> 'status' = 'claimed';

  -- A Mac refund revokes the Mac grant.
  r := public.collection_store_reversal(jsonb_build_object('store_transaction_id', 'mas-1'), 'REFUND');
  assert r ->> 'outcome' = 'refunded', 'mac refund: ' || r::text;
  assert not exists (select 1 from public.user_collection_ownership
                      where user_id = b and collection_id = 'mac-1');
end;
$$;
reset role;

-- Clients: own rows only, no money or raw columns, anonymous sessions see nothing.
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);
select set_config('request.jwt.claims', '{"is_anonymous":false}', true);
do $$
begin
  assert (select count(*) from public.user_collection_ownership) = 2,
    'own active rows: ' || (select count(*) from public.user_collection_ownership);
  assert not exists (select 1 from public.user_collection_ownership
                      where user_id <> '00000000-0000-0000-0000-00000000000a');
  assert (select count(*) from public.collection_purchases) > 0;
  assert (select count(*) from public.collection_purchase_intents) > 0;
  begin
    perform raw from public.collection_purchases;
    raise exception 'raw is readable';
  exception when insufficient_privilege then null;
  end;
  begin
    perform paid_usd_cents from public.collection_purchases;
    raise exception 'money is readable';
  exception when insufficient_privilege then null;
  end;
  begin
    perform author_ref from public.collection_purchases;
    raise exception 'author is readable';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.collection_purchases(user_ref, provider, status) values ('x', 'stripe', 'refunded');
    raise exception 'clients can write';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.collection_open_intent('{}'::jsonb, true);
    raise exception 'clients can call the write functions';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', true);
select set_config('request.jwt.claims', '{"is_anonymous":true}', true);
do $$
begin
  assert not exists (select 1 from public.collection_purchases), 'anonymous sees nothing';
end;
$$;
reset role;
set local role anon;
do $$
begin
  perform 1 from public.user_collection_ownership;
  raise exception 'anon can read ownership';
exception when insufficient_privilege then null;
end;
$$;
reset role;

-- Account deletion keeps the ledger: user_id goes null, user_ref stays.
delete from auth.users where id = '00000000-0000-0000-0000-00000000000a';
do $$
begin
  assert not exists (select 1 from public.collection_purchase_intents
                      where user_id = '00000000-0000-0000-0000-00000000000a');
  assert exists (select 1 from public.collection_purchases
                  where user_id is null and user_ref = '00000000-0000-0000-0000-00000000000a'),
    'purchases survive deletion as records';
end;
$$;

select 'collection_purchases.sql: all assertions passed' as result;
rollback;
