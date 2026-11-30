-- Paid collections ledger (Trello #1457, docs/collections-marketplace/CONTRACT.md §3.1).
--
-- Ownership of a sold collection lives here and nowhere else. Only the service
-- role writes (the collection-purchase and collection-stripe-webhook functions,
-- and revenuecat-webhook's collection branch). Gamebase and the apps read the
-- caller's own rows through user_collection_ownership with the user's JWT.
--
-- The write paths that can race (claim vs webhook, two devices, a refund
-- landing before the grant) are the functions at the bottom. Each one is a
-- single transaction: inserts use ON CONFLICT DO NOTHING and re-read, credits
-- are spent with FOR UPDATE SKIP LOCKED, a refund with no row leaves a
-- tombstone that blocks a later grant, and no grant ever moves an existing row
-- back to active.

create table if not exists public.collection_purchase_intents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  collection_id text not null,
  collection_slug text not null,
  product_id text not null check (product_id ~ '^col_[0-9]{4,5}$'),
  price_tier smallint not null check (price_tier between 1 and 40),
  price_kind text not null check (price_kind in ('full','premium')),
  channel text not null check (channel in ('app_store','play_store')),
  status text not null default 'pending'
    check (status in ('pending','claimed','expired')),
  purchase_id uuid,
  created_at timestamptz not null default now(),
  -- A week, so Ask to Buy and other pending payments have time to settle.
  expires_at timestamptz not null default now() + interval '7 days'
);
-- Several open intents per user and product are allowed (no unique index).
create index if not exists collection_purchase_intents_open
  on public.collection_purchase_intents (user_id, product_id, created_at)
  where status <> 'claimed';

create table if not exists public.collection_purchases (
  id uuid primary key default gen_random_uuid(),
  -- Nullable and set null on delete so account deletion keeps working; the
  -- row stays as an accounting record and user_ref keeps the uid for audit.
  user_id uuid references auth.users(id) on delete set null,
  user_ref text not null,
  collection_id text,
  collection_slug text,
  collection_title text,
  author_user_id uuid,
  author_ref text,
  provider text not null
    check (provider in ('app_store','play_store','mac_app_store','stripe')),
  product_id text,
  price_tier smallint check (price_tier between 1 and 40),
  price_kind text check (price_kind in ('full','premium')),
  list_usd_cents integer,
  paid_amount_minor bigint,
  paid_currency text,
  paid_usd_cents integer,
  store_commission_pct numeric,
  tax_pct numeric,
  net_usd_cents integer,
  store_transaction_id text unique,
  rc_transaction_id text unique,
  rc_event_id text,
  stripe_checkout_session_id text unique,
  stripe_payment_intent_id text,
  stripe_customer_id text,
  intent_id uuid references public.collection_purchase_intents(id) on delete set null,
  status text not null default 'active'
    check (status in ('active','credit','refunded','disputed','revoked','duplicate')),
  is_sandbox boolean not null default false,
  expires_at timestamptz,
  granted_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoke_reason text,
  raw jsonb not null default '{}'::jsonb,
  constraint collection_purchases_credit_unassigned
    check (status <> 'credit' or collection_id is null),
  constraint collection_purchases_owned_has_collection
    check (status not in ('active','disputed','duplicate') or collection_id is not null),
  -- Tombstones may not know what was bought; everything else does.
  constraint collection_purchases_priced
    check (status in ('refunded','revoked','disputed')
           or (product_id is not null and price_tier is not null and list_usd_cents is not null)),
  constraint collection_purchases_ladder_price
    check (price_tier is null or list_usd_cents is null
           or list_usd_cents = 999 + (price_tier - 1) * 1000)
);
create unique index if not exists collection_purchases_one_active
  on public.collection_purchases (user_id, collection_id) where status = 'active';
create index if not exists collection_purchases_payment_intent
  on public.collection_purchases (stripe_payment_intent_id)
  where stripe_payment_intent_id is not null;
create index if not exists collection_purchases_user_status
  on public.collection_purchases (user_id, status);
create index if not exists collection_purchases_author
  on public.collection_purchases (author_user_id, granted_at)
  where author_user_id is not null;

create table if not exists public.collection_checkout_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  collection_id text not null,
  collection_slug text not null,
  session_id text not null unique,
  url text not null,
  price_tier smallint not null check (price_tier between 1 and 40),
  price_kind text not null check (price_kind in ('full','premium')),
  expires_at timestamptz not null,
  status text not null default 'open' check (status in ('open','complete','expired')),
  created_at timestamptz not null default now()
);
create index if not exists collection_checkout_sessions_open
  on public.collection_checkout_sessions (user_id, collection_id, price_tier)
  where status = 'open';

