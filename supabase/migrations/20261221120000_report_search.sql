-- Database-wide Reports search and filters (Trello #1535).
--
-- Contract: docs/reports_search_contract.md. One server contract for the
-- phone, desktop and app.chessever.com; the three apps call
-- public.search_report_games and public.count_report_games and never filter
-- the result again.
--
-- Why a side table. The saved-report subset is ~81k of 1.41M games rows and
-- each lives on its own heap page of a 12 GB table: any walk of the subset
-- costs 235-280 ms before a single filter runs, a text search that matches
-- nothing 300-800 ms, and the planner estimates the subset at 1 row (the
-- PGN LIKE predicates have no usable statistics), so it never picks a
-- selective index on its own. public.report_search holds one narrow row per
-- saved report (~25 MB), kept exact by a trigger on games in the same
-- transaction as the write, so a search never misses a report and never
-- shows one the table no longer holds.
--
-- What is a saved report here (report_search_row):
--   status in ('1-0','0-1','1/2-1/2','½-½','1/2')   -- draws in every spelling
--   and not is_mirror
--   and pgn like '%[\%eval %'
--   and (pgn like '%$24%' or pgn ilike '%chessever_annotation%')
-- This is the old clients' predicate plus the two legacy draw spellings: 441
-- reports stored as '½-½' were invisible on every platform.
--
-- Additive only. games gets three AFTER row triggers (insert, update,
-- delete) that write public.report_search and nothing else; tours and
-- group_broadcasts get one AFTER UPDATE trigger each that fires only when an
-- event is renamed, regrouped or given another time control, and only
-- queues the event's tours in public.report_search_dirty_tours. No column, no
-- index and no other trigger changes on those tables, and no row of them is
-- written. A live move (status '*' before and after) never fires the games
-- trigger. Older builds keep their direct games read and
-- games_saved_reports_page_idx. report_games_by_type and every report writer
-- are untouched.
--
-- Cost on the write path (prod rehearsal, 2026-12-21): ~0.5 ms for a write
-- to a finished game that changes a column the row reads; nothing for any
-- other write.
--
-- The trigger is created here; the table is filled by the backfill in
-- supabase/manual/20261221120200_report_search_backfill.sql, run once after
-- this file. Until then the RPCs answer from a partial table: no client
-- calls them before the backfill reports zero drift.
--
-- Off switch (no DROP, no REVOKE: a revoked function answers 42501, which
-- clients show as an error): replace the two RPC bodies with ones that
-- raise 42883 naming the function. Clients treat PGRST202 / 42883 as "search
-- unavailable" and fall back to the legacy table read. Switch the RPCs off
-- BEFORE stopping maintenance, or they answer from a table that drifts:
--   alter table public.games disable trigger report_search_sync_ins;
--   alter table public.games disable trigger report_search_sync_upd;
--   alter table public.games disable trigger report_search_sync_del;
--   alter table public.tours disable trigger report_search_sync_tour;
--   alter table public.group_broadcasts disable trigger report_search_sync_event;
--   select cron.unschedule('report-search-dirty-tours');
-- After re-enabling, run the backfill again.
--
-- Concurrency. A games write updates its own row in its own transaction
-- (two writes to one game are serialised by the games row lock). An event
-- rename, regrouping or time-control change only queues the event's tours in
-- public.report_search_dirty_tours; pg_cron rewrites their rows within a
-- minute through report_search_refresh, whose FOR SHARE read waits for any
-- games write still in flight on those rows. So a rename never runs in the
-- data hub's request, never deadlocks with ingest, and a games write that
-- read the old event name is corrected by the queued refresh. Event names
-- and time controls reach search within about a minute; everything else is
-- exact at commit.

begin;

-- Fail fast instead of queueing games writers behind this file's locks.
set local lock_timeout = '3s';

-- ---------------------------------------------------------------- Folding

-- The small pure helpers below carry no SET search_path on purpose: a SET
-- clause keeps a SQL function from being inlined and costs a GUC save and
-- restore per call, which doubled the trigger's per-row cost in the prod
-- rehearsal. Their bodies name every function by schema (pg_catalog.,
-- public.), and they are SECURITY INVOKER and IMMUTABLE.

-- One fold for the query and the stored text: lower case, Latin diacritics
-- removed (NFD, then combining marks U+0300-036F dropped), the letters NFD
-- does not decompose spelled out (ß ẞ→ss, æ→ae, œ→oe, þ→th, ø→o, đ ð→d,
-- ł ŀ→l, ı→i, ħ→h, ŧ→t), and every run of characters that is not a letter
-- or digit (in any script) becomes one space. Other scripts keep their
-- letters, lower-cased where the script has case; NFD also drops their
-- combining marks (Cyrillic й→и, ё→е, Greek tonos), the same way on both
-- sides.
-- Mirrors lib/screens/standings/standings_search_text.dart (_latinFold +
-- the combining-mark strip + _nonWord), on the server only: clients send
-- the raw text.
create or replace function public.report_search_fold(p_text text)
returns text
language sql
immutable
strict
parallel safe
as $$
  select pg_catalog.btrim(pg_catalog.regexp_replace(
    pg_catalog.translate(
      pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(
      pg_catalog.replace(pg_catalog.replace(
        pg_catalog.regexp_replace(
          pg_catalog.normalize(pg_catalog.lower(p_text), 'NFD'),
          '[\u0300-\u036f]', '', 'g'),
        'ß', 'ss'), 'ẞ', 'ss'), 'æ', 'ae'), 'œ', 'oe'), 'þ', 'th'),
      'øđðłŀıħŧ', 'oddlliht'),
    '[^[:alnum:]]+', ' ', 'g'));
$$;

comment on function public.report_search_fold(text) is
  'Reports search fold (Trello #1535): lower, Latin diacritics and ß/æ/œ/þ/ø/đ/ð/ł/ı/ħ/ŧ folded, non letter/digit runs to one space. Used for the query and the stored text.';

-- The German spelling of umlauts (ä→ae, ö→oe, ü→ue), as standings search
-- also accepts it: "Mueller" finds "Müller" and "Müller" finds "Mueller".
-- Stored text holds both forms, and each query word matches in either form.
create or replace function public.report_search_fold_de(p_text text)
returns text
language sql
immutable
strict
parallel safe
as $$
  select public.report_search_fold(
    pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(
      pg_catalog.normalize(pg_catalog.lower(p_text), 'NFC'),
      'ä', 'ae'), 'ö', 'oe'), 'ü', 'ue'));
