-- Position index for broadcast games: the Repertoire's realtime source.
--
-- A saved position, or a saved named line, matches a game when the game's
-- mainline passes through that position. `games` only holds the current
-- position and an ECO code written once from the first moves, so until now
-- a saved position found no game in play and a saved line was matched by a
-- code 20 to 40 percent of finished games carry wrongly.
--
-- `game_position_index` holds, for each game, the key of every mainline
-- position as a 64-bit hash. The edge function `index-game-positions`
-- keeps it current; pg_cron starts it when there is work (next migration).
-- The app reads it through `repertoire_games` and `repertoire_newest_day`
-- (20261208120200, applied once the backfill is verified).
--
-- A position key is the first four FEN fields, with the en passant square
-- only when an en passant capture is legal: what the phone (dartchess) and
-- gamebase (chess.js) write.
--
-- A game in play keeps its keys in `live_keys`, which no index covers, so a
-- move rewrites one heap tuple in place (a HOT update) and no index entry.
-- Once the game is settled (a result, or no move for six hours) its keys
-- move to `position_keys`, which the GIN index covers: one index write per
-- game, not one per move.
--
-- Additive, and safe to run twice. Nothing on `public.games` changes: no
-- column, no index, no trigger, no foreign key, so this takes no lock on it
-- beyond reading its row type. Nothing is ever deleted.
--
-- Run again over itself it takes no lock on its own tables either: every
-- statement that would (storage settings, indexes, row level security, a
-- new column) runs only when its object is not already as written here, and
-- lock_timeout stops the file rather than letting it queue writers behind a
-- lock it waits for. So an accidental re-run (`supabase db push` after a
-- psql apply that left no row in supabase_migrations.schema_migrations)
-- cannot stall the indexer or the reads. Record a psql apply with
-- `supabase migration repair --status applied 20261208120000`.

-- Day and position keys in one GIN index, so "this position on this day"
-- is one index probe whether the position is in ten games or in half of
-- them. btree_gin only adds operator classes; no existing index uses them.
create extension if not exists btree_gin with schema extensions;

begin;

set local lock_timeout = '5s';

-- The stored form of a position key: the first eight bytes of its SHA-256,
-- big-endian, as a signed 64-bit integer. `positionKeyHash` in the edge
-- function computes the same value; both are tested against one list of
-- pairs (supabase/tests/game_position_index.sql, positions_test.ts).
create or replace function public.repertoire_position_key_hash(p_key text)
returns bigint
language sql
immutable
strict
parallel safe
set search_path = ''
as $$
  select (
    'x' || pg_catalog.encode(
      pg_catalog.substring(
        pg_catalog.sha256(pg_catalog.convert_to(p_key, 'UTF8')), 1, 8
      ),
      'hex'
    )
  )::bit(64)::bigint;
$$;

-- The version of the keys the indexer writes: INDEX_VERSION in the edge
-- function's positions.ts, which a Deno test holds equal to the number
-- below. Rows of a lower version are indexed again. Raise both together,
-- only when the keys a PGN produces change.
create or replace function public.game_position_index_version()
returns smallint
language sql
immutable
parallel safe
set search_path = ''
as $$
  select 1::smallint;
$$;

-- One row per `games` row. No foreign key: a write here must never wait on,
-- or be undone by, a write to `games`. Rows are overwritten, never deleted;
-- the row of a game that no longer exists is overwritten as an 'orphan'.
create table if not exists public.game_position_index (
  game_id text primary key,
  -- games.game_day when the row was written. The stamp below carries it, so
  -- a game that moves to another day is written again.
  game_day date,
  -- The PGN's [ECO] tag when it is a code (B90), else games.eco.
  eco text,
  ply_count integer not null,
  -- repertoire_position_key_hash() of every mainline position from the
  -- start (ply 0) to the last legal move, each once, in the order reached.
  -- Empty while the game is in play (is_live): the keys are in live_keys.
  position_keys bigint[] not null,
  -- The same keys while the game is in play; null once it is settled. In no
  -- index, no index expression and no index predicate, so a move leaves
  -- every index alone.
  live_keys bigint[],
  -- True while the game is in play: games.status is '*' (or ongoing, live)
  -- and its last move is less than six hours old. It does not change while
  -- the game is played, so those updates stay HOT.
  is_live boolean not null default false,
  -- What the indexer compares to know the game changed:
  -- game_position_index_stamp(...) || '#' || the first 16 hex digits of
  -- md5(pgn). 'orphan' for the row of a deleted game.
  source_stamp text not null,
  -- ok | partial (stopped at an illegal move) | unparsed (no game in the
  -- PGN) | orphan (the game no longer exists; no keys, no day, no code)
  parse_status text not null,
  index_version smallint not null,
  indexed_at timestamptz not null default now(),
  constraint game_position_index_parse_status_check
    check (parse_status in ('ok', 'partial', 'unparsed', 'orphan')),
  constraint game_position_index_ply_count_check check (ply_count >= 0),
  constraint game_position_index_live_keys_check check (
    case
      when is_live then live_keys is not null
        and pg_catalog.cardinality(position_keys) = 0
      else live_keys is null
    end
  )
) with (fillfactor = 80);

