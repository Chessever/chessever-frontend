-- Collection sales attribution and affiliate publishing (Trello #1457,
-- docs/collections-marketplace/CONTRACT.md §11.4 and §11.5).
--
-- Additive only:
--   1. collection_purchases.referral_code: the buyer's affiliate code at grant
--      time, written by collection_record_purchase itself (the one write path
--      for App Store, Play, Mac App Store and Stripe), never by a client.
--      Column grants keep it out of client reach like the money columns.
--   2. my_publisher_eligibility(): whether the caller is an active affiliate,
--      read by gamebase to answer /api/superadmin/me with role publisher.
--   3. affiliate_collection_stats(from, to): the caller's own collection sales,
--      as author and as referrer.
--
-- No mode list lives in this database: collection modes (including the new
-- premium_or_paid, §11.1) are gamebase's collection.access. Intents and
-- purchases store only price_kind full|premium, and premium_or_paid buys are
-- always full, so no check here changes.
--
-- An affiliate is identified as the partner dashboard identifies them: the
-- affiliates row whose email is the caller's confirmed account email
-- (affiliates has no user id; RLS "Affiliates can read own row" and
-- claim_partner_link match on lower(btrim(email))). "Active" is
-- affiliates.is_active = true, the only status column the table has.

alter table public.collection_purchases
  add column if not exists referral_code text;

comment on column public.collection_purchases.referral_code is
  'The buyer''s affiliate_referrals.affiliate_code at grant time (CONTRACT §11.5). Written by collection_record_purchase; service role only.';

create index if not exists collection_purchases_referral
  on public.collection_purchases (referral_code, granted_at)
  where referral_code is not null;

-- Every row recorded before this migration is attributed the same way a new
-- one is. Sandbox purchases only take a sandbox referral and vice versa, as
-- the subscription attribution in revenuecat-webhook does.
update public.collection_purchases p
   set referral_code = r.affiliate_code
  from public.affiliate_referrals r
 where p.referral_code is null
   and p.user_id is not null
   and r.referred_user_id = p.user_id
   and r.is_sandbox is not distinct from p.is_sandbox;

-- The client column grants of 20261202120000 already list columns one by one,
-- so referral_code is not readable by authenticated. Say so explicitly, in
-- case a later migration grants the table wholesale by mistake.
revoke select (referral_code) on public.collection_purchases from anon, authenticated;

-- ---------------------------------------------------------------------------
-- collection_record_purchase, redefined in full: every behaviour of
-- 20261202120000 is unchanged; the only addition is the referral_code fill
-- right after the row is read from p_row.
-- ---------------------------------------------------------------------------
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

  -- §11.5: the buyer's affiliate code at grant time, unless the caller (a
  -- service-role edge function) named one. A sandbox purchase takes only a
  -- sandbox referral and a real one only a real referral.
  if nullif(btrim(v_rec.referral_code), '') is null then
    v_rec.referral_code := null;
    if v_rec.user_id is not null then
      select r.affiliate_code into v_rec.referral_code
        from public.affiliate_referrals r
       where r.referred_user_id = v_rec.user_id
         and r.is_sandbox is not distinct from v_rec.is_sandbox
       limit 1;
    end if;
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
             referral_code = coalesce(p.referral_code, v_rec.referral_code),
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

revoke all on function public.collection_record_purchase(jsonb, text) from public, anon, authenticated;
grant execute on function public.collection_record_purchase(jsonb, text) to service_role;

-- ---------------------------------------------------------------------------
-- The caller's affiliate rows: the affiliates whose email is the caller's
-- confirmed, non-anonymous account email. Internal helper (no client grant).
-- ---------------------------------------------------------------------------
create or replace function public.collection_caller_affiliates()
returns setof public.affiliates
language sql stable
security definer
set search_path = ''
as $$
  select a.*
    from public.affiliates a
    join auth.users u on u.id = auth.uid()
   where auth.uid() is not null
     and not coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false)
     and coalesce(u.is_anonymous, false) = false
     and u.email_confirmed_at is not null
     and nullif(btrim(u.email), '') is not null
     and a.email is not null
     and lower(btrim(a.email)) = lower(btrim(u.email));
$$;
revoke all on function public.collection_caller_affiliates() from public, anon, authenticated;

-- §11.4: {affiliate: bool, affiliateCode: text|null} for the caller.
-- affiliate is true only for an is_active row; affiliateCode is that row's code.
create or replace function public.my_publisher_eligibility()
returns jsonb
language sql stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select jsonb_build_object('affiliate', true, 'affiliateCode', a.code)
       from public.collection_caller_affiliates() a
      where a.is_active is true
      order by a.created_at nulls last, a.code
      limit 1),
    jsonb_build_object('affiliate', false, 'affiliateCode', null)
  );
