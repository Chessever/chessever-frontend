-- Repertoire on the account: every saved opening and position, the star and
-- the feed filters, in step between the phone, desktop and app.chessever.com.
--
-- Contract: _hubs/chessever/contracts/repertoire-sync-contract.md (outside
-- this repository; the rules are restated here).
--
-- * repertoire_entries: one row per saved opening or position. Last write
--   wins per row by the client's updated_at; a removal is a tombstone
--   (deleted_at), so an offline device merges instead of resurrecting or
--   losing entries. The trigger skips an update that is not newer, so any
--   write path (PostgREST upsert included) obeys it.
-- * repertoire_settings: one row per user. The star and the filters are two
--   independent last-write-wins groups.
-- * repertoire_alerts, the push subscription, is now derived from these rows
--   (repertoire_sync_alerts) whenever they change: the union of the live
--   entries' match criteria, enabled when the star is 'notify'. Synced apps
--   no longer call set_repertoire_alerts, so one device cannot overwrite
--   another's subscription. Older builds still can; the next synced change
--   replaces their write with the synced union.
-- * Both tables are in supabase_realtime; RLS lets a reader see and write
--   only their own rows. No client delete: rows leave with the account.
--
-- Additive: two new tables, their trigger functions, one derive function,
-- two publication entries. Nothing existing is altered or dropped.

begin;

create table public.repertoire_entries (
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null,
  entry_key text not null,
  -- The entry exactly as the apps' toJson() writes it.
  data jsonb not null,
  -- Position: its four-field key. Opening: the end key of a named line that
  -- replays, else null.
  position_key text,
  -- What this one entry matches games by (RepertoireMatch).
  match_position_keys text[] not null default '{}',
  match_eco_codes text[] not null default '{}',
  match_unindexed_eco_codes text[] not null default '{}',
  sort_order double precision not null default 0,
  created_at timestamptz not null default now(),
  -- The client's clock of the last change: the last-write-wins clock.
  updated_at timestamptz not null default now(),
  -- Tombstone.
  deleted_at timestamptz,
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, kind, entry_key),
  constraint repertoire_entries_kind_known check (kind in ('opening', 'position')),
  constraint repertoire_entries_key_length check (
    char_length(entry_key) between 1 and 4096
  ),
  constraint repertoire_entries_data_object check (
    jsonb_typeof(data) = 'object' and pg_column_size(data) < 16384
  ),
  constraint repertoire_entries_position_key_length check (
    position_key is null or char_length(position_key) <= 256
  ),
  constraint repertoire_entries_sort_finite check (
    sort_order > '-1e15'::double precision and sort_order < '1e15'::double precision
  )
);

comment on table public.repertoire_entries is
  'Saved Repertoire openings and positions per account, synced between the ChessEver apps: last write wins by updated_at, removals are tombstones (deleted_at).';

create table public.repertoire_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  star text not null default 'off',
  star_updated_at timestamptz not null default now(),
  pace text not null default 'all',
  min_rating integer not null default 0,
  max_rating integer not null default 3500,
  sorts jsonb not null default '[]',
  filters_updated_at timestamptz not null default now(),
  server_updated_at timestamptz not null default clock_timestamp(),
  constraint repertoire_settings_star_known check (
    star in ('off', 'quiet', 'notify')
  ),
  constraint repertoire_settings_pace_known check (
    pace in ('all', 'rapid', 'blitz', 'classical')
  ),
  constraint repertoire_settings_rating_range check (
    min_rating between 0 and 3500 and max_rating between 0 and 3500
  ),
  constraint repertoire_settings_sorts_array check (
    jsonb_typeof(sorts) = 'array' and jsonb_array_length(sorts) <= 8
  )
);

comment on table public.repertoire_settings is
  'Repertoire star and feed filters per account, synced between the ChessEver apps: the star and the filters are separate last-write-wins groups.';

alter table public.repertoire_entries enable row level security;
alter table public.repertoire_settings enable row level security;

revoke all on public.repertoire_entries from public, anon, authenticated;
revoke all on public.repertoire_settings from public, anon, authenticated;
grant select, insert, update on public.repertoire_entries to authenticated;
grant select, insert, update on public.repertoire_settings to authenticated;
grant all on public.repertoire_entries to service_role;
grant all on public.repertoire_settings to service_role;

create policy repertoire_entries_select_own on public.repertoire_entries
  for select to authenticated using (user_id = (select auth.uid()));