$$;

-- The event's time control as every Games list shows it (Games.timeControl,
-- group_broadcasts.time_control), in the three FIDE lists. AGENTS.md: the
-- event label "stays what Games.timeControl means, because filters, cards,
-- likes and Toby match the server on it".
create or replace function public.report_search_time_control(p_label text)
returns text
language sql
immutable
parallel safe
as $$
  select case pg_catalog.lower(pg_catalog.btrim(coalesce(p_label, '')))
    when 'standard' then 'standard'
    when 'classical' then 'standard'
    when 'rapid' then 'rapid'
    when 'blitz' then 'blitz'
    when 'bullet' then 'blitz'
    else 'unknown'
  end;
$$;

-- The contract order, last_move_time desc nulls last, as one ascending key:
-- minus microseconds since the epoch; infinity first, -infinity after every
-- finite time, null last. Used for the stored rows and for the cursor.
create or replace function public.report_search_sort_key(p_time timestamptz)
returns bigint
language sql
immutable
parallel safe
as $$
  select case
    when p_time is null then 9223372036854775807
    when p_time = 'infinity'::timestamptz then -9223372036854775808
    when p_time = '-infinity'::timestamptz then 9223372036854775806
    else -(least(greatest(extract(epoch from p_time) * 1000000,
                          -9223372036854775000::numeric),
                 9223372036854775000::numeric))::bigint
  end;
$$;

-- Trim every kind of white space, as Dart's String.trim() does.
create or replace function public.report_search_trim(p_text text)
returns text
language sql
immutable
parallel safe
as $$
  select nullif(pg_catalog.regexp_replace(p_text,
    '^[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]+|[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]+$',
    '', 'g'), '');
$$;

-- ---------------------------------------------------------------- Table

create table if not exists public.report_search (
  game_id text primary key,
  -- games.last_move_time, and the contract order: last_move_time desc nulls
  -- last, then id in byte order ("C"), as one ascending bigint key.
  last_move_time timestamptz,
  sort_key bigint not null,
  game_id_c text collate "C" not null,
  -- UTC day the apps group the card under: last_move_time, else game_day,
  -- else date_start.
  day date not null,
  tour_id text not null,
  -- white | black | draw
  result text not null,
  white_fide text,
  black_fide text,
  white_fed text,
  black_fed text,
  white_title text,
  black_title text,
  white_rating integer,
  black_rating integer,
  -- effectiveAverageGameRating: an unrated side counts 1800, half up.
  avg_rating integer not null,
  -- the higher known rating; null when neither side is rated.
  max_rating integer,
  -- What the card shows: games.eco, else the PGN [ECO] tag; only a valid
  -- A00-E99 code, otherwise null ("unknown ECO").
  eco text collate "C",
  -- The event's list (group_broadcasts.time_control through the tour, as
  -- Games.timeControl): standard | rapid | blitz | unknown.
  time_control text not null,
  -- Folded players, game name, opening, ECO, teams, titles, federations,
  -- FIDE ids and the event's names (tours.name, group_broadcasts.name), in
  -- both umlaut forms.
  search_text text not null,
  -- Report types whose classification still binds this game: tag listed,
  -- classification result = status, pgnHash = md5(pgn).
  tags text[] not null default '{}',
  updated_at timestamptz not null default pg_catalog.now()
);

comment on table public.report_search is
  'One row per saved game report (Trello #1535), maintained by the games trigger report_search_sync. Read through search_report_games / count_report_games. Contract: docs/reports_search_contract.md.';

create unique index if not exists report_search_order_idx
  on public.report_search (sort_key, game_id_c);
create index if not exists report_search_text_trgm_idx
  on public.report_search using gin (search_text extensions.gin_trgm_ops);
create index if not exists report_search_tags_idx
  on public.report_search using gin (tags);
create index if not exists report_search_tour_idx
  on public.report_search (tour_id);
create index if not exists report_search_white_fide_idx
  on public.report_search (white_fide) where white_fide is not null;
create index if not exists report_search_black_fide_idx
  on public.report_search (black_fide) where black_fide is not null;
create index if not exists report_search_day_idx
  on public.report_search (day);

alter table public.report_search enable row level security;
drop policy if exists "Reports search rows are public" on public.report_search;
create policy "Reports search rows are public" on public.report_search
  for select to anon, authenticated using (true);
revoke all on table public.report_search from public, anon, authenticated;
grant select on table public.report_search to anon, authenticated;
grant all on table public.report_search to service_role;

-- ---------------------------------------------------------------- Row

-- The report_search row for one games row, or null when it is not a saved
-- report. Never raises on any games row (the trigger must not fail ingest):
-- every cast is guarded. Reads the game's tour and group broadcast for the
-- event names and time control.
create or replace function public.report_search_row(g public.games)
returns public.report_search
language plpgsql
stable
set search_path = ''
as $$
declare
  r public.report_search;
  w jsonb;
  b jsonb;
  v_eco text;
  v_opening text;
  v_raw text;
  v_fold text;
  v_fold_de text;
  v_class jsonb := g.report_game_classification;
  v_tour_name text;
  v_event_name text;
  v_event_tc text;
  -- Read once: every g.pgn reference detoasts the PGN again (~30 us each).
  v_pgn text;