create or replace view public.user_collection_ownership
with (security_invoker = true) as
  select user_id, collection_id, provider, granted_at
  from public.collection_purchases
  where status = 'active'
    and collection_id is not null
    and (expires_at is null or expires_at > now());

-- Grants and RLS: clients read their own rows only, never money, author or
-- raw provider payloads. Supabase's default privileges give anon and
-- authenticated full table rights, so revoke everything first.
alter table public.collection_purchase_intents enable row level security;
alter table public.collection_purchases enable row level security;
alter table public.collection_checkout_sessions enable row level security;

revoke all on public.collection_purchase_intents from anon, authenticated;
revoke all on public.collection_purchases from anon, authenticated;
revoke all on public.collection_checkout_sessions from anon, authenticated;
revoke all on public.user_collection_ownership from anon, authenticated;

grant select, insert, update, delete on
  public.collection_purchase_intents,
  public.collection_purchases,
  public.collection_checkout_sessions
  to service_role;
grant select on public.user_collection_ownership to service_role;

grant select (id, user_id, collection_id, collection_slug, collection_title,
              provider, product_id, price_tier, price_kind, status, is_sandbox,
              expires_at, granted_at, revoked_at)
  on public.collection_purchases to authenticated;
grant select (id, user_id, collection_id, collection_slug, product_id,
              price_tier, price_kind, channel, status, created_at, expires_at)
  on public.collection_purchase_intents to authenticated;
grant select (id, user_id, collection_id, collection_slug, price_tier,
              price_kind, status, expires_at, created_at)
  on public.collection_checkout_sessions to authenticated;
grant select on public.user_collection_ownership to authenticated;

drop policy if exists collection_purchases_select_own on public.collection_purchases;
create policy collection_purchases_select_own on public.collection_purchases
  for select to authenticated
  using (user_id = (select auth.uid())
         and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);

drop policy if exists collection_purchase_intents_select_own on public.collection_purchase_intents;
create policy collection_purchase_intents_select_own on public.collection_purchase_intents
  for select to authenticated
  using (user_id = (select auth.uid())
         and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);

drop policy if exists collection_checkout_sessions_select_own on public.collection_checkout_sessions;
create policy collection_checkout_sessions_select_own on public.collection_checkout_sessions
  for select to authenticated
  using (user_id = (select auth.uid())
         and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);

-- ---------------------------------------------------------------------------
-- Write primitives (service role only). Each returns jsonb:
--   {outcome, purchase, ...}. The edge functions decide what to record; these
-- make recording it atomic. They are security definer because they read
-- auth.users, which service_role cannot read; execute is granted to
-- service_role alone (bottom of this file).
-- ---------------------------------------------------------------------------

-- The existing row for any of the provider ids in p_row, if one exists.
create or replace function public.collection_purchase_by_ids(p_row jsonb)
returns public.collection_purchases
language sql stable
security definer
set search_path = public, pg_temp
as $$
  select p.* from public.collection_purchases p
  where (p_row ->> 'store_transaction_id' is not null
         and p.store_transaction_id = p_row ->> 'store_transaction_id')
     or (p_row ->> 'rc_transaction_id' is not null
         and p.rc_transaction_id = p_row ->> 'rc_transaction_id')
     or (p_row ->> 'stripe_checkout_session_id' is not null
         and p.stripe_checkout_session_id = p_row ->> 'stripe_checkout_session_id')
  order by p.granted_at
  limit 1;
