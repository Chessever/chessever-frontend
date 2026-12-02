-- Live move classifications for switched-on events. Source of truth:
-- chessever_cloudflare apps/analysis/sql/live-reports.sql (applied to production 2026-12-02).

-- Live reports: move classifications written into a game's PGN while it is
-- being played, for the events switched on here (apps/analysis/src/live-reports.ts).
--
-- Three objects, all service-role only:
--   live_report_events      which events are switched on, and until when
--   get_live_report_games   what the Worker polls, every two seconds while a
--                           switched-on game is in progress
--   store_live_report_pgn   the guarded writeback, like store_prewarmed_report_pgn
--                           but allowed on a game that has not finished
--
-- Idempotent: safe to run again. CREATE OR REPLACE keeps grants.

create table if not exists public.live_report_events (
  id bigint generated always as identity primary key,
  -- Exactly one of the two. A group covers every tour in it, including tours
  -- created after the row (a tiebreak section, for instance).
  tour_id text references public.tours (id) on delete cascade,
  group_broadcast_id text,
  enabled boolean not null default true,
  -- Null means until switched off.
  enabled_until timestamp with time zone,
  note text,
  created_at timestamp with time zone not null default now(),
  constraint live_report_events_one_target
    check (num_nonnulls(tour_id, group_broadcast_id) = 1)
);

create unique index if not exists live_report_events_tour_key
  on public.live_report_events (tour_id) where tour_id is not null;
create unique index if not exists live_report_events_group_key
  on public.live_report_events (group_broadcast_id)
  where group_broadcast_id is not null;

alter table public.live_report_events enable row level security;
revoke all on table public.live_report_events from public, anon, authenticated;
grant select, insert, update, delete on table public.live_report_events to service_role;

comment on table public.live_report_events is
  'Events whose games get move classifications written into their PGN as each move is played. Read by the chessever-analysis Worker.';

-- Games of switched-on events that are in progress, or finished recently.
--
-- `pgn` is returned only when it does not yet carry a ChessEver report stamp,
-- which is every time the broadcast has just written a new move. A game whose
-- PGN already carries our report costs one short row and nothing else.
create or replace function public.get_live_report_games(
  p_finished_within interval default interval '6 hours',
  p_limit integer default 200
)
returns table (
  game_id text,
  status text,
  finished boolean,
  pgn text,
  white_rating integer,
  black_rating integer,
  last_move_time timestamp with time zone
)
language sql
stable
security invoker
set search_path = public
as $$
  with switched_on as (
    select t.id
    from public.live_report_events e
    join public.tours t
      on t.id = e.tour_id
      or (e.group_broadcast_id is not null and t.group_broadcast_id = e.group_broadcast_id)
    where e.enabled
      and (e.enabled_until is null or e.enabled_until > now())
  )
  select
    g.id,
    g.status,
    public.is_game_finished(g.status),
    case when position('[ChessEverReport "' in g.pgn) > 0 then null else g.pgn end,
    case
      when g.players->0->>'rating' ~ '^[0-9]{1,4}$'
        and (g.players->0->>'rating')::integer between 1 and 4000
      then (g.players->0->>'rating')::integer
    end,
    case
      when g.players->1->>'rating' ~ '^[0-9]{1,4}$'
        and (g.players->1->>'rating')::integer between 1 and 4000
      then (g.players->1->>'rating')::integer
    end,
    coalesce(g.last_move_time, g.live_observed_at)
  from public.games g
  where g.tour_id in (select id from switched_on)
    and coalesce(g.pgn, '') ~ '(?m)^1[.]'
    and (
      (
        g.status = '*'
        and coalesce(g.last_move_time, g.live_observed_at) > now() - interval '12 hours'
      )
      or (
        public.is_game_finished(g.status)
        and coalesce(g.last_move_time, g.live_observed_at)
          > now() - coalesce(p_finished_within, interval '6 hours')
      )
    )
  order by coalesce(g.last_move_time, g.live_observed_at) desc nulls last, g.id
  limit greatest(1, least(coalesce(p_limit, 200), 500));
$$;

revoke all on function public.get_live_report_games(interval, integer)
  from public, anon, authenticated;
grant execute on function public.get_live_report_games(interval, integer)
  to service_role;

-- Stores a live report's PGN only while the game still carries the PGN that
-- was analysed. Whitespace at either end is ignored, as in
-- store_prewarmed_report_pgn. A broadcast move written while the report ran
-- makes this 'stale', and the next poll reports the newer PGN instead.
create or replace function public.store_live_report_pgn(
  p_game_id text,
  p_expected_pgn text,
  p_hydrated_pgn text
)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  current_pgn text;
begin
  if coalesce(btrim(p_game_id), '') = ''
    or coalesce(btrim(p_expected_pgn), '') = ''
    or coalesce(btrim(p_hydrated_pgn), '') = '' then
    raise exception 'game id and both PGNs are required';
  end if;

  select g.pgn into current_pgn
  from public.games g
  where g.id = p_game_id;

  if not found then
    return 'missing';
  end if;

  if btrim(current_pgn, E' \t\r\n') = btrim(p_hydrated_pgn, E' \t\r\n') then
    return 'already_hydrated';
  end if;

  update public.games g
  set pgn = p_hydrated_pgn
  where g.id = p_game_id
    and btrim(g.pgn, E' \t\r\n') = btrim(p_expected_pgn, E' \t\r\n');

  if found then
    return 'updated';
  end if;

  return 'stale';
end;
$$;

comment on function public.store_live_report_pgn(text, text, text) is
  'Stores a live report PGN on a game in progress or finished, only while the game still carries the PGN that was analyzed.';

revoke all on function public.store_live_report_pgn(text, text, text)
  from public, anon, authenticated;
grant execute on function public.store_live_report_pgn(text, text, text)
  to service_role;