create policy repertoire_entries_insert_own on public.repertoire_entries
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy repertoire_entries_update_own on public.repertoire_entries
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy repertoire_settings_select_own on public.repertoire_settings
  for select to authenticated using (user_id = (select auth.uid()));
create policy repertoire_settings_insert_own on public.repertoire_settings
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy repertoire_settings_update_own on public.repertoire_settings
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Exact ECO codes as the subscription takes them.
create or replace function public.repertoire_clean_eco_codes(p_codes text[])
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(code order by code), '{}')
  from (
    select distinct upper(btrim(c)) as code
    from pg_catalog.unnest(coalesce(p_codes, '{}')) c
    where c ~* '^\s*[a-z][0-9]{2}\s*$'
    limit 1024
  ) clean;
$$;

-- Four-field FEN keys as the subscription takes them.
create or replace function public.repertoire_clean_position_keys(p_keys text[])
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(k order by k), '{}')
  from (
    select distinct btrim(c) as k
    from pg_catalog.unnest(coalesce(p_keys, '{}')) c
    where char_length(btrim(c)) between 10 and 256
      and btrim(c) like '%/%/%/%'
    limit 1024
  ) clean;
$$;

revoke all on function public.repertoire_clean_eco_codes(text[]) from public, anon;
revoke all on function public.repertoire_clean_position_keys(text[]) from public, anon;
grant execute on function public.repertoire_clean_eco_codes(text[]) to authenticated, service_role;
grant execute on function public.repertoire_clean_position_keys(text[]) to authenticated, service_role;

-- Last write wins, clamped clocks, cleaned criteria.
create or replace function public.repertoire_entries_before_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.updated_at > now() + interval '5 minutes' then
    new.updated_at := now();
  end if;
  if new.created_at > now() + interval '5 minutes' then
    new.created_at := now();
  end if;

  if tg_op = 'UPDATE' then
    if new.updated_at <= old.updated_at then
      -- Not newer: the stored row stands. No error, so a batch upsert
      -- applies the rows that are newer and skips the rest.
      return null;
    end if;
    new.created_at := old.created_at;
  end if;

  if new.kind = 'opening' then
    if jsonb_typeof(new.data->'eco') is distinct from 'string'
       or btrim(new.data->>'eco') = ''
       or jsonb_typeof(new.data->'label') is distinct from 'string'
       or btrim(new.data->>'label') = '' then
      raise exception 'repertoire opening needs eco and label'
        using errcode = '23514';
    end if;
  else
    if jsonb_typeof(new.data->'fen') is distinct from 'string'
       or btrim(new.data->>'fen') = ''
       or jsonb_typeof(new.data->'title') is distinct from 'string'
       or btrim(new.data->>'title') = '' then
      raise exception 'repertoire position needs fen and title'
        using errcode = '23514';
    end if;
  end if;

  new.match_eco_codes := public.repertoire_clean_eco_codes(new.match_eco_codes);
  new.match_unindexed_eco_codes :=
    public.repertoire_clean_eco_codes(new.match_unindexed_eco_codes);
  new.match_position_keys :=
    public.repertoire_clean_position_keys(new.match_position_keys);
  new.server_updated_at := clock_timestamp();
  return new;
end;
$$;

create trigger repertoire_entries_before_write
  before insert or update on public.repertoire_entries
  for each row execute function public.repertoire_entries_before_write();

-- At most 2000 rows per reader, tombstones included.
create or replace function public.repertoire_entries_after_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.repertoire_entries e
      where e.user_id = new.user_id) > 2000 then
    raise exception 'repertoire holds at most 2000 entries'
      using errcode = '23514';
  end if;
  return null;
end;
$$;

create trigger repertoire_entries_after_insert
  after insert on public.repertoire_entries
  for each row execute function public.repertoire_entries_after_insert();