$$;
revoke all on function public.my_publisher_eligibility() from public, anon, authenticated;
grant execute on function public.my_publisher_eligibility() to authenticated;

comment on function public.my_publisher_eligibility() is
  'CONTRACT §11.4: whether the caller is an active affiliate (affiliates.is_active, matched by confirmed account email). Read by gamebase /api/superadmin/me.';

-- ---------------------------------------------------------------------------
-- §11.5: the caller's own collection sales between p_from (inclusive) and
-- p_to (exclusive), by granted_at. Two sections:
--   authored  rows whose author_user_id is the caller;
--   referred  rows whose referral_code is one of the caller's affiliate codes
--             (any of their affiliate rows, active or not: it is their history).
-- A sale is a row that names a collection and was a real grant: active,
-- refunded, disputed or revoked, never a credit (no collection yet, it counts
-- once spent), a duplicate (refunded automatically) or a tombstone (a reversal
-- that arrived before any grant). Sandbox rows never count.
--   purchases        sales
--   refunds          sales now refunded or revoked (a lost dispute)
--   disputed         sales with an open dispute
--   gross_usd_cents  what buyers paid in USD (paid_usd_cents, else list price)
--   refunded_usd_cents  gross of the refunds
--   net_usd_cents    net after store or Stripe fees, of sales not reversed;
--                    known only once the store or Stripe reported it
--   net_unknown      sales not reversed whose net is not reported yet
-- ---------------------------------------------------------------------------
create or replace function public.affiliate_collection_stats(
  p_from timestamptz,
  p_to timestamptz
) returns jsonb
language plpgsql stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_codes text[];
  v_result jsonb;