-- Room on every page for the next version of a row in play, so its update
-- stays on the page (HOT). live_keys stays in the row up to about 8 KB
-- (some 1,000 plies) rather than going to TOAST, which would write a TOAST
-- row and its index entry on every move. (SET STORAGE takes an ACCESS
-- EXCLUSIVE lock, CREATE INDEX IF NOT EXISTS a SHARE lock and ENABLE ROW
-- LEVEL SECURITY an ACCESS EXCLUSIVE lock even when there is nothing to
-- do, so each runs only when needed.)
do $layout$
begin
  if not exists (
    select 1 from pg_catalog.pg_class c
    where c.oid = 'public.game_position_index'::regclass
      and c.reloptions @> array['fillfactor=80']
  ) then
    alter table public.game_position_index set (fillfactor = 80);
  end if;
  if exists (
    select 1 from pg_catalog.pg_attribute a
    where a.attrelid = 'public.game_position_index'::regclass
      and a.attname = 'live_keys'
      and a.attstorage <> 'm'
  ) then
    alter table public.game_position_index alter column live_keys set storage main;
  end if;

  -- "This position, on these days." One probe per day: the index
  -- intersects the day's rows with the key's rows itself, so a position in
  -- half of all games costs what a rare one does. fastupdate off: a read
  -- never has to scan a list of pending entries. Settled games only: a game
  -- in play has no key here.
  if pg_catalog.to_regclass('public.game_position_index_day_keys_idx') is null then
    create index game_position_index_day_keys_idx
      on public.game_position_index using gin (game_day, position_keys)
      with (fastupdate = off);
  end if;

  -- "These ECO codes, newest day first."
  if pg_catalog.to_regclass('public.game_position_index_eco_day_idx') is null then
    create index game_position_index_eco_day_idx
      on public.game_position_index (eco, game_day desc, game_id)
      where eco is not null;
  end if;

  -- The games in play, by day: at most a few hundred rows. Reads compare
  -- their live_keys in the row.
  if pg_catalog.to_regclass('public.game_position_index_live_day_idx') is null then
    create index game_position_index_live_day_idx
      on public.game_position_index (game_day)
      where is_live;
  end if;

  if not (
    select c.relrowsecurity from pg_catalog.pg_class c
    where c.oid = 'public.game_position_index'::regclass
  ) then
    alter table public.game_position_index enable row level security;
  end if;
end;
$layout$;

-- Public broadcast data, like `games`: anyone may read, only the service
-- role writes (it bypasses row level security).
do $policy$
begin
  if not exists (
    select 1 from pg_catalog.pg_policies
    where schemaname = 'public'
      and tablename = 'game_position_index'
      and policyname = 'game_position_index_read'
  ) then
    create policy game_position_index_read on public.game_position_index
      for select to anon, authenticated using (true);
  end if;
end;
$policy$;

revoke all on table public.game_position_index from public, anon, authenticated;
grant select on table public.game_position_index to anon, authenticated;
grant select, insert, update on table public.game_position_index to service_role;

-- Days the backfill found fully indexed and current, so it does not read
-- them again before their recheck. Bookkeeping for the indexer only.
--   checked_at       every game of the day has a current row (days 2 to
--                    the floor; read again after six hours)
--   rows_checked_at  every row the day has is current (also days past the
--                    floor, which only have the rows written while they
--                    were inside it; read again after seven days)
create table if not exists public.game_position_index_days (
  game_day date primary key,
  index_version smallint not null,
  checked_at timestamptz not null default now(),
  rows_checked_at timestamptz
);

do $days$
begin
  if not exists (
    select 1 from pg_catalog.pg_attribute a
    where a.attrelid = 'public.game_position_index_days'::regclass
      and a.attname = 'rows_checked_at'
      and not a.attisdropped
  ) then
    alter table public.game_position_index_days add column rows_checked_at timestamptz;
  end if;
  if not (
    select c.relrowsecurity from pg_catalog.pg_class c
    where c.oid = 'public.game_position_index_days'::regclass
  ) then
    alter table public.game_position_index_days enable row level security;
  end if;
end;
$days$;

revoke all on table public.game_position_index_days from public, anon, authenticated;
grant select, insert, update on table public.game_position_index_days to service_role;

-- One row per mode: the edge function's loop that holds it, until when. A
-- loop renews it on every pass; a loop that died leaves it to expire. A
-- call that finds an unexpired run of its mode does nothing, and the kick
-- does not even call. Rows are overwritten, never deleted.
create table if not exists public.game_position_index_runs (
  mode text primary key,
  run_id text not null,
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  constraint game_position_index_runs_mode_check
    check (mode in ('live', 'backfill', 'sweep'))
);

