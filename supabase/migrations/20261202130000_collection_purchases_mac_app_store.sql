-- Mac App Store collection sales (Trello #1457, docs/collections-marketplace/CONTRACT.md §9).
--
-- Additive only. The Mac App Store edition buys a collection through RevenueCat
-- like the phone, on channel 'mac_app_store' with its own product ids: 'mac_'
-- plus the col_ id (mac_col_0999 ... mac_col_39999). This widens the two checks
-- on collection_purchase_intents that only knew the phone; every row the old
-- checks allowed is still allowed, and nothing else changes.
--
-- collection_purchases already accepts provider 'mac_app_store' and has no
-- product id check, and the write functions of 20261202120000 copy channel and
-- product id from their input, so none of them needs to change. Sales stay off
-- until 'mac_app_store' is in COLLECTION_SALES_CHANNELS (gamebase and the edge
-- functions); until then no Mac intent is ever opened.

do $$
declare
  v_constraint record;
begin
  -- Drop the column checks on channel and product_id, whatever they are named
  -- (Postgres names an inline check <table>_<column>_check).
  for v_constraint in
    select c.conname
      from pg_constraint c
      join pg_attribute a
        on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
     where c.conrelid = 'public.collection_purchase_intents'::regclass
       and c.contype = 'c'
       and array_length(c.conkey, 1) = 1
       and a.attname in ('channel', 'product_id')
  loop
    execute format('alter table public.collection_purchase_intents drop constraint %I',
                   v_constraint.conname);
  end loop;
end $$;

-- The checks this file adds, so it can be applied again safely.
alter table public.collection_purchase_intents
  drop constraint if exists collection_purchase_intents_channel_check,
  drop constraint if exists collection_purchase_intents_product_id_check;

alter table public.collection_purchase_intents
  add constraint collection_purchase_intents_channel_check
    check (channel in ('app_store', 'play_store', 'mac_app_store'));

-- A Mac intent names the Mac product, a phone intent the col_ product.
alter table public.collection_purchase_intents
  add constraint collection_purchase_intents_product_id_check
    check (case when channel = 'mac_app_store'
                then product_id ~ '^mac_col_[0-9]{4,5}$'
                else product_id ~ '^col_[0-9]{4,5}$' end);

comment on column public.collection_purchase_intents.channel is
  'app_store | play_store | mac_app_store (CONTRACT §9). Mac intents use mac_col_ product ids.';