$$;

-- Records one paid transaction.
--   p_row: column values (user_id, ids, collection, price, money, status...).
--     status 'active' is a grant, 'credit' an unassigned purchase, 'revoked'
--     a rejected sandbox tombstone.
--   p_on_owned: what an 'active' row becomes when the reader already owns the
--     collection: 'credit' (stores) or 'duplicate' (Stripe, refunded after).
-- outcome:
--   inserted        recorded as asked
--   owned           the reader owned it already; recorded as p_on_owned
--   intent_taken    the intent was claimed by another transaction; recorded as a credit
--   credit_applied  an earlier unassigned credit for this very transaction now opens the collection
--   exists          the transaction is already in the ledger (purchase = that row)
--   refused         a refund or dispute tombstone exists for this payment intent
create or replace function public.collection_record_purchase(
  p_row jsonb,
  p_on_owned text default 'credit'
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rec public.collection_purchases;
  v_row public.collection_purchases;
  v_existing public.collection_purchases;
  v_intent public.collection_purchase_intents;
  v_has_intent boolean := false;
  v_outcome text := 'inserted';
  v_pi text := nullif(p_row ->> 'stripe_payment_intent_id', '');
  v_try int;
begin
  if p_on_owned not in ('credit', 'duplicate') then
    raise exception 'p_on_owned must be credit or duplicate';
  end if;
  v_rec := jsonb_populate_record(null::public.collection_purchases, p_row);
  v_rec.id := coalesce(v_rec.id, gen_random_uuid());
  v_rec.status := coalesce(v_rec.status, 'active');
  v_rec.is_sandbox := coalesce(v_rec.is_sandbox, false);
  v_rec.granted_at := coalesce(v_rec.granted_at, now());
  v_rec.raw := coalesce(v_rec.raw, '{}'::jsonb);
  v_rec.user_ref := coalesce(v_rec.user_ref, v_rec.user_id::text, 'unknown');
  if v_rec.status not in ('active', 'credit', 'revoked') then
    raise exception 'collection_record_purchase records active, credit or revoked rows';
  end if;
  if v_rec.status = 'credit' then v_rec.collection_id := null; end if;
  if v_rec.status = 'revoked' then v_rec.intent_id := null; end if;
  if v_rec.user_id is not null
     and not exists (select 1 from auth.users u where u.id = v_rec.user_id) then
    v_rec.user_id := null;
  end if;

  -- A refund or dispute that arrived first wins over the grant.
  if v_pi is not null then
    perform pg_advisory_xact_lock(hashtextextended('collection_pi:' || v_pi, 0));
    -- Tombstones are the rows with no checkout session. A lost dispute leaves
    -- one 'revoked'; only a won dispute lets the grant through.
    select * into v_existing from public.collection_purchases p
     where p.stripe_payment_intent_id = v_pi
       and p.stripe_checkout_session_id is null
       and (p.status in ('refunded', 'disputed')
            or (p.status = 'revoked'
                and p.revoke_reason is distinct from 'dispute_won'))
     limit 1;
    if found then
      return jsonb_build_object('outcome', 'refused', 'purchase', to_jsonb(v_existing));
    end if;
  end if;

  if v_rec.intent_id is not null then
    select * into v_intent from public.collection_purchase_intents i
     where i.id = v_rec.intent_id
     for update;
    if not found or v_intent.user_id is distinct from v_rec.user_id then
      raise exception 'intent % does not belong to this user', v_rec.intent_id;
    end if;
    v_has_intent := true;
  end if;

  -- Expired sandbox grants stop counting for the unique index too.
  if v_rec.user_id is not null then
    update public.collection_purchases p
       set status = 'revoked', revoked_at = now(), revoke_reason = 'sandbox_expired'
     where p.user_id = v_rec.user_id and p.status = 'active' and p.is_sandbox
       and p.expires_at is not null and p.expires_at <= now();
  end if;

  -- Twice at most: a concurrent writer (the webhook recording this very
  -- transaction as a credit) can win the insert, and the re-read must then
  -- apply the same rules as a row that was there from the start.
  for v_try in 1..2 loop
  v_existing := public.collection_purchase_by_ids(p_row);
  if v_existing.id is not null then
    -- The webhook could not tell which intent this was and kept it as a
    -- credit. The client's claim names the intent: spend that credit now.
    if v_rec.status = 'active' and v_has_intent and v_intent.status <> 'claimed'
       and v_existing.status = 'credit' and v_existing.intent_id is null
       and v_existing.user_id = v_rec.user_id
       and v_existing.product_id = v_rec.product_id
       and not exists (
         select 1 from public.collection_purchases p
          where p.user_id = v_rec.user_id and p.collection_id = v_rec.collection_id
            and p.status = 'active')
    then
      update public.collection_purchases p
         set collection_id = v_rec.collection_id,
             collection_slug = v_rec.collection_slug,
             collection_title = v_rec.collection_title,
             author_user_id = v_rec.author_user_id,
             author_ref = v_rec.author_ref,
             price_kind = v_rec.price_kind,
             intent_id = v_rec.intent_id,
             expires_at = coalesce(p.expires_at, v_rec.expires_at),
             status = 'active'
       where p.id = v_existing.id and p.status = 'credit'
       returning * into v_row;
      if not found then
        -- Another device spent this credit a moment ago.
        return jsonb_build_object('outcome', 'exists', 'purchase',
          to_jsonb(public.collection_purchase_by_ids(p_row)));
      end if;
      update public.collection_purchase_intents i
         set status = 'claimed', purchase_id = v_row.id
       where i.id = v_rec.intent_id;
      return jsonb_build_object('outcome', 'credit_applied', 'purchase', to_jsonb(v_row));
    end if;
    return jsonb_build_object('outcome', 'exists', 'purchase', to_jsonb(v_existing));
  end if;

  if v_rec.status = 'active' and v_has_intent and v_intent.status = 'claimed' then
    -- One intent opens one collection. Keep the money as a credit.
    v_rec.status := 'credit';
    v_rec.collection_id := null;
    v_rec.intent_id := null;
    v_has_intent := false;
    v_outcome := 'intent_taken';
  end if;

  if v_rec.status = 'active' and exists (
       select 1 from public.collection_purchases p
        where p.user_id = v_rec.user_id and p.collection_id = v_rec.collection_id
          and p.status = 'active')
  then
    v_outcome := 'owned';
    v_rec.status := p_on_owned;
    if p_on_owned = 'credit' then v_rec.collection_id := null; end if;
  end if;

  insert into public.collection_purchases select (v_rec).*
  on conflict do nothing
  returning * into v_row;
  exit when v_row.id is not null;
  -- The insert lost to a row for one of these ids: decide again from it.
  continue when (public.collection_purchase_by_ids(p_row)).id is not null;
  exit;
  end loop;

  if v_row.id is null then
    v_existing := public.collection_purchase_by_ids(p_row);
    if v_existing.id is not null then
      return jsonb_build_object('outcome', 'exists', 'purchase', to_jsonb(v_existing));
    end if;
    if v_rec.status <> 'active' then
      raise exception 'collection purchase insert conflicted unexpectedly';
    end if;
    -- Lost the one-active race to another transaction for the same book.
    v_outcome := 'owned';
    v_rec.status := p_on_owned;
    if p_on_owned = 'credit' then v_rec.collection_id := null; end if;
    insert into public.collection_purchases select (v_rec).*
    on conflict do nothing
    returning * into v_row;
    if v_row.id is null then
      v_existing := public.collection_purchase_by_ids(p_row);
      return jsonb_build_object('outcome', 'exists', 'purchase', to_jsonb(v_existing));
    end if;
  end if;

  if v_has_intent then
    update public.collection_purchase_intents i
       set status = 'claimed', purchase_id = v_row.id
     where i.id = v_rec.intent_id;
  end if;

  return jsonb_build_object('outcome', v_outcome, 'purchase', to_jsonb(v_row));
end;
$$;

-- Opens a purchase intent, or spends a matching credit instead.
--   p_intent: user_id, collection_id, collection_slug, collection_title,
--     author_user_id, author_ref, product_id, price_tier, price_kind, channel.
--   p_allow_sandbox: whether sandbox credits may be spent (allowlisted testers).
-- outcome: owned | credit {purchase, intent} | intent {intent}
create or replace function public.collection_open_intent(
  p_intent jsonb,
  p_allow_sandbox boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := (p_intent ->> 'user_id')::uuid;
  v_collection text := p_intent ->> 'collection_id';
  v_product text := p_intent ->> 'product_id';
  v_credit uuid;
  v_intent public.collection_purchase_intents;
  v_row public.collection_purchases;
begin
  update public.collection_purchases p
     set status = 'revoked', revoked_at = now(), revoke_reason = 'sandbox_expired'
   where p.user_id = v_user and p.status = 'active' and p.is_sandbox
     and p.expires_at is not null and p.expires_at <= now();

  if exists (select 1 from public.collection_purchases p
              where p.user_id = v_user and p.collection_id = v_collection
                and p.status = 'active') then
    return jsonb_build_object('outcome', 'owned');
  end if;

  select p.id into v_credit from public.collection_purchases p
   where p.user_id = v_user and p.status = 'credit' and p.product_id = v_product
     and (p_allow_sandbox or not p.is_sandbox)
     and (p.expires_at is null or p.expires_at > now())
   order by p.granted_at
   limit 1
   for update skip locked;

  if v_credit is not null then
    begin
      insert into public.collection_purchase_intents
        (user_id, collection_id, collection_slug, product_id, price_tier,
         price_kind, channel, status, purchase_id)
      values (v_user, v_collection, p_intent ->> 'collection_slug', v_product,
              (p_intent ->> 'price_tier')::smallint, p_intent ->> 'price_kind',
              p_intent ->> 'channel', 'claimed', v_credit)
      returning * into v_intent;
      update public.collection_purchases p
         set collection_id = v_collection,
             collection_slug = p_intent ->> 'collection_slug',
             collection_title = p_intent ->> 'collection_title',
             author_user_id = nullif(p_intent ->> 'author_user_id', '')::uuid,
             author_ref = p_intent ->> 'author_ref',
             price_kind = p_intent ->> 'price_kind',
             intent_id = v_intent.id,
             status = 'active'
       where p.id = v_credit and p.status = 'credit'
       returning * into v_row;
    exception when unique_violation then
      -- Another device granted the same collection a moment ago.
      return jsonb_build_object('outcome', 'owned');
    end;
    return jsonb_build_object('outcome', 'credit', 'purchase', to_jsonb(v_row),
                              'intent', to_jsonb(v_intent));
  end if;

  update public.collection_purchase_intents i
     set status = 'expired'
   where i.user_id = v_user and i.status = 'pending' and i.expires_at <= now();

  insert into public.collection_purchase_intents
    (user_id, collection_id, collection_slug, product_id, price_tier,
     price_kind, channel)
  values (v_user, v_collection, p_intent ->> 'collection_slug', v_product,
          (p_intent ->> 'price_tier')::smallint, p_intent ->> 'price_kind',
          p_intent ->> 'channel')
  returning * into v_intent;
  return jsonb_build_object('outcome', 'intent', 'intent', to_jsonb(v_intent));
end;
$$;

-- A store refund (RevenueCat CANCELLATION for REFUND, CUSTOMER_SUPPORT, FRAUD).
--   p_row: store_transaction_id (required), plus tombstone columns
--     (user_id, provider, product_id, price_tier, rc_event_id, raw).
-- outcome: refunded | unchanged | tombstone
create or replace function public.collection_store_reversal(
  p_row jsonb,
  p_reason text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_txn text := nullif(p_row ->> 'store_transaction_id', '');
  v_rec public.collection_purchases;
  v_row public.collection_purchases;
  v_try int;
begin
  if v_txn is null then raise exception 'store_transaction_id is required'; end if;
  for v_try in 1..3 loop
    update public.collection_purchases p
       set status = 'refunded', revoked_at = now(), revoke_reason = p_reason
     where p.store_transaction_id = v_txn
       and p.status in ('active', 'credit', 'disputed')
     returning * into v_row;
    if found then
      return jsonb_build_object('outcome', 'refunded', 'purchase', to_jsonb(v_row));
    end if;
    select * into v_row from public.collection_purchases p
     where p.store_transaction_id = v_txn;
    if found then
      return jsonb_build_object('outcome', 'unchanged', 'purchase', to_jsonb(v_row));
    end if;
    -- No row yet: leave a tombstone so a later claim or reconcile is refused.
    v_rec := jsonb_populate_record(null::public.collection_purchases, p_row);
    v_rec.id := gen_random_uuid();
    v_rec.collection_id := null;
    v_rec.status := 'refunded';
    v_rec.is_sandbox := coalesce(v_rec.is_sandbox, false);
    v_rec.granted_at := now();
    v_rec.revoked_at := now();
    v_rec.revoke_reason := p_reason;
    v_rec.raw := coalesce(v_rec.raw, '{}'::jsonb);
    v_rec.user_ref := coalesce(v_rec.user_ref, v_rec.user_id::text, 'unknown');
    if v_rec.user_id is not null
       and not exists (select 1 from auth.users u where u.id = v_rec.user_id) then
      v_rec.user_id := null;
    end if;
    insert into public.collection_purchases select (v_rec).*
    on conflict do nothing
    returning * into v_row;
    if v_row.id is not null then
      return jsonb_build_object('outcome', 'tombstone', 'purchase', to_jsonb(v_row));
    end if;
  end loop;
  raise exception 'collection_store_reversal could not settle %', v_txn;
end;
$$;

-- A Stripe refund or dispute, keyed by payment intent.
--   p_event: refunded | disputed | dispute_won | dispute_lost
--   p_row: tombstone columns (user_id, collection_slug, product_id, price_tier,
--     price_kind, raw) used when no row exists for the payment intent.
-- outcome: changed | unchanged | tombstone; refund_needed lists purchase ids
-- that became duplicates (a won dispute on a book the reader re-bought).
create or replace function public.collection_stripe_reversal(
  p_payment_intent text,
  p_event text,
  p_reason text,
  p_row jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rec public.collection_purchases;
  v_row public.collection_purchases;
  v_changed jsonb := '[]'::jsonb;
  v_refund jsonb := '[]'::jsonb;
begin
  if p_payment_intent is null or p_payment_intent = '' then
    raise exception 'payment intent is required';
  end if;
  if p_event not in ('refunded', 'disputed', 'dispute_won', 'dispute_lost') then
    raise exception 'unknown reversal %', p_event;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('collection_pi:' || p_payment_intent, 0));

  for v_row in
    select * from public.collection_purchases p
     where p.stripe_payment_intent_id = p_payment_intent
     order by p.granted_at
     for update
  loop
    if p_event = 'refunded' and v_row.status in ('active', 'disputed') then
      update public.collection_purchases p
         set status = 'refunded', revoked_at = now(), revoke_reason = p_reason
       where p.id = v_row.id returning * into v_row;
      v_changed := v_changed || to_jsonb(v_row);
    elsif p_event = 'disputed' and v_row.status = 'active' then
      update public.collection_purchases p
         set status = 'disputed', revoked_at = now(), revoke_reason = p_reason
       where p.id = v_row.id returning * into v_row;
      v_changed := v_changed || to_jsonb(v_row);
    elsif p_event = 'dispute_won' and v_row.status = 'disputed' then
      if v_row.stripe_checkout_session_id is null then
        -- A tombstone from a dispute that beat the grant: the grant may land now.
        update public.collection_purchases p
           set status = 'revoked', revoke_reason = 'dispute_won'
         where p.id = v_row.id returning * into v_row;
      elsif exists (select 1 from public.collection_purchases o
                     where o.user_id = v_row.user_id
                       and o.collection_id = v_row.collection_id
                       and o.status = 'active' and o.id <> v_row.id) then
        update public.collection_purchases p
           set status = 'duplicate', revoke_reason = 'dispute_won_rebought'
         where p.id = v_row.id returning * into v_row;
        v_refund := v_refund || to_jsonb(v_row.id);
      else
        update public.collection_purchases p
           set status = 'active', revoked_at = null, revoke_reason = null
         where p.id = v_row.id returning * into v_row;
      end if;
      v_changed := v_changed || to_jsonb(v_row);
    elsif p_event = 'dispute_lost' and v_row.status = 'disputed' then
      update public.collection_purchases p
         set status = 'revoked', revoked_at = now(), revoke_reason = p_reason
       where p.id = v_row.id returning * into v_row;
      v_changed := v_changed || to_jsonb(v_row);
    end if;
  end loop;

  if jsonb_array_length(v_changed) > 0 then
    return jsonb_build_object('outcome', 'changed', 'purchases', v_changed,
                              'refund_needed', v_refund);
  end if;

  if p_event in ('refunded', 'disputed') and not exists (
       select 1 from public.collection_purchases p
        where p.stripe_payment_intent_id = p_payment_intent) then
    v_rec := jsonb_populate_record(null::public.collection_purchases, p_row);
    v_rec.id := gen_random_uuid();
    v_rec.provider := 'stripe';
    v_rec.stripe_payment_intent_id := p_payment_intent;
    v_rec.stripe_checkout_session_id := null;
    -- A refund tombstone names no collection. A dispute tombstone must (the
    -- owned_has_collection check), and is told apart by its missing session.
    if p_event = 'refunded' then v_rec.collection_id := null; end if;
    v_rec.status := p_event;
    v_rec.is_sandbox := false;
    v_rec.granted_at := now();
    v_rec.revoked_at := now();
    v_rec.revoke_reason := p_reason;
    v_rec.raw := coalesce(v_rec.raw, '{}'::jsonb);
    v_rec.user_ref := coalesce(v_rec.user_ref, v_rec.user_id::text, 'unknown');
    if v_rec.user_id is not null
       and not exists (select 1 from auth.users u where u.id = v_rec.user_id) then
      v_rec.user_id := null;
    end if;
    insert into public.collection_purchases select (v_rec).* returning * into v_row;
    return jsonb_build_object('outcome', 'tombstone', 'purchases',
                              jsonb_build_array(to_jsonb(v_row)), 'refund_needed', '[]'::jsonb);
  end if;

  return jsonb_build_object('outcome', 'unchanged', 'purchases', '[]'::jsonb,
                            'refund_needed', '[]'::jsonb);
end;
$$;

revoke all on function public.collection_purchase_by_ids(jsonb) from public, anon, authenticated;
revoke all on function public.collection_record_purchase(jsonb, text) from public, anon, authenticated;
revoke all on function public.collection_open_intent(jsonb, boolean) from public, anon, authenticated;
revoke all on function public.collection_store_reversal(jsonb, text) from public, anon, authenticated;
revoke all on function public.collection_stripe_reversal(text, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.collection_purchase_by_ids(jsonb) to service_role;
grant execute on function public.collection_record_purchase(jsonb, text) to service_role;
grant execute on function public.collection_open_intent(jsonb, boolean) to service_role;
grant execute on function public.collection_store_reversal(jsonb, text) to service_role;
grant execute on function public.collection_stripe_reversal(text, text, text, jsonb) to service_role;

comment on table public.collection_purchases is
  'Paid collection ownership ledger (Trello #1457). Service role writes only; see docs/collections-marketplace/CONTRACT.md §3.';