do $runs$
begin
  if not (
    select c.relrowsecurity from pg_catalog.pg_class c
    where c.oid = 'public.game_position_index_runs'::regclass
  ) then
    alter table public.game_position_index_runs enable row level security;
  end if;
end;
$runs$;
revoke all on table public.game_position_index_runs from public, anon, authenticated;
grant select, insert, update on table public.game_position_index_runs to service_role;

-- In play: not a result, and moved in the last six hours. A '*' game that
-- stopped moving (an abandoned board) is settled after six hours.
create or replace function public.game_position_index_is_live(
  p_status text,
  p_last_move_time timestamptz
)
returns boolean
language sql
stable
parallel safe
set search_path = ''
as $$
  select coalesce(p_status, '*') in ('*', 'ongoing', 'live')
    and coalesce(p_last_move_time >= pg_catalog.now() - interval '6 hours', false);
$$;

-- The cheap half of a row's stamp: columns that move when a move arrives or
-- the relay rewrites the game, read without opening the PGN.
-- octet_length() of a stored PGN comes from its header. The current
-- position catches a corrected move that leaves the length alone; the day
-- and games.eco are in it because the row copies them; L or S is whether
-- the game is in play, so a game that settles is written again. games.eco
-- is free text and comes last.
--   2.<pgn bytes>.<plies>.<last move, epoch microseconds>.<md5(fen), 12>.
--   <days since 2000-01-01>.<L|S>.<eco>
create or replace function public.game_position_index_stamp(
  p_pgn_bytes integer,
  p_ply_count integer,
  p_last_move_time timestamptz,
  p_fen text,
  p_game_day date,
  p_eco text,
  p_status text
)
returns text
language sql
stable
parallel safe
set search_path = ''
as $$
  select '2.' || coalesce(p_pgn_bytes, -1)::text
    || '.' || coalesce(p_ply_count, -1)::text
    || '.' || coalesce(
      (pg_catalog.date_part('epoch', p_last_move_time) * 1000000)::bigint::text,
      ''
    )
    || '.' || coalesce(pg_catalog.substr(pg_catalog.md5(p_fen), 1, 12), '')
    || '.' || coalesce((p_game_day - pg_catalog.make_date(2000, 1, 1))::text, '')
    || '.' || case
      when public.game_position_index_is_live(p_status, p_last_move_time)
        then 'L'
      else 'S'
    end
    || '.' || coalesce(p_eco, '');
$$;

-- The last move time a stamp carries, in microseconds; null when it has
-- none (no move yet, an orphan row).
create or replace function public.game_position_index_stamp_micros(
  p_stamp text
)
returns bigint
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case
    when pg_catalog.split_part(p_stamp, '.', 4) ~ '^-?[0-9]{1,18}$'
      then pg_catalog.split_part(p_stamp, '.', 4)::bigint
  end;
$$;