begin
  if v_uid is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Sign in to read collection sales.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to <= p_from then
    raise exception 'p_from must be before p_to' using errcode = '22023';
  end if;
  if p_to - p_from > interval '400 days' then
    raise exception 'The range is at most 400 days' using errcode = '22023';
  end if;

  select coalesce(array_agg(a.code), '{}') into v_codes
    from public.collection_caller_affiliates() a;

  with sales as (
    select p.*,
           (p.author_user_id = v_uid) as authored,
           (p.referral_code is not null and p.referral_code = any (v_codes)) as referred,
           (p.status in ('refunded', 'revoked')) as reversed,
           coalesce(p.paid_usd_cents, p.list_usd_cents, 0)::bigint as gross
      from public.collection_purchases p
     where p.granted_at >= p_from and p.granted_at < p_to
       and not p.is_sandbox
       and p.collection_id is not null
       and p.status in ('active', 'refunded', 'disputed', 'revoked')
       and coalesce(p.revoke_reason, '') not in ('sandbox_rejected', 'sandbox_expired')
       -- A Stripe row with no checkout session is a reversal tombstone.
       and not (p.provider = 'stripe' and p.stripe_checkout_session_id is null)
       and (p.author_user_id = v_uid
            or (p.referral_code is not null and p.referral_code = any (v_codes)))
  ),
  scoped as (
    select 'authored'::text as section, s.* from sales s where s.authored
    union all
    select 'referred'::text as section, s.* from sales s where s.referred
  ),
  metrics as (
    select section,
           provider,
           (granted_at at time zone 'UTC')::date as day,
           collection_id,
           collection_slug,
           collection_title,
           1 as purchases,
           (case when reversed then 1 else 0 end) as refunds,
           (case when status = 'disputed' then 1 else 0 end) as disputed,
           gross,
           (case when reversed then gross else 0 end) as refunded_gross,
           (case when not reversed then coalesce(net_usd_cents, 0) else 0 end)::bigint as net,
           (case when not reversed and net_usd_cents is null then 1 else 0 end) as net_unknown
      from scoped
  ),
  sections as (
    select unnest(array['authored', 'referred']) as section
  ),
  totals as (
    select sec.section,
           jsonb_build_object(
             'purchases', coalesce(sum(m.purchases), 0),
             'refunds', coalesce(sum(m.refunds), 0),
             'disputed', coalesce(sum(m.disputed), 0),
             'gross_usd_cents', coalesce(sum(m.gross), 0),
             'refunded_usd_cents', coalesce(sum(m.refunded_gross), 0),
             'net_usd_cents', coalesce(sum(m.net), 0),
             'net_unknown', coalesce(sum(m.net_unknown), 0)
           ) as body
      from sections sec
      left join metrics m on m.section = sec.section
     group by sec.section
  ),
  by_provider as (
    select section,
           jsonb_object_agg(provider, jsonb_build_object(
             'purchases', purchases, 'refunds', refunds, 'disputed', disputed,
             'gross_usd_cents', gross, 'refunded_usd_cents', refunded_gross,
             'net_usd_cents', net, 'net_unknown', net_unknown)) as body
      from (select section, provider,
                   sum(purchases) purchases, sum(refunds) refunds,
                   sum(disputed) disputed, sum(gross) gross,
                   sum(refunded_gross) refunded_gross, sum(net) net,
                   sum(net_unknown) net_unknown
              from metrics group by section, provider) g
     group by section
  ),
  by_day as (
    select section,
           jsonb_agg(jsonb_build_object(
             'day', to_char(day, 'YYYY-MM-DD'),
             'purchases', purchases, 'refunds', refunds, 'disputed', disputed,
             'gross_usd_cents', gross, 'refunded_usd_cents', refunded_gross,
             'net_usd_cents', net, 'net_unknown', net_unknown)
             order by day) as body
      from (select section, day,
                   sum(purchases) purchases, sum(refunds) refunds,
                   sum(disputed) disputed, sum(gross) gross,
                   sum(refunded_gross) refunded_gross, sum(net) net,
                   sum(net_unknown) net_unknown
              from metrics group by section, day) g
     group by section
  ),
  per_collection_provider as (
    select section, collection_id, provider,
           sum(purchases) purchases, sum(refunds) refunds,
           sum(disputed) disputed, sum(gross) gross,
           sum(refunded_gross) refunded_gross, sum(net) net,
           sum(net_unknown) net_unknown
      from metrics group by section, collection_id, provider
  ),
  per_collection as (
    select g.section,
           jsonb_agg(jsonb_build_object(
             'collection_id', g.collection_id,
             'collection_slug', g.collection_slug,
             'collection_title', g.collection_title,
             'purchases', g.purchases, 'refunds', g.refunds,
             'disputed', g.disputed,
             'gross_usd_cents', g.gross,
             'refunded_usd_cents', g.refunded_gross,
             'net_usd_cents', g.net, 'net_unknown', g.net_unknown,
             'by_provider', (
               select jsonb_object_agg(cp.provider, jsonb_build_object(
                 'purchases', cp.purchases, 'refunds', cp.refunds,
                 'disputed', cp.disputed, 'gross_usd_cents', cp.gross,
                 'refunded_usd_cents', cp.refunded_gross,
                 'net_usd_cents', cp.net, 'net_unknown', cp.net_unknown))
                 from per_collection_provider cp
                where cp.section = g.section
                  and cp.collection_id = g.collection_id))
             order by g.gross desc, g.collection_id) as body
      from (select section, collection_id,
                   -- The newest slug and title the ledger holds for it.
                   (array_agg(collection_slug order by collection_slug is null, day desc))[1] collection_slug,
                   (array_agg(collection_title order by collection_title is null, day desc))[1] collection_title,
                   sum(purchases) purchases, sum(refunds) refunds,
                   sum(disputed) disputed, sum(gross) gross,
                   sum(refunded_gross) refunded_gross, sum(net) net,
                   sum(net_unknown) net_unknown
              from metrics group by section, collection_id) g
     group by g.section
  )
  select jsonb_build_object(
           'from', p_from,
           'to', p_to,
           'currency', 'usd',
           'affiliate_codes', to_jsonb(v_codes),
           'authored', (
             select jsonb_build_object(
               'totals', t.body,
               'by_provider', coalesce((select bp.body from by_provider bp where bp.section = t.section), '{}'::jsonb),
               'by_day', coalesce((select bd.body from by_day bd where bd.section = t.section), '[]'::jsonb),
               'collections', coalesce((select pc.body from per_collection pc where pc.section = t.section), '[]'::jsonb))
               from totals t where t.section = 'authored'),
           'referred', (
             select jsonb_build_object(
               'totals', t.body,
               'by_provider', coalesce((select bp.body from by_provider bp where bp.section = t.section), '{}'::jsonb),
               'by_day', coalesce((select bd.body from by_day bd where bd.section = t.section), '[]'::jsonb),
               'collections', coalesce((select pc.body from per_collection pc where pc.section = t.section), '[]'::jsonb))
               from totals t where t.section = 'referred')
         ) into v_result;
  return v_result;
end;
$$;
revoke all on function public.affiliate_collection_stats(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.affiliate_collection_stats(timestamptz, timestamptz) to authenticated;

comment on function public.affiliate_collection_stats(timestamptz, timestamptz) is
  'CONTRACT §11.5: the caller''s own collection sales (authored, and bought by readers they referred), sandbox excluded. Views come from gamebase.';