-- Two last-write-wins groups: the star, and the filters.
create or replace function public.repertoire_settings_before_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.star_updated_at > now() + interval '5 minutes' then
    new.star_updated_at := now();
  end if;
  if new.filters_updated_at > now() + interval '5 minutes' then
    new.filters_updated_at := now();
  end if;
  if new.min_rating > new.max_rating then
    select new.max_rating, new.min_rating into new.min_rating, new.max_rating;
  end if;

  if tg_op = 'UPDATE' then
    if new.star_updated_at <= old.star_updated_at then
      new.star := old.star;
      new.star_updated_at := old.star_updated_at;
    end if;
    if new.filters_updated_at <= old.filters_updated_at then
      new.pace := old.pace;
      new.min_rating := old.min_rating;
      new.max_rating := old.max_rating;
      new.sorts := old.sorts;
      new.filters_updated_at := old.filters_updated_at;
    end if;
    if new.star = old.star
       and new.star_updated_at = old.star_updated_at
       and new.pace = old.pace
       and new.min_rating = old.min_rating
       and new.max_rating = old.max_rating
       and new.sorts = old.sorts
       and new.filters_updated_at = old.filters_updated_at then
      return null;
    end if;
  end if;

  new.server_updated_at := clock_timestamp();
  return new;
end;
$$;

create trigger repertoire_settings_before_write
  before insert or update on public.repertoire_settings
  for each row execute function public.repertoire_settings_before_write();

-- The push subscription of [p_user], from their synced rows. Replaces the
-- row (removals shrink it). Only for a reader who has synced settings; an
-- account that never synced keeps the row set_repertoire_alerts wrote.
create or replace function public.repertoire_sync_alerts(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  s record;
  v_codes text[];
  v_keys text[];
  v_unindexed text[];
begin
  select * into s from public.repertoire_settings where user_id = p_user;
  if not found then
    return;
  end if;

  select public.repertoire_clean_eco_codes(coalesce(array_agg(c), '{}'))
    into v_codes
  from public.repertoire_entries e,
    pg_catalog.unnest(e.match_eco_codes) c
  where e.user_id = p_user and e.deleted_at is null;

  select public.repertoire_clean_position_keys(coalesce(array_agg(k), '{}'))
    into v_keys
  from public.repertoire_entries e,
    pg_catalog.unnest(e.match_position_keys) k
  where e.user_id = p_user and e.deleted_at is null;

  select public.repertoire_clean_eco_codes(coalesce(array_agg(c), '{}'))
    into v_unindexed
  from public.repertoire_entries e,
    pg_catalog.unnest(e.match_unindexed_eco_codes) c
  where e.user_id = p_user and e.deleted_at is null
    and not (upper(btrim(c)) = any (v_codes));

  insert into public.repertoire_alerts (
    user_id, enabled, eco_codes, position_keys, unindexed_eco_codes,
    pace, min_rating, max_rating, updated_at
  ) values (
    p_user,
    s.star = 'notify'
      and cardinality(v_codes) + cardinality(v_keys)
        + cardinality(v_unindexed) > 0,
    v_codes, v_keys, v_unindexed,
    s.pace, least(s.min_rating, s.max_rating),
    greatest(s.min_rating, s.max_rating), now()
  )
  on conflict (user_id) do update set
    enabled = excluded.enabled,
    eco_codes = excluded.eco_codes,
    position_keys = excluded.position_keys,
    unindexed_eco_codes = excluded.unindexed_eco_codes,
    pace = excluded.pace,
    min_rating = excluded.min_rating,
    max_rating = excluded.max_rating,
    updated_at = now();
end;
$$;

revoke all on function public.repertoire_sync_alerts(uuid)
  from public, anon, authenticated;
grant execute on function public.repertoire_sync_alerts(uuid) to service_role;

create or replace function public.repertoire_sync_alerts_after_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.repertoire_sync_alerts(
    case when tg_op = 'DELETE' then old.user_id else new.user_id end);
  return null;
end;
$$;

create trigger repertoire_entries_sync_alerts
  after insert or update or delete on public.repertoire_entries
  for each row execute function public.repertoire_sync_alerts_after_write();

create trigger repertoire_settings_sync_alerts
  after insert or update on public.repertoire_settings
  for each row execute function public.repertoire_sync_alerts_after_write();

revoke all on function public.repertoire_entries_before_write() from public, anon, authenticated;
revoke all on function public.repertoire_entries_after_insert() from public, anon, authenticated;
revoke all on function public.repertoire_settings_before_write() from public, anon, authenticated;
revoke all on function public.repertoire_sync_alerts_after_write() from public, anon, authenticated;

-- Realtime: a change on one device reaches the others within seconds.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public' and tablename = 'repertoire_entries'
    ) then
      alter publication supabase_realtime add table public.repertoire_entries;
    end if;
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public' and tablename = 'repertoire_settings'
    ) then
      alter publication supabase_realtime add table public.repertoire_settings;
    end if;
  end if;
end;
$$;

commit;