-- What the live loop reads every ten seconds: the games that moved in the
-- last [p_active_minutes] (idx_games_last_move_time_not_null) and the rows
-- still in play (game_position_index_live_day_idx), that have no row, a row
-- from an older indexer, or a row whose cheap stamp differs. A row in play
-- whose game settled or was deleted comes back here too. Newest move first;
-- the PGN is read only for the rows returned.
--
-- plpgsql with plan_cache_mode = force_custom_plan, never `language sql`: a
-- SQL function is planned without its argument values, so the planner cannot
-- tell that "moved in the last 30 minutes" is a few hundred games. It takes
-- a third of `games` and walks all of games_pkey. Rehearsed on production
-- (PostgreSQL 15.8, 2026-12-08, in a transaction that was rolled back): that
-- plan did not finish in 45 s; planned with the values, the same statement
-- takes 38 ms for 200 games and 2.6 ms for the kick's one.
create or replace function public.game_position_index_pending_live(
  p_limit integer default 200,
  p_index_version integer default null,
  p_active_minutes integer default 30
)
returns table (
  game_id text,
  pgn text,
  eco text,
  game_day date,
  source_stamp text,
  is_live boolean,
  gone boolean
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_custom_plan
as $$
#variable_conflict use_column
begin
  return query
  with candidates as (
    select g.id
    from public.games g
    where g.last_move_time >= pg_catalog.now() - pg_catalog.make_interval(
            mins => greatest(1, least(coalesce(p_active_minutes, 30), 1440))
          )
    union
    select i.game_id
    from public.game_position_index i
    where i.is_live
  ), stale as (
    select c.id, g.id is null as gone, g.last_move_time, s.stamp
    from candidates c
    left join public.games g on g.id = c.id
    left join public.game_position_index i on i.game_id = c.id
    cross join lateral (
      select public.game_position_index_stamp(
        pg_catalog.octet_length(g.pgn), g.live_ply_count, g.last_move_time,
        g.fen, g.game_day, g.eco, g.status
      ) as stamp
    ) s
    where case
      when g.id is null then i.game_id is not null and i.parse_status <> 'orphan'
      when i.game_id is null then true
      when i.index_version
           < coalesce(p_index_version, public.game_position_index_version())
        then true
      else not pg_catalog.starts_with(i.source_stamp, s.stamp || '#')
    end
    order by g.last_move_time desc nulls last
    limit greatest(1, least(coalesce(p_limit, 200), 1000))
  )
  select t.id, g.pgn, g.eco, g.game_day,
         case
           when t.gone then 'orphan'
           else t.stamp || '#'
             || coalesce(pg_catalog.substr(pg_catalog.md5(g.pgn), 1, 16), '')
         end,
         coalesce(public.game_position_index_is_live(g.status, g.last_move_time), false),
         t.gone
  from stale t
  left join public.games g on g.id = t.id
  order by t.last_move_time desc nulls last;
end;
$$;

-- The re-check the hub's own reconciler calls for: every game of the last
-- [p_days] days (and the shells of the coming week) that is not moving now,
-- with no row, a row from an older indexer, or a row whose cheap stamp
-- differs; for the last [p_exact_days] days also a row whose PGN hash
-- differs (a PGN corrected with the same length, last move and final
-- position). And the rows of those days whose game no longer exists.
-- Games that moved in the last half hour are the live read's.
-- Planned with its argument values, like the live read above.
create or replace function public.game_position_index_pending_sweep(
  p_limit integer default 200,
  p_index_version integer default null,
  p_days integer default 7,
  p_exact_days integer default 2
)
returns table (
  game_id text,
  pgn text,
  eco text,
  game_day date,
  source_stamp text,
  is_live boolean,
  gone boolean
)
language plpgsql
stable
security definer
set search_path = ''
set plan_cache_mode = force_custom_plan
as $$
#variable_conflict use_column
begin
  return query
  with stale as (
    select g.id, g.game_day, false as gone, s.stamp
    from public.games g
    cross join lateral (
      select public.game_position_index_stamp(
        pg_catalog.octet_length(g.pgn), g.live_ply_count, g.last_move_time,
        g.fen, g.game_day, g.eco, g.status
      ) as stamp
    ) s
    left join public.game_position_index i on i.game_id = g.id
    where g.game_day >= (pg_catalog.now() at time zone 'UTC')::date
            - greatest(0, least(coalesce(p_days, 7), 30))
      and g.game_day <= (pg_catalog.now() at time zone 'UTC')::date + 7
      and (g.last_move_time is null
           or g.last_move_time < pg_catalog.now() - interval '30 minutes')
      and case
        when i.game_id is null then true
        when i.index_version
             < coalesce(p_index_version, public.game_position_index_version())
          then true
        when not pg_catalog.starts_with(i.source_stamp, s.stamp || '#') then true
        -- Only a row that passed the cheap checks has its PGN hashed.
        when g.game_day >= (pg_catalog.now() at time zone 'UTC')::date
               - greatest(0, least(coalesce(p_exact_days, 2), 30)) then
          i.source_stamp <> s.stamp || '#'
            || coalesce(pg_catalog.substr(pg_catalog.md5(g.pgn), 1, 16), '')
        else false
      end
    union all
    -- Rows of those days whose game is gone: one GIN probe per day.
    select i.game_id, i.game_day, true, null
    from public.game_position_index i
    where i.game_day = any (array(
            select d::date
            from pg_catalog.generate_series(
              ((pg_catalog.now() at time zone 'UTC')::date
                - greatest(0, least(coalesce(p_days, 7), 30)))::timestamp,
              ((pg_catalog.now() at time zone 'UTC')::date + 7)::timestamp,
              interval '1 day'
            ) d
          ))
      and i.parse_status <> 'orphan'
      and not exists (select 1 from public.games g where g.id = i.game_id)
  ), picked as (
    select st.id, st.game_day, st.gone, st.stamp
    from stale st
    order by st.game_day desc nulls last
    limit greatest(1, least(coalesce(p_limit, 200), 1000))
  )
  select p.id, g.pgn, g.eco, g.game_day,
         case
           when p.gone then 'orphan'
           else p.stamp || '#'
             || coalesce(pg_catalog.substr(pg_catalog.md5(g.pgn), 1, 16), '')
         end,
         coalesce(public.game_position_index_is_live(g.status, g.last_move_time), false),
         p.gone
  from picked p
  left join public.games g on g.id = p.id
  order by p.game_day desc nulls last;
end;
$$;

-- History, newest day first, from today back [p_floor_days] days: games
-- that are not moving now with no row, a row from an older indexer, or a
-- row whose cheap stamp differs (a game added late, hydrated, corrected or
-- moved to this day), and rows of the day whose game no longer exists. A
-- day found current is written to game_position_index_days and not read
-- again for [p_recheck_hours]; today and yesterday are always read.
--
-- Then the days past the floor that hold rows (each was inside it once,
-- so it has a game_position_index_days row), newest first: only the rows
-- they have, compared the same way, each day once every seven days. A game
-- indexed inside the window and rewritten after it left (a corrected move,
-- code or day) is written again within a week instead of being matched by
-- its old keys for good. A game past the floor with no row is left alone;
-- the reads find it by games.eco (p_unindexed_eco_codes). After
-- game_position_index_version() is raised, those rows are written again as
-- their days come due, within the week. Measured on production's games
-- (2026-12-08), reading the stamps of a day 120 days back (656 games) takes
-- 7.7 ms warm and 166 ms from disk, once a week per day of history.
--
-- A call stops reading days after about two seconds and returns what it
-- found; the days it confirmed are remembered, so the next call carries on
-- from there.
create or replace function public.game_position_index_pending_backfill(
  p_limit integer default 200,
  p_index_version integer default null,
  p_floor_days integer default 90,
  p_recheck_hours integer default 6
)
returns table (
  game_id text,
  pgn text,
  eco text,
  game_day date,
  source_stamp text,
  is_live boolean,
  gone boolean
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_today date := (pg_catalog.now() at time zone 'UTC')::date;
  v_floor integer := greatest(0, least(coalesce(p_floor_days, 90), 36500));
  v_version integer := coalesce(
    p_index_version, public.game_position_index_version()
  );
  v_left integer := greatest(1, least(coalesce(p_limit, 200), 1000));
  v_recheck interval := pg_catalog.make_interval(
    hours => greatest(1, least(coalesce(p_recheck_hours, 6), 8760))
  );
  -- A day past the floor is read again after this long.
  v_past_recheck constant interval := interval '7 days';
  v_deadline timestamptz := pg_catalog.clock_timestamp() + interval '2 seconds';
  -- Inside the floor: the next day to read, as days back from today.
  v_next integer := 0;
  v_back integer;
  -- Past the floor: every day read is older than this one.
  v_past_floor boolean := false;
  v_below date := v_today - v_floor;
  v_day date;
  v_found integer;
begin
  loop
    if not v_past_floor and v_next > v_floor then
      v_past_floor := true;
    end if;

    if not v_past_floor then
      v_back := v_next;
      v_next := v_next + 1;
      v_day := v_today - v_back;
      if v_back >= 2 and exists (
        select 1
        from public.game_position_index_days d
        where d.game_day = v_day
          and d.index_version >= v_version
          and d.checked_at > pg_catalog.now() - v_recheck
      ) then
        continue;
      end if;
    else
      select d.game_day
        into v_day
      from public.game_position_index_days d
      where d.game_day < v_below
        and coalesce(d.rows_checked_at, d.checked_at)
            <= pg_catalog.now() - v_past_recheck
      order by d.game_day desc
      limit 1;
      exit when not found;
      v_below := v_day;
    end if;

    return query
      with stale as (
        select g.id, false as gone
        from public.games g
        left join public.game_position_index i on i.game_id = g.id
        where g.game_day = v_day
          and (g.last_move_time is null
               or g.last_move_time < pg_catalog.now() - interval '30 minutes')
          and (
            -- Past the floor a game with no row stays without one.
            (i.game_id is null and not v_past_floor)
            or i.index_version < v_version
            or not pg_catalog.starts_with(
              i.source_stamp,
              public.game_position_index_stamp(
                pg_catalog.octet_length(g.pgn), g.live_ply_count,
                g.last_move_time, g.fen, g.game_day, g.eco, g.status
              ) || '#'
            )
          )
        union all
        select i.game_id, true
        from public.game_position_index i
        where i.game_day = v_day
          and i.parse_status <> 'orphan'
          and not exists (select 1 from public.games g where g.id = i.game_id)
        limit v_left
      )
      select s.id, g.pgn, g.eco, g.game_day,
             case
               when s.gone then 'orphan'
               else public.game_position_index_stamp(
                   pg_catalog.octet_length(g.pgn), g.live_ply_count,
                   g.last_move_time, g.fen, g.game_day, g.eco, g.status
                 ) || '#'
                 || coalesce(pg_catalog.substr(pg_catalog.md5(g.pgn), 1, 16), '')
             end,
             coalesce(
               public.game_position_index_is_live(g.status, g.last_move_time),
               false
             ),
             s.gone
      from stale s
      left join public.games g on g.id = s.id;
    get diagnostics v_found = row_count;

    if v_found > 0 then
      v_left := v_left - v_found;
      exit when v_left <= 0;
    elsif v_past_floor then
      -- Its rows are current; whether it has every game is not known.
      update public.game_position_index_days d
         set rows_checked_at = pg_catalog.now()
       where d.game_day = v_day;
    elsif v_back >= 2 then
      insert into public.game_position_index_days as d
        (game_day, index_version, checked_at, rows_checked_at)
      values (v_day, v_version, pg_catalog.now(), pg_catalog.now())
      on conflict (game_day) do update
        set index_version = greatest(d.index_version, excluded.index_version),
            checked_at = excluded.checked_at,
            rows_checked_at = excluded.rows_checked_at;
    end if;
    exit when pg_catalog.clock_timestamp() > v_deadline;
  end loop;
end;
$$;

-- Writes a batch of rows the edge function built:
--   [{ "game_id", "game_day", "eco", "ply_count", "position_keys": ["-12", ...],
--      "source_stamp", "parse_status", "index_version", "is_live" }, ...]
-- Hashes travel as strings (JSON numbers stop at 2^53). A row is
-- overwritten whole: a game whose PGN was replaced keeps none of its old
-- keys. A row in play (is_live) keeps its keys in live_keys; a settled row
-- in position_keys.
--
-- Declined, and listed in "declined":
--   - a row for a game that no longer exists (an 'orphan' row is the
--     opposite: written only for a game that no longer exists, over the
--     row it had);
--   - a row from an older indexer than the stored one;
--   - an older read: the row's cheap stamp is not the game's current one,
--     and either the stored row's is, or the row has fewer plies and a last
--     move no newer than the stored row's. A read that is current always
--     wins, so a takeback or a corrected PGN is written.
-- The check is made on the stored row as it is when the write takes it, so
-- two calls writing the same game at once cannot undo the newer read.
-- A row that is not well formed is skipped and counted; one bad row never
-- fails the batch. Running the same batch twice leaves the same rows.
create or replace function public.game_position_index_apply(p_rows jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_received integer;
  v_applied integer;
  v_declined jsonb;
begin
  if p_rows is null or pg_catalog.jsonb_typeof(p_rows) <> 'array' then
    raise exception 'p_rows must be a JSON array' using errcode = '22023';
  end if;
  v_received := pg_catalog.jsonb_array_length(p_rows);

  with valid as materialized (
    select e.value as r, e.ordinality
    from pg_catalog.jsonb_array_elements(p_rows) with ordinality as e
    where pg_catalog.jsonb_typeof(e.value) = 'object'
      and pg_catalog.jsonb_typeof(e.value -> 'game_id') = 'string'
      and e.value ->> 'game_id' <> ''
      and (
        coalesce(pg_catalog.jsonb_typeof(e.value -> 'game_day'), 'null') = 'null'
        or (
          pg_catalog.jsonb_typeof(e.value -> 'game_day') = 'string'
          and e.value ->> 'game_day'
              ~ '^[12]\d{3}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$'
        )
      )
      and coalesce(pg_catalog.jsonb_typeof(e.value -> 'eco'), 'null')
          in ('string', 'null')
      and pg_catalog.jsonb_typeof(e.value -> 'ply_count') = 'number'
      and e.value ->> 'ply_count' ~ '^\d{1,6}$'
      and pg_catalog.jsonb_typeof(e.value -> 'position_keys') = 'array'
      and not exists (
        select 1
        from pg_catalog.jsonb_array_elements(e.value -> 'position_keys') k
        where case
                when pg_catalog.jsonb_typeof(k.value) <> 'string' then true
                when (k.value #>> '{}') !~ '^-?\d{1,19}$' then true
                else (k.value #>> '{}')::numeric
                     not between -9223372036854775808 and 9223372036854775807
              end
      )
      and pg_catalog.jsonb_typeof(e.value -> 'source_stamp') = 'string'
      and e.value ->> 'source_stamp' <> ''
      and coalesce(e.value ->> 'parse_status', '')
          in ('ok', 'partial', 'unparsed', 'orphan')
      and pg_catalog.jsonb_typeof(e.value -> 'index_version') = 'number'
      and e.value ->> 'index_version' ~ '^\d{1,4}$'
      and coalesce(pg_catalog.jsonb_typeof(e.value -> 'is_live'), 'null')
          in ('boolean', 'null')
  ), dated as materialized (
    -- The first of the month plus the day never fails; a day the month does
    -- not have (02-30) lands in the next month and is dropped below.
    select v.r, v.ordinality,
      pg_catalog.make_date(
        pg_catalog.substring(v.r ->> 'game_day', 1, 4)::integer,
        pg_catalog.substring(v.r ->> 'game_day', 6, 2)::integer,
        1
      ) + (pg_catalog.substring(v.r ->> 'game_day', 9, 2)::integer - 1)
        as game_day
    from valid v
  ), incoming as materialized (
    -- The same game twice in one batch: the last one stands.
    select distinct on (d.r ->> 'game_id')
      d.r ->> 'game_id' as game_id,
      d.game_day,
      nullif(d.r ->> 'eco', '') as eco,
      (d.r ->> 'ply_count')::integer as ply_count,
      array(
        select (k.value #>> '{}')::bigint
        from pg_catalog.jsonb_array_elements(d.r -> 'position_keys')
          with ordinality as k
        order by k.ordinality
      ) as position_keys,
      d.r ->> 'source_stamp' as source_stamp,
      d.r ->> 'parse_status' as parse_status,
      (d.r ->> 'index_version')::smallint as index_version,
      coalesce((d.r ->> 'is_live')::boolean, false) as is_live
    from dated d
    where d.game_day is null
       or pg_catalog.to_char(d.game_day, 'YYYY-MM-DD') = d.r ->> 'game_day'
    order by d.r ->> 'game_id', d.ordinality desc
  ), allowed as (
    select n.*
    from incoming n
    where case
      when n.parse_status = 'orphan' then
        not exists (select 1 from public.games g where g.id = n.game_id)
        and exists (
          select 1 from public.game_position_index i where i.game_id = n.game_id
        )
      else exists (select 1 from public.games g where g.id = n.game_id)
    end
  ), written as (
    insert into public.game_position_index as i (
      game_id, game_day, eco, ply_count, position_keys, live_keys, is_live,
      source_stamp, parse_status, index_version, indexed_at
    )
    select a.game_id,
           case when a.parse_status = 'orphan' then null else a.game_day end,
           case when a.parse_status = 'orphan' then null else a.eco end,
           case when a.parse_status = 'orphan' then 0 else a.ply_count end,
           case
             when a.parse_status = 'orphan' or a.is_live then '{}'::bigint[]
             else a.position_keys
           end,
           case
             when a.parse_status <> 'orphan' and a.is_live then a.position_keys
           end,
           a.parse_status <> 'orphan' and a.is_live,
           a.source_stamp, a.parse_status, a.index_version, pg_catalog.now()
    from allowed a
    on conflict (game_id) do update
      set game_day = excluded.game_day,
          eco = excluded.eco,
          ply_count = excluded.ply_count,
          position_keys = excluded.position_keys,
          live_keys = excluded.live_keys,
          is_live = excluded.is_live,
          source_stamp = excluded.source_stamp,
          parse_status = excluded.parse_status,
          index_version = excluded.index_version,
          indexed_at = excluded.indexed_at
      where i.index_version < excluded.index_version
         or (
           i.index_version = excluded.index_version
           and (
             excluded.parse_status = 'orphan'
             or not exists (
               select 1
               from public.games g
               cross join lateral (
                 select public.game_position_index_stamp(
                   pg_catalog.octet_length(g.pgn), g.live_ply_count,
                   g.last_move_time, g.fen, g.game_day, g.eco, g.status
                 ) || '#' as current
               ) c
               where g.id = excluded.game_id
                 -- The row was read before the game's last change ...
                 and not pg_catalog.starts_with(excluded.source_stamp, c.current)
                 -- ... and the stored row is newer: it is current, or it
                 -- has more plies and a last move at least as late.
                 and (
                   pg_catalog.starts_with(i.source_stamp, c.current)
                   or (
                     excluded.ply_count < i.ply_count
                     and coalesce(
                       public.game_position_index_stamp_micros(excluded.source_stamp),
                       -9223372036854775808
                     ) <= coalesce(
                       public.game_position_index_stamp_micros(i.source_stamp),
                       -9223372036854775808
                     )
                   )
                 )
             )
           )
         )
    returning i.game_id
  )
  select pg_catalog.count(w.game_id)::integer,
         coalesce(
           (
             select pg_catalog.jsonb_agg(n.game_id order by n.game_id)
             from incoming n
             where not exists (select 1 from written x where x.game_id = n.game_id)
           ),
           '[]'::jsonb
         )
    into v_applied, v_declined
  from written w;

  return pg_catalog.jsonb_build_object(
    'received', v_received,
    'applied', v_applied,
    'skipped', v_received - v_applied,
    'declined', v_declined
  );
end;
$$;

-- Takes, or renews, the run of [p_mode] for [p_run_id] until
-- [p_ttl_seconds] from now. True when the caller holds it: nobody held it,
-- the holder's time ran out, or the caller already held it.
create or replace function public.game_position_index_claim(
  p_mode text,
  p_run_id text,
  p_ttl_seconds integer default 30
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_mode text := lower(btrim(coalesce(p_mode, '')));
  v_claimed boolean;
begin
  if v_mode not in ('live', 'backfill', 'sweep') then
    raise exception 'unknown mode %', p_mode using errcode = '22023';
  end if;
  if coalesce(btrim(p_run_id), '') = '' then
    raise exception 'p_run_id is required' using errcode = '22023';
  end if;

  insert into public.game_position_index_runs as r
    (mode, run_id, started_at, expires_at)
  values (
    v_mode, p_run_id, pg_catalog.now(),
    pg_catalog.now() + pg_catalog.make_interval(
      secs => greatest(5, least(coalesce(p_ttl_seconds, 30), 600))
    )
  )
  on conflict (mode) do update
    set run_id = excluded.run_id,
        started_at = case
          when r.run_id = excluded.run_id then r.started_at
          else excluded.started_at
        end,
        expires_at = excluded.expires_at
    where r.run_id = excluded.run_id
       or r.expires_at <= pg_catalog.now()
  returning true into v_claimed;

  return coalesce(v_claimed, false);
end;
$$;

-- Ends the run of [p_mode] if [p_run_id] still holds it.
create or replace function public.game_position_index_release(
  p_mode text,
  p_run_id text
)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.game_position_index_runs r
     set expires_at = pg_catalog.now()
   where r.mode = lower(btrim(coalesce(p_mode, '')))
     and r.run_id = p_run_id
     and r.expires_at > pg_catalog.now();
$$;

-- Starts the edge function when there is work for [p_mode] and no loop of
-- that mode is running, with the dispatcher's stream token (the function's
-- own auth: verify_jwt is off).
--   live:     pending_live has a game (a move to index, a game to settle)
--   backfill: pending_backfill has a game in the last 90 days, or a stale
--             row on a day past them that is due its weekly re-check
--   sweep:    pending_sweep has a game in the last 7 days
-- The function answers 202 at once and works in the background, so the
-- request never holds pg_net's queue: the timeout is 5 s for every mode. A
-- call to a function that is not deployed is answered 404 and changes
-- nothing.
create or replace function public.kick_index_game_positions(
  p_mode text default 'live'
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_mode text := lower(btrim(coalesce(p_mode, 'live')));
  v_version integer := public.game_position_index_version();
  v_url text;
  v_token text;
  v_headers jsonb := jsonb_build_object('Content-Type', 'application/json');
begin
  if v_mode not in ('live', 'backfill', 'sweep') then
    raise exception 'unknown mode %', p_mode using errcode = '22023';
  end if;

  -- A loop of this mode is running; it reads again by itself.
  if exists (
    select 1
    from public.game_position_index_runs r
    where r.mode = v_mode
      and r.expires_at > pg_catalog.now()
  ) then
    return;
  end if;

  if v_mode = 'live' then
    if not exists (
      select 1 from public.game_position_index_pending_live(1, v_version)
    ) then
      return;
    end if;
  elsif v_mode = 'backfill' then
    if not exists (
      select 1 from public.game_position_index_pending_backfill(1, v_version)
    ) then
      return;
    end if;
  else
    if not exists (
      select 1 from public.game_position_index_pending_sweep(1, v_version)
    ) then
      return;
    end if;
  end if;

  v_url := public.get_vault_secret('index_game_positions_url');
  if v_url is null or v_url = '' then
    v_url := 'https://oelbsuggrzyqwzmvidju.supabase.co/functions/v1/index-game-positions';
  end if;

  v_token := public.get_vault_secret('live_dispatch_token');
  if v_token is not null and v_token <> '' then
    v_headers := v_headers || jsonb_build_object('x-stream-token', v_token);
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('mode', v_mode),
      headers := v_headers,
      timeout_milliseconds := 5000
    );
  exception when others then
    null;
  end;
end;
$$;

-- The hash is public (the app hashes nothing itself, but it is harmless);
-- everything else is the indexer's.
revoke all on function public.repertoire_position_key_hash(text) from public;
grant execute on function public.repertoire_position_key_hash(text) to anon, authenticated, service_role;

revoke all on function public.game_position_index_version() from public, anon, authenticated;
revoke all on function public.game_position_index_is_live(text, timestamptz) from public, anon, authenticated;
revoke all on function public.game_position_index_stamp(integer, integer, timestamptz, text, date, text, text) from public, anon, authenticated;
revoke all on function public.game_position_index_stamp_micros(text) from public, anon, authenticated;
revoke all on function public.game_position_index_pending_live(integer, integer, integer) from public, anon, authenticated;
revoke all on function public.game_position_index_pending_sweep(integer, integer, integer, integer) from public, anon, authenticated;
revoke all on function public.game_position_index_pending_backfill(integer, integer, integer, integer) from public, anon, authenticated;
revoke all on function public.game_position_index_apply(jsonb) from public, anon, authenticated;
revoke all on function public.game_position_index_claim(text, text, integer) from public, anon, authenticated;
revoke all on function public.game_position_index_release(text, text) from public, anon, authenticated;
revoke all on function public.kick_index_game_positions(text) from public, anon, authenticated;
grant execute on function public.game_position_index_version() to service_role;
grant execute on function public.game_position_index_is_live(text, timestamptz) to service_role;
grant execute on function public.game_position_index_stamp(integer, integer, timestamptz, text, date, text, text) to service_role;
grant execute on function public.game_position_index_stamp_micros(text) to service_role;
grant execute on function public.game_position_index_pending_live(integer, integer, integer) to service_role;
grant execute on function public.game_position_index_pending_sweep(integer, integer, integer, integer) to service_role;
grant execute on function public.game_position_index_pending_backfill(integer, integer, integer, integer) to service_role;
grant execute on function public.game_position_index_apply(jsonb) to service_role;
grant execute on function public.game_position_index_claim(text, text, integer) to service_role;
grant execute on function public.game_position_index_release(text, text) to service_role;
grant execute on function public.kick_index_game_positions(text) to service_role;

commit;

notify pgrst, 'reload schema';