begin
  if g.status is null
    or g.status not in ('1-0', '0-1', '1/2-1/2', '½-½', '1/2')
    or g.is_mirror is distinct from false
    or g.id is null
    or g.tour_id is null then
    return null;
  end if;
  v_pgn := g.pgn;
  if v_pgn is null
    or v_pgn not like '%[\%eval %'
    or not (v_pgn like '%$24%' or v_pgn ilike '%chessever_annotation%') then
    return null;
  end if;

  if pg_catalog.jsonb_typeof(g.players) = 'array' then
    w := g.players->0;
    b := g.players->1;
  end if;
  if pg_catalog.jsonb_typeof(w) is distinct from 'object' then w := '{}'; end if;
  if pg_catalog.jsonb_typeof(b) is distinct from 'object' then b := '{}'; end if;

  r.game_id := g.id;
  r.game_id_c := g.id;
  r.last_move_time := g.last_move_time;
  r.sort_key := public.report_search_sort_key(g.last_move_time);
  r.day := coalesce(
    case when pg_catalog.isfinite(g.last_move_time) then (g.last_move_time at time zone 'UTC')::date end,
    case when pg_catalog.isfinite(g.game_day) then g.game_day end,
    case when pg_catalog.isfinite(g.date_start) then g.date_start end,
    date '1970-01-01');
  r.tour_id := g.tour_id;
  r.result := case g.status when '1-0' then 'white' when '0-1' then 'black' else 'draw' end;

  -- Player.fromJson: (fideId as num?)?.toInt(). A digit string is kept
  -- (trimmed); anything else is no FIDE id, so an odd feed value can never
  -- overflow the index row and fail the games write.
  r.white_fide := case pg_catalog.jsonb_typeof(w->'fideId')
    when 'number' then case when pg_catalog.abs((w->>'fideId')::numeric) < 1e15
      then pg_catalog.trunc((w->>'fideId')::numeric)::bigint::text end
    when 'string' then pg_catalog.substring(public.report_search_trim(w->>'fideId'), '^([0-9]{1,15})$') end;
  r.black_fide := case pg_catalog.jsonb_typeof(b->'fideId')
    when 'number' then case when pg_catalog.abs((b->>'fideId')::numeric) < 1e15
      then pg_catalog.trunc((b->>'fideId')::numeric)::bigint::text end
    when 'string' then pg_catalog.substring(public.report_search_trim(b->>'fideId'), '^([0-9]{1,15})$') end;
  r.white_fed := pg_catalog.upper(public.report_search_trim(case when pg_catalog.jsonb_typeof(w->'fed') = 'string' then w->>'fed' end));
  r.black_fed := pg_catalog.upper(public.report_search_trim(case when pg_catalog.jsonb_typeof(b->'fed') = 'string' then b->>'fed' end));
  r.white_title := pg_catalog.upper(public.report_search_trim(case when pg_catalog.jsonb_typeof(w->'title') = 'string' then w->>'title' end));
  r.black_title := pg_catalog.upper(public.report_search_trim(case when pg_catalog.jsonb_typeof(b->'title') = 'string' then b->>'title' end));
  -- Player.fromJson: (rating as num?)?.toInt(), and <= 0 means unrated. The
  -- upper bound only keeps the integer cast from overflowing.
  r.white_rating := case when pg_catalog.jsonb_typeof(w->'rating') = 'number'
      and (w->>'rating')::numeric >= 1 and (w->>'rating')::numeric < 1000000000
    then pg_catalog.trunc((w->>'rating')::numeric)::integer end;
  r.black_rating := case when pg_catalog.jsonb_typeof(b->'rating') = 'number'
      and (b->>'rating')::numeric >= 1 and (b->>'rating')::numeric < 1000000000
    then pg_catalog.trunc((b->>'rating')::numeric)::integer end;
  r.avg_rating := pg_catalog.round(
    (coalesce(r.white_rating, 1800)::numeric + coalesce(r.black_rating, 1800)) / 2)::integer;
  r.max_rating := greatest(r.white_rating, r.black_rating);

  -- GamesTourModel: the column (trimmed, '?' / 'UNKNOWN' mean none), else
  -- the first PGN tag.
  v_eco := public.report_search_trim(g.eco);
  if v_eco is not null and pg_catalog.upper(v_eco) in ('?', 'UNKNOWN') then v_eco := null; end if;
  if v_eco is null then
    v_eco := public.report_search_trim(pg_catalog.substring(v_pgn, '\[ECO\s+"([^"]+)"\]'));
    if v_eco is not null and pg_catalog.upper(v_eco) in ('?', 'UNKNOWN') then v_eco := null; end if;
  end if;
  r.eco := case when pg_catalog.upper(v_eco) ~ '^[A-E][0-9]{2}$' then pg_catalog.upper(v_eco) end;

  v_opening := public.report_search_trim(g.opening_name);
  if v_opening is not null and pg_catalog.upper(v_opening) in ('?', 'UNKNOWN') then v_opening := null; end if;
  if v_opening is null then
    v_opening := public.report_search_trim(pg_catalog.substring(v_pgn, '\[Opening\s+"([^"]+)"\]'));
    if v_opening is not null and pg_catalog.upper(v_opening) in ('?', 'UNKNOWN') then v_opening := null; end if;
  end if;

  select t.name, gb.name, gb.time_control
    into v_tour_name, v_event_name, v_event_tc
  from public.tours t
  left join public.group_broadcasts gb on gb.id = t.group_broadcast_id
  where t.id = g.tour_id;
  r.time_control := public.report_search_time_control(v_event_tc);

  v_raw := pg_catalog.concat_ws(' ',
    case when pg_catalog.jsonb_typeof(w->'name') = 'string' then w->>'name' end,
    case when pg_catalog.jsonb_typeof(b->'name') = 'string' then b->>'name' end,
    g.name,
    v_opening,
    v_eco,
    case when pg_catalog.jsonb_typeof(w->'team') = 'string' then w->>'team' end,
    case when pg_catalog.jsonb_typeof(b->'team') = 'string' then b->>'team' end,
    r.white_title,
    r.black_title,
    r.white_fed,
    r.black_fed,
    r.white_fide,
    r.black_fide,
    v_tour_name,
    nullif(v_event_name, v_tour_name));
  v_fold := coalesce(public.report_search_fold(v_raw), '');
  v_fold_de := coalesce(public.report_search_fold_de(v_raw), '');
  r.search_text := case when v_fold_de = v_fold then v_fold else v_fold || ' ' || v_fold_de end;

  -- reportClassificationBinds, stored: the type lists only show a game whose
  -- classification still describes its PGN and result.
  r.tags := '{}';
  if pg_catalog.jsonb_typeof(v_class) = 'object'
    and pg_catalog.jsonb_typeof(v_class->'tags') = 'array'
    and v_class->>'result' = g.status
    and v_class->>'pgnHash' = pg_catalog.md5(v_pgn) then
    r.tags := coalesce(array(
      select distinct t.tag
      from pg_catalog.jsonb_array_elements(v_class->'tags') e(value)
      cross join lateral (select e.value #>> '{}' as tag) t
      where pg_catalog.jsonb_typeof(e.value) = 'string'
        and t.tag ~ '^[a-z_]{1,40}$'
      order by 1), '{}');
  end if;

  r.updated_at := pg_catalog.now();
  return r;
end;
$$;

-- Writes the current state of one games row into report_search.
create or replace function public.report_search_apply(g public.games)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.report_search;
begin
  r := public.report_search_row(g);
  if r.game_id is null then
    delete from public.report_search s where s.game_id = g.id;
    return;
  end if;
  insert into public.report_search as s (
    game_id, last_move_time, sort_key, game_id_c, day, tour_id, result,
    white_fide, black_fide, white_fed, black_fed, white_title, black_title,
    white_rating, black_rating, avg_rating, max_rating, eco, time_control,
    search_text, tags, updated_at)
  values (
    r.game_id, r.last_move_time, r.sort_key, r.game_id_c, r.day, r.tour_id,
    r.result, r.white_fide, r.black_fide, r.white_fed, r.black_fed,
    r.white_title, r.black_title, r.white_rating, r.black_rating,
    r.avg_rating, r.max_rating, r.eco, r.time_control, r.search_text, r.tags,
    r.updated_at)
  on conflict (game_id) do update set
    last_move_time = excluded.last_move_time,
    sort_key = excluded.sort_key,
    game_id_c = excluded.game_id_c,
    day = excluded.day,
    tour_id = excluded.tour_id,
    result = excluded.result,
    white_fide = excluded.white_fide,
    black_fide = excluded.black_fide,
    white_fed = excluded.white_fed,
    black_fed = excluded.black_fed,
    white_title = excluded.white_title,
    black_title = excluded.black_title,
    white_rating = excluded.white_rating,
    black_rating = excluded.black_rating,
    avg_rating = excluded.avg_rating,
    max_rating = excluded.max_rating,
    eco = excluded.eco,
    time_control = excluded.time_control,
    search_text = excluded.search_text,
    tags = excluded.tags,
    updated_at = excluded.updated_at
  where (s.last_move_time, s.sort_key, s.day, s.tour_id, s.result,
         s.white_fide, s.black_fide, s.white_fed, s.black_fed, s.white_title,
         s.black_title, s.white_rating, s.black_rating, s.avg_rating,
         s.max_rating, s.eco, s.time_control, s.search_text, s.tags)
    is distinct from
        (excluded.last_move_time, excluded.sort_key, excluded.day,
         excluded.tour_id, excluded.result, excluded.white_fide,
         excluded.black_fide, excluded.white_fed, excluded.black_fed,
         excluded.white_title, excluded.black_title, excluded.white_rating,
         excluded.black_rating, excluded.avg_rating, excluded.max_rating,
         excluded.eco, excluded.time_control, excluded.search_text,
         excluded.tags);
end;
$$;

revoke all on function public.report_search_row(public.games) from public, anon, authenticated;
revoke all on function public.report_search_apply(public.games) from public, anon, authenticated;
grant execute on function public.report_search_row(public.games) to service_role;
grant execute on function public.report_search_apply(public.games) to service_role;

-- ---------------------------------------------------------------- Trigger

-- Take the three tables at once, in the order writers lock them (a tours
-- write can update group_broadcasts and games from its own triggers), so
-- the DDL below can never deadlock with ingest. Readers are not blocked;
-- writers wait at most until this transaction commits (milliseconds), and
-- lock_timeout gives up after 3 s instead of queueing them longer.
lock table public.tours, public.group_broadcasts, public.games
  in share row exclusive mode;

create or replace function public.report_search_sync()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.report_search s where s.game_id = old.id;
    return null;
  end if;
  if tg_op = 'UPDATE' and old.id is distinct from new.id then
    delete from public.report_search s where s.game_id = old.id;
  end if;
  perform public.report_search_apply(new);
  return null;
end;
$$;

revoke all on function public.report_search_sync() from public, anon, authenticated;

-- Only a write that can change membership or a stored field fires it: a
-- live move (status '*' before and after) never does, and neither does a
-- rewrite of a finished game that changes none of the columns read above.
drop trigger if exists report_search_sync_ins on public.games;
create trigger report_search_sync_ins
  after insert on public.games
  for each row
  when (new.status in ('1-0', '0-1', '1/2-1/2', '½-½', '1/2'))
  execute function public.report_search_sync();

drop trigger if exists report_search_sync_upd on public.games;
create trigger report_search_sync_upd
  after update on public.games
  for each row
  when ((old.status in ('1-0', '0-1', '1/2-1/2', '½-½', '1/2')
         or new.status in ('1-0', '0-1', '1/2-1/2', '½-½', '1/2'))
    and (old.id, old.status, old.is_mirror, old.pgn, old.players,
         old.report_game_classification, old.last_move_time, old.game_day,
         old.date_start, old.eco, old.opening_name, old.name, old.tour_id)
      is distinct from
        (new.id, new.status, new.is_mirror, new.pgn, new.players,
         new.report_game_classification, new.last_move_time, new.game_day,
         new.date_start, new.eco, new.opening_name, new.name, new.tour_id))
  execute function public.report_search_sync();

drop trigger if exists report_search_sync_del on public.games;
create trigger report_search_sync_del
  after delete on public.games
  for each row
  when (old.status in ('1-0', '0-1', '1/2-1/2', '½-½', '1/2'))
  execute function public.report_search_sync();

-- An event renamed, moved to another group broadcast, or given another time
-- control: its tours are queued, and report_search_process_dirty (pg_cron,
-- every minute) rewrites their rows. Queuing is one small upsert, so the
-- data hub's tours / group_broadcasts writes stay as fast as before.
create table if not exists public.report_search_dirty_tours (
  tour_id text primary key,
  queued_at timestamptz not null default pg_catalog.clock_timestamp()
);
alter table public.report_search_dirty_tours enable row level security;
revoke all on table public.report_search_dirty_tours from public, anon, authenticated;
grant all on table public.report_search_dirty_tours to service_role;

create or replace function public.report_search_queue_tour()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.report_search_dirty_tours as d (tour_id, queued_at)
  values (new.id, pg_catalog.clock_timestamp())
  on conflict (tour_id) do update set queued_at = excluded.queued_at;
  return null;
end;
$$;

create or replace function public.report_search_queue_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.report_search_dirty_tours as d (tour_id, queued_at)
  select t.id, pg_catalog.clock_timestamp()
  from public.tours t
  where t.group_broadcast_id = new.id
  on conflict (tour_id) do update set queued_at = excluded.queued_at;
  return null;
end;
$$;

revoke all on function public.report_search_queue_tour() from public, anon, authenticated;
revoke all on function public.report_search_queue_event() from public, anon, authenticated;

drop trigger if exists report_search_sync_tour on public.tours;
create trigger report_search_sync_tour
  after update on public.tours
  for each row
  when (old.name is distinct from new.name
    or old.group_broadcast_id is distinct from new.group_broadcast_id)
  execute function public.report_search_queue_tour();

drop trigger if exists report_search_sync_event on public.group_broadcasts;
create trigger report_search_sync_event
  after update on public.group_broadcasts
  for each row
  when (old.name is distinct from new.name
    or public.report_search_time_control(old.time_control)
       is distinct from public.report_search_time_control(new.time_control))
  execute function public.report_search_queue_event();

-- ---------------------------------------------------------------- Maintenance

-- Recomputes report_search for the given games ids from their current rows
-- (the backfill and any repair). Locks those games rows FOR SHARE while it
-- reads them, so a concurrent write cannot be overwritten by an older read;
-- ids with no games row lose their report_search row. Service role only.
create or replace function public.report_search_refresh(p_ids text[])
returns integer
language plpgsql
security definer
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  g public.games;
  n integer := 0;
begin
  for g in
    select x.* from public.games x
    where x.id = any(p_ids)
    order by x.id
    for share
  loop
    perform public.report_search_apply(g);
    n := n + 1;
  end loop;
  delete from public.report_search s
  where s.game_id = any(p_ids)
    and not exists (select 1 from public.games x where x.id = s.game_id);
  return n;
end;
$$;

revoke all on function public.report_search_refresh(text[]) from public, anon, authenticated;
grant execute on function public.report_search_refresh(text[]) to service_role;

-- Rewrites the rows of queued tours (event renames, regroupings, time-control
-- changes), 200 rows per transaction: report_search_refresh holds FOR SHARE
-- on the games rows it reads until commit, so a large event (the Olympiad has
-- ~3.4k reports) never blocks ingest or the classification writer for more
-- than ~100 ms. A marker is removed only after all of its tour's rows are
-- rewritten and only if nobody queued the tour again meanwhile; a tour that
-- hits a lock timeout keeps its marker for the next run.
--
-- A procedure, so it can commit between batches; a procedure that commits may
-- not be SECURITY DEFINER or carry SET clauses, so every name in it is
-- schema-qualified. pg_cron (cron.use_background_workers = off on prod, so
-- jobs run as plain queries over libpq) calls it every minute as postgres;
-- it is safe to call by hand or concurrently (outside a transaction block).
create or replace procedure public.report_search_process_dirty(p_max integer default 50)
language plpgsql
as $$
declare
  d record;
  v_ids text[];
  v_from integer;
  v_ok boolean;
begin
  for d in
    select x.tour_id, x.queued_at from public.report_search_dirty_tours x
    order by x.queued_at
    limit greatest(coalesce(p_max, 50), 1)
  loop
    v_ids := array(
      select s.game_id from public.report_search s
      where s.tour_id = d.tour_id
      order by s.game_id);
    v_ok := true;
    v_from := 1;
    while v_from <= coalesce(pg_catalog.cardinality(v_ids), 0) loop
      begin
        perform public.report_search_refresh(v_ids[v_from : v_from + 199]);
      exception when lock_not_available or deadlock_detected then
        v_ok := false;
        raise warning 'report_search: tour % left queued: %', d.tour_id, sqlerrm;
      end;
      commit;
      exit when not v_ok;
      v_from := v_from + 200;
    end loop;
    if v_ok then
      delete from public.report_search_dirty_tours x
      where x.tour_id = d.tour_id and x.queued_at = d.queued_at;
      commit;
    end if;
  end loop;
end;
$$;

revoke all on procedure public.report_search_process_dirty(integer) from public, anon, authenticated;
grant execute on procedure public.report_search_process_dirty(integer) to service_role;

do $cron$
begin
  if exists (select 1 from pg_catalog.pg_extension where extname = 'pg_cron') then
    perform cron.schedule('report-search-dirty-tours', '* * * * *',
      'call public.report_search_process_dirty(50)');
  end if;
end;
$cron$;

-- Ground truth against report_search: which saved reports are missing, which
-- rows are extra, and (p_values) which stored rows differ from a fresh
-- computation. Reads every finished legacy-draw game once (no index covers
-- '½-½'), so it is a maintenance read: service role, no 3 s cap. Run after
-- the backfill and whenever drift is suspected; repair with
-- report_search_refresh(ids).
create or replace function public.report_search_drift(p_values boolean default false)
returns table(kind text, game_id text)
language plpgsql
volatile
set search_path = ''
as $$
begin
  create temp table if not exists report_search_truth (id text primary key) on commit drop;
  truncate report_search_truth;
  insert into report_search_truth
  select g.id from public.games g
  where g.status in ('1-0', '0-1', '1/2-1/2')
    and g.pgn like '%[\%eval %'
    and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
    and not g.is_mirror;
  insert into report_search_truth
  select g.id from public.games g
  where g.status in ('½-½', '1/2')
    and g.pgn like '%[\%eval %'
    and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
    and not g.is_mirror
  on conflict do nothing;

  return query
    select 'missing'::text, t.id from report_search_truth t
    where not exists (select 1 from public.report_search s where s.game_id = t.id)
    union all
    select 'extra'::text, s.game_id from public.report_search s
    where not exists (select 1 from report_search_truth t where t.id = s.game_id);
  if p_values then
    return query
      select 'stale'::text, s.game_id
      from public.report_search s
      join public.games g on g.id = s.game_id
      cross join lateral public.report_search_row(g) f
      where (s.last_move_time, s.sort_key, s.game_id_c, s.day, s.tour_id,
             s.result, s.white_fide, s.black_fide, s.white_fed, s.black_fed,
             s.white_title, s.black_title, s.white_rating, s.black_rating,
             s.avg_rating, s.max_rating, s.eco, s.time_control,
             s.search_text, s.tags)
        is distinct from
            (f.last_move_time, f.sort_key, f.game_id_c, f.day, f.tour_id,
             f.result, f.white_fide, f.black_fide, f.white_fed, f.black_fed,
             f.white_title, f.black_title, f.white_rating, f.black_rating,
             f.avg_rating, f.max_rating, f.eco, f.time_control,
             f.search_text, f.tags);
  end if;
end;
$$;

revoke all on function public.report_search_drift(boolean) from public, anon, authenticated;
grant execute on function public.report_search_drift(boolean) to service_role;

-- ---------------------------------------------------------------- RPCs

-- Parameters, normalised once for both RPCs. Raises 22023 (PostgREST 400)
-- with a readable message on a value the contract does not define. The SQL
-- it returns reads its values only through these positions:
--   $1 words  $2 types  $3 FIDE id  $4 results  $5 player results
--   $6 time controls  $7/$8 ECO low/high  $9/$10 rating min/max
--   $11 federations  $12 titles  $13/$14 days from/to
--   $15/$16 cursor key/id  $17 limit  $18 words, German umlaut form
--   $19 tour ids
create or replace function public.report_search_where(
  p_query text,
  p_types text[],
  p_fide_id bigint,
  p_color text,
  p_results text[],
  p_player_results text[],
  p_time_controls text[],
  p_eco text[],
  p_rating_min integer,
  p_rating_max integer,
  p_rating_basis text,
  p_feds text[],
  p_titles text[],
  p_date_from date,
  p_date_to date,
  p_tour_ids text[],
  out o_sql text,
  out o_tokens text[],
  out o_tokens_de text[],
  out o_types text[],
  out o_fide text,
  out o_results text[],
  out o_player_results text[],
  out o_time_controls text[],
  out o_eco_lo text[],
  out o_eco_hi text[],
  out o_eco_unknown boolean,
  out o_feds text[],
  out o_titles text[],
  out o_tour_ids text[]
)
language plpgsql
stable
set search_path = ''
as $$
declare
  v_parts text[] := '{}';
  v_color text := nullif(pg_catalog.lower(pg_catalog.btrim(p_color)), '');
  v_basis text := coalesce(nullif(pg_catalog.lower(pg_catalog.btrim(p_rating_basis)), ''), 'average');
  v_plain text[];
  v_german text[];
  v_item text;
  v_lo text;
  v_hi text;
  v_match text[];
  i integer;
begin
  -- Every list parameter holds at most 100 values.
  if greatest(pg_catalog.cardinality(p_types), pg_catalog.cardinality(p_results),
      pg_catalog.cardinality(p_player_results), pg_catalog.cardinality(p_time_controls),
      pg_catalog.cardinality(p_eco), pg_catalog.cardinality(p_feds),
      pg_catalog.cardinality(p_titles), pg_catalog.cardinality(p_tour_ids)) > 100 then
    raise exception 'a list parameter holds more than 100 values' using errcode = '22023';
  end if;

  -- Search words. Each word is folded twice (plain, and with ä ö ü spelled
  -- ae oe ue); it matches when either form is in the game's text.
  if p_query is not null and pg_catalog.length(p_query) > 200 then
    raise exception 'p_query is longer than 200 characters' using errcode = '22023';
  end if;
  v_plain := pg_catalog.string_to_array(coalesce(public.report_search_fold(p_query), ''), ' ');
  v_german := pg_catalog.string_to_array(coalesce(public.report_search_fold_de(p_query), ''), ' ');
  if pg_catalog.cardinality(v_plain) is distinct from pg_catalog.cardinality(v_german) then
    v_german := v_plain;
  end if;
  select coalesce(pg_catalog.array_agg(x.p order by x.p, x.d), '{}'),
         coalesce(pg_catalog.array_agg(x.d order by x.p, x.d), '{}')
    into o_tokens, o_tokens_de
  from (select distinct u.p, u.d from unnest(v_plain, v_german) u(p, d)
        where u.p <> '') x;
  if pg_catalog.cardinality(o_tokens) > 16 then
    raise exception 'p_query has more than 16 words' using errcode = '22023';
  end if;
  for i in 1 .. pg_catalog.cardinality(o_tokens) loop
    if o_tokens[i] = o_tokens_de[i] then
      v_parts := v_parts || pg_catalog.format(
        'r.search_text like (''%%'' || $1[%s] || ''%%'')', i);
    else
      v_parts := v_parts || pg_catalog.format(
        '(r.search_text like (''%%'' || $1[%1$s] || ''%%'') or r.search_text like (''%%'' || $18[%1$s] || ''%%''))', i);
    end if;
  end loop;

  -- Report types: any of them (OR), each bound to the current PGN. Only the
  -- ten listed types; the retired deadlock is refused.
  o_types := array(
    select distinct pg_catalog.lower(pg_catalog.btrim(t))
    from pg_catalog.unnest(p_types) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if exists (select 1 from pg_catalog.unnest(o_types) t
             where t not in ('missed_chance', 'brilliant', 'upside_down',
               'comeback', 'one_blunder', 'great_escape', 'domination',
               'squeeze', 'miniature', 'marathon')) then
    raise exception 'p_types holds a key that is not a report type' using errcode = '22023';
  end if;
  if pg_catalog.cardinality(o_types) > 0 then
    v_parts := v_parts || 'r.tags && $2'::text;
  end if;

  -- Player (FIDE id), colour and player-relative result.
  if p_fide_id is not null and p_fide_id <= 0 then
    raise exception 'p_fide_id must be a positive FIDE id' using errcode = '22023';
  end if;
  o_fide := p_fide_id::text;
  if v_color is not null and v_color not in ('white', 'black') then
    raise exception 'p_color must be white or black' using errcode = '22023';
  end if;
  if v_color is not null and o_fide is null then
    raise exception 'p_color needs p_fide_id' using errcode = '22023';
  end if;
  o_player_results := array(
    select distinct pg_catalog.lower(pg_catalog.btrim(t))
    from pg_catalog.unnest(p_player_results) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if exists (select 1 from pg_catalog.unnest(o_player_results) t where t not in ('win', 'draw', 'loss')) then
    raise exception 'p_player_results values are win, draw or loss' using errcode = '22023';
  end if;
  if pg_catalog.cardinality(o_player_results) > 0 and o_fide is null then
    raise exception 'p_player_results needs p_fide_id' using errcode = '22023';
  end if;
  if o_fide is not null then
    if pg_catalog.cardinality(o_player_results) > 0 then
      v_parts := v_parts || pg_catalog.format('(%s)', pg_catalog.concat_ws(' or ',
        case when v_color is distinct from 'black' then
          '(r.white_fide = $3 and (case r.result when ''white'' then ''win'' when ''black'' then ''loss'' else ''draw'' end) = any($5))' end,
        case when v_color is distinct from 'white' then
          '(r.black_fide = $3 and (case r.result when ''black'' then ''win'' when ''white'' then ''loss'' else ''draw'' end) = any($5))' end));
    elsif v_color = 'white' then
      v_parts := v_parts || 'r.white_fide = $3'::text;
    elsif v_color = 'black' then
      v_parts := v_parts || 'r.black_fide = $3'::text;
    else
      v_parts := v_parts || '(r.white_fide = $3 or r.black_fide = $3)'::text;
    end if;
  end if;

  -- Result, as the board shows it. Accepts the PGN spellings too.
  o_results := array(
    select distinct case pg_catalog.lower(pg_catalog.btrim(t))
      when '1-0' then 'white' when '0-1' then 'black'
      when '1/2-1/2' then 'draw' when '½-½' then 'draw' when '1/2' then 'draw'
      else pg_catalog.lower(pg_catalog.btrim(t)) end
    from pg_catalog.unnest(p_results) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if exists (select 1 from pg_catalog.unnest(o_results) t where t not in ('white', 'black', 'draw')) then
    raise exception 'p_results values are white, black or draw (or 1-0, 0-1, 1/2-1/2)' using errcode = '22023';
  end if;
  if pg_catalog.cardinality(o_results) > 0 then
    v_parts := v_parts || 'r.result = any($4)'::text;
  end if;

  -- Time control: the event's list (Games.timeControl), or unknown.
  o_time_controls := array(
    select distinct case pg_catalog.lower(pg_catalog.btrim(t))
      when 'classical' then 'standard' when 'bullet' then 'blitz'
      else pg_catalog.lower(pg_catalog.btrim(t)) end
    from pg_catalog.unnest(p_time_controls) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if exists (select 1 from pg_catalog.unnest(o_time_controls) t
             where t not in ('standard', 'rapid', 'blitz', 'unknown')) then
    raise exception 'p_time_controls values are standard, rapid, blitz or unknown' using errcode = '22023';
  end if;
  if pg_catalog.cardinality(o_time_controls) > 0 then
    v_parts := v_parts || 'r.time_control = any($6)'::text;
  end if;

  -- ECO: a code (B90), a family (B9, B), a range (B20-B99, B2-C), or ? for
  -- none. A partial low end pads with 0, a partial high end with 9.
  o_eco_lo := '{}';
  o_eco_hi := '{}';
  o_eco_unknown := false;
  foreach v_item in array coalesce(p_eco, '{}'::text[]) loop
    v_item := pg_catalog.upper(pg_catalog.regexp_replace(coalesce(v_item, ''), '\s', '', 'g'));
    continue when v_item = '';
    if v_item = '?' then
      o_eco_unknown := true;
      continue;
    end if;
    v_match := pg_catalog.regexp_match(v_item, '^([A-E][0-9]{0,2})(?:-([A-E][0-9]{0,2}))?$');
    if v_match is null then
      raise exception 'p_eco value % is not an ECO code, family, range or ?', v_item using errcode = '22023';
    end if;
    v_lo := pg_catalog.rpad(v_match[1], 3, '0');
    v_hi := pg_catalog.rpad(coalesce(v_match[2], v_match[1]), 3, '9');
    if v_lo > v_hi collate "C" then
      raise exception 'p_eco range % runs backwards', v_item using errcode = '22023';
    end if;
    o_eco_lo := o_eco_lo || v_lo;
    o_eco_hi := o_eco_hi || v_hi;
  end loop;
  if pg_catalog.cardinality(o_eco_lo) > 0 or o_eco_unknown then
    v_parts := v_parts || pg_catalog.format('(%s)', pg_catalog.concat_ws(' or ',
      case when o_eco_unknown then 'r.eco is null' end,
      case when pg_catalog.cardinality(o_eco_lo) > 0 then
        'exists (select 1 from rows from (pg_catalog.unnest($7), pg_catalog.unnest($8)) e(lo, hi) where r.eco >= e.lo collate "C" and r.eco <= e.hi collate "C")' end));
  end if;

  -- Rating, inclusive. average: an unrated side counts 1800 (card order);
  -- max: the higher known rating, and a game with no rating fails any bound.
  if v_basis not in ('average', 'max') then
    raise exception 'p_rating_basis is average or max' using errcode = '22023';
  end if;
  if p_rating_min is not null and p_rating_max is not null and p_rating_min > p_rating_max then
    raise exception 'p_rating_min is above p_rating_max' using errcode = '22023';
  end if;
  if p_rating_min is not null then
    v_parts := v_parts || case v_basis when 'average' then 'r.avg_rating >= $9' else 'r.max_rating >= $9' end;
  end if;
  if p_rating_max is not null then
    v_parts := v_parts || case v_basis when 'average' then 'r.avg_rating <= $10' else 'r.max_rating <= $10' end;
  end if;

  -- Federation and title: either player (OR within each).
  o_feds := array(
    select distinct pg_catalog.upper(pg_catalog.btrim(t))
    from pg_catalog.unnest(p_feds) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if pg_catalog.cardinality(o_feds) > 0 then
    v_parts := v_parts || '(r.white_fed = any($11) or r.black_fed = any($11))'::text;
  end if;
  o_titles := array(
    select distinct pg_catalog.upper(pg_catalog.btrim(t))
    from pg_catalog.unnest(p_titles) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if pg_catalog.cardinality(o_titles) > 0 then
    v_parts := v_parts || '(r.white_title = any($12) or r.black_title = any($12))'::text;
  end if;

  -- Events: the game's tour is one of these (an event's categories are its
  -- tours).
  o_tour_ids := array(
    select distinct pg_catalog.btrim(t)
    from pg_catalog.unnest(p_tour_ids) t
    where nullif(pg_catalog.btrim(t), '') is not null
    order by 1);
  if pg_catalog.cardinality(o_tour_ids) > 0 then
    v_parts := v_parts || 'r.tour_id = any($19)'::text;
  end if;

  -- UTC days, inclusive, on the day the card is listed under.
  if p_date_from is not null and p_date_to is not null and p_date_from > p_date_to then
    raise exception 'p_date_from is after p_date_to' using errcode = '22023';
  end if;
  if p_date_from is not null then
    v_parts := v_parts || 'r.day >= $13'::text;
  end if;
  if p_date_to is not null then
    v_parts := v_parts || 'r.day <= $14'::text;
  end if;

  o_sql := coalesce(nullif(pg_catalog.array_to_string(v_parts, ' and '), ''), 'true');
end;
$$;

revoke all on function public.report_search_where(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], date, date, text[]) from public;
grant execute on function public.report_search_where(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], date, date, text[]) to anon, authenticated, service_role;

-- One page of saved reports, in contract order:
--   last_move_time desc nulls last, id ascending in byte order (collate "C").
-- Cursor: the last row of the previous page, (p_after_time, p_after_id),
-- with p_after_time the row's last_move_time exactly as returned; null with
-- p_after_id set continues among undated games. Never send PostgREST order=:
-- the rows already come in this order, and a re-sort in the database
-- collation is a different order. Embeds (tours!games_tour_id_fkey(...))
-- work as on the games table.
create or replace function public.search_report_games(
  p_query text default null,
  p_types text[] default null,
  p_fide_id bigint default null,
  p_color text default null,
  p_results text[] default null,
  p_player_results text[] default null,
  p_time_controls text[] default null,
  p_eco text[] default null,
  p_rating_min integer default null,
  p_rating_max integer default null,
  p_rating_basis text default null,
  p_feds text[] default null,
  p_titles text[] default null,
  p_tour_ids text[] default null,
  p_date_from date default null,
  p_date_to date default null,
  p_after_time timestamptz default null,
  p_after_id text default null,
  p_limit integer default 30
)
returns setof public.games
language plpgsql
stable
rows 30
set search_path = ''
set plan_cache_mode = force_custom_plan
as $$
declare
  w record;
  v_limit integer;
  v_key bigint;
  v_id text;
  v_need integer;
  v_sql text;
  v_ids text[];
  v_keys bigint[];
  v_out text[] := '{}';
begin
  if p_limit is not null and (p_limit < 1 or p_limit > 100) then
    raise exception 'p_limit must be between 1 and 100' using errcode = '22023';
  end if;
  v_limit := coalesce(p_limit, 30);
  if p_after_time is not null and p_after_id is null then
    raise exception 'p_after_time needs p_after_id' using errcode = '22023';
  end if;
  if p_after_id is not null then
    v_key := public.report_search_sort_key(p_after_time);
    v_id := p_after_id;
  end if;

  w := public.report_search_where(p_query, p_types, p_fide_id, p_color,
    p_results, p_player_results, p_time_controls, p_eco, p_rating_min,
    p_rating_max, p_rating_basis, p_feds, p_titles, p_date_from, p_date_to,
    p_tour_ids);

  v_sql := pg_catalog.format(
    'select coalesce(pg_catalog.array_agg(x.game_id order by x.sort_key, x.game_id_c), ''{}''), '
    'coalesce(pg_catalog.array_agg(x.sort_key order by x.sort_key, x.game_id_c), ''{}'') '
    'from (select r.game_id, r.sort_key, r.game_id_c from public.report_search r '
    'where %s and ($15::bigint is null or (r.sort_key, r.game_id_c) > ($15, $16::text collate "C")) '
    'order by r.sort_key, r.game_id_c limit $17) x',
    w.o_sql);

  -- A row whose game is gone (only while maintenance is off) never shortens
  -- the page: read on past it until the page is full or the list ends.
  v_need := v_limit;
  loop
    execute v_sql into v_ids, v_keys
    using w.o_tokens, w.o_types, w.o_fide, w.o_results, w.o_player_results,
      w.o_time_controls, w.o_eco_lo, w.o_eco_hi, p_rating_min, p_rating_max,
      w.o_feds, w.o_titles, p_date_from, p_date_to, v_key, v_id, v_need,
      w.o_tokens_de, w.o_tour_ids;
    v_out := v_out || array(
      select u.id from pg_catalog.unnest(v_ids) with ordinality u(id, ord)
      where exists (select 1 from public.games g where g.id = u.id)
      order by u.ord);
    exit when pg_catalog.cardinality(v_ids) < v_need
      or pg_catalog.cardinality(v_out) >= v_limit;
    v_need := v_limit - pg_catalog.cardinality(v_out);
    v_key := v_keys[pg_catalog.cardinality(v_keys)];
    v_id := v_ids[pg_catalog.cardinality(v_ids)];
  end loop;

  return query
    select g.*
    from pg_catalog.unnest(v_out) with ordinality u(id, ord)
    join public.games g on g.id = u.id
    order by u.ord;
end;
$$;

comment on function public.search_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date, timestamptz, text, integer) is
  'Reports search and filters, one page (Trello #1535). Contract: docs/reports_search_contract.md.';

-- How many saved reports match (same filters, no cursor).
create or replace function public.count_report_games(
  p_query text default null,
  p_types text[] default null,
  p_fide_id bigint default null,
  p_color text default null,
  p_results text[] default null,
  p_player_results text[] default null,
  p_time_controls text[] default null,
  p_eco text[] default null,
  p_rating_min integer default null,
  p_rating_max integer default null,
  p_rating_basis text default null,
  p_feds text[] default null,
  p_titles text[] default null,
  p_tour_ids text[] default null,
  p_date_from date default null,
  p_date_to date default null
)
returns bigint
language plpgsql
stable
set search_path = ''
set plan_cache_mode = force_custom_plan
as $$
declare
  w record;
  v_count bigint;
begin
  w := public.report_search_where(p_query, p_types, p_fide_id, p_color,
    p_results, p_player_results, p_time_controls, p_eco, p_rating_min,
    p_rating_max, p_rating_basis, p_feds, p_titles, p_date_from, p_date_to,
    p_tour_ids);
  execute pg_catalog.format(
    'select count(*) from public.report_search r where %s', w.o_sql)
  into v_count
  using w.o_tokens, w.o_types, w.o_fide, w.o_results, w.o_player_results,
    w.o_time_controls, w.o_eco_lo, w.o_eco_hi, p_rating_min, p_rating_max,
    w.o_feds, w.o_titles, p_date_from, p_date_to, null::bigint, null::text,
    null::integer, w.o_tokens_de, w.o_tour_ids;
  return v_count;
end;
$$;

comment on function public.count_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date) is
  'Number of saved reports matching the search_report_games filters (Trello #1535).';

revoke all on function public.search_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date, timestamptz, text, integer) from public;
revoke all on function public.count_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date) from public;
grant execute on function public.search_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date, timestamptz, text, integer) to anon, authenticated, service_role;
grant execute on function public.count_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date) to anon, authenticated, service_role;
grant execute on function public.report_search_fold(text) to anon, authenticated, service_role;
grant execute on function public.report_search_fold_de(text) to anon, authenticated, service_role;
grant execute on function public.report_search_time_control(text) to anon, authenticated, service_role;
grant execute on function public.report_search_sort_key(timestamptz) to anon, authenticated, service_role;
grant execute on function public.report_search_trim(text) to anon, authenticated, service_role;

commit;

notify pgrst, 'reload schema';
