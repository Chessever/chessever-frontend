-- Today / For You: a tour's preview round is the one being played, not the
-- one that started last.
--
-- Speed Chess Championship (tour fqCjSUpE, 2026-12-16): every match of a
-- knockout stage shares one round file. The Round of 16 file started on
-- 2026-12-09 and was live (Caruana-Sindarov); the Quarterfinals file started
-- on 2026-12-16 and had finished (Lazavik-Praggnanandhaa). Both had games
-- today, both belong to the same tour (same avg_elo), so the tie was broken
-- by rounds.starts_at and the finished Quarterfinals won. Inside a shared
-- round the boards were then ranked by board number, which put the first
-- matches of the stage (a week old) next to the live game.
--
-- get_for_you_top_games, same signature, same columns, same grants:
--   * Category choice is unchanged (highest tours.avg_elo among rounds with a
--     game today, else among all played rounds).
--   * Inside that tour: a round with a live board first, then the latest
--     start, where a round's start is the later of rounds.starts_at and the
--     latest kickoff already reached in tours.info.matchSchedule for it (a
--     shared knockout round starts again with each match). The last move is
--     deliberately not used: relays touch last_move_time of old rounds (a
--     Titled Tuesday's Round 7 carried a move time the next day).
--   * Inside a match-play round (2+ games per unordered player pair on
--     average): the live match first, then the most recently active match,
--     its games newest first. Other rounds (Swiss, round robin, team, a
--     league with a few duplicated rows) keep the old order exactly: live
--     boards, then board number.
--
-- get_for_you_group_broadcasts, same signature and columns: an event with a
-- board in play is current even when none of its rounds started in the last
-- day (a shared knockout round keeps its first start for weeks).
--
-- for_you_schedule_time: new helper, reads a matchSchedule startsAt and
-- returns null instead of raising on anything that is not a timestamp.
--
-- Rollback: supabase/rollbacks/20261216180000_for_you_live_round_selection_rollback.sql

create or replace function public.for_you_schedule_time(p_value text)
returns timestamptz
language plpgsql
stable
set search_path to ''
as $function$
begin
  if p_value is null
     or p_value !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}(:?\d{2})?)?$' then
    return null;
  end if;
  return p_value::timestamptz;
exception when others then
  return null;
end;
$function$;

create or replace function public.get_for_you_top_games(p_event_ids text[], p_boards_per_event integer DEFAULT 4)
 RETURNS TABLE(event_id text, id text, round_id text, round_slug text, tour_id text, tour_slug text, name text, fen text, pgn text, players jsonb, last_move text, think_time integer, status text, search text[], lichess_id text, player_white text, player_black text, date_start date, time_start time without time zone, board_nr smallint, last_move_time timestamp with time zone, game_day date, last_clock_white real, last_clock_black real, eco text, opening_name text, time_control text, avg_elo smallint)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with params as (
    select greatest(1, least(coalesce(p_boards_per_event, 4), 12)) as board_count
  ),
  requested_events as (
    select distinct event_id
    from unnest(coalesce(p_event_ids, '{}'::text[])) as event_id
    where event_id is not null and event_id <> ''
  ),
  eligible_rounds as (
    select
      re.event_id,
      t.id as selected_tour_id,
      t.avg_elo as category_avg_elo,
      r.id as source_round_id,
      coalesce(r.starts_at, r.created_at) as source_round_time,
      rg.has_today,
      rg.has_live,
      greatest(coalesce(r.starts_at, r.created_at), ks.kickoff) as round_start
    from requested_events re
    join public.tours t on t.group_broadcast_id = re.event_id
    join public.rounds r on r.tour_id = t.id
    join lateral (
      select
        count(*) as real_game_count,
        bool_or(
          coalesce(g.game_day, g.last_move_time::date, g.date_start) = current_date
        ) as has_today,
        coalesce(bool_or(
          lower(btrim(coalesce(g.status, ''))) in ('*', 'ongoing')
          and nullif(btrim(g.last_move), '') is not null
          and g.last_move_time between now() - interval '120 minutes'
                                   and now() + interval '2 minutes'
        ), false) as has_live
      from public.games g
      where g.round_id = r.id
        and g.tour_id = t.id
        and not g.is_mirror
        and (
          g.fen is distinct from 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'
          or nullif(g.last_move, '') is not null
          or g.last_move_time is not null
          or coalesce(g.pgn, '') ~ '(?m)^1[.]'
        )
        and jsonb_array_length(coalesce(g.players, '[]'::jsonb)) >= 2
        and lower(btrim(coalesce(g.players->0->>'name', ''))) not in ('', '?', '??', 'tbd', 'tba', 'unknown')
        and lower(btrim(coalesce(g.players->1->>'name', ''))) not in ('', '?', '??', 'tbd', 'tba', 'unknown')
    ) rg on true
    left join lateral (
      select max(k.kickoff) as kickoff
      from (
        select public.for_you_schedule_time(e->>'startsAt') as kickoff
        from jsonb_array_elements(t.info->'matchSchedule') e
        where jsonb_typeof(t.info->'matchSchedule') = 'array'
          and jsonb_typeof(e) = 'object'
          and e->>'roundId' = r.id
      ) k
      where k.kickoff <= now()
    ) ks on jsonb_typeof(t.info->'matchSchedule') = 'array'
    where rg.real_game_count > 0
  ),
  today_round_sources as (
    select distinct on (er.event_id)
      er.event_id,
      0 as source_priority,
      er.selected_tour_id,
      er.category_avg_elo,
      er.source_round_id,
      er.source_round_time
    from eligible_rounds er
    where er.has_today
    order by
      er.event_id,
      er.category_avg_elo desc nulls last,
      er.has_live desc,
      er.round_start desc nulls last,
      er.source_round_time desc nulls last,
      er.selected_tour_id,
      er.source_round_id
  ),
  fallback_round_sources as (
    select distinct on (er.event_id)
      er.event_id,
      1 as source_priority,
      er.selected_tour_id,
      er.category_avg_elo,
      er.source_round_id,
      er.source_round_time
    from eligible_rounds er
    where not exists (
      select 1
      from today_round_sources trs
      where trs.event_id = er.event_id
    )
    order by
      er.event_id,
      er.category_avg_elo desc nulls last,
      er.has_live desc,
      er.round_start desc nulls last,
      er.source_round_time desc nulls last,
      er.selected_tour_id,
      er.source_round_id
  ),
  selected_round_sources as (
    select * from today_round_sources
    union all
    select * from fallback_round_sources
  ),
  round_games as (
    -- Rank on narrow rows; the wide columns (pgn above all) are read by
    -- primary key for the winning boards only.
    select
      srs.event_id,
      g.id,
      g.board_nr,
      g.player_max_rating,
      g.date_start,
      g.last_move_time,
      coalesce(
        lower(btrim(coalesce(g.status, ''))) in ('*', 'ongoing')
        and nullif(btrim(g.last_move), '') is not null
        and g.last_move_time between now() - interval '120 minutes'
                                 and now() + interval '2 minutes',
        false
      ) as is_live,
      -- One match = one unordered pair: FIDE ids when both sides have one,
      -- else the names as written.
      case
        when coalesce(g.players->0->>'fideId', '') ~ '^[1-9][0-9]*$'
         and coalesce(g.players->1->>'fideId', '') ~ '^[1-9][0-9]*$'
        then 'f:' || least((g.players->0->>'fideId')::bigint, (g.players->1->>'fideId')::bigint)
          || '-' || greatest((g.players->0->>'fideId')::bigint, (g.players->1->>'fideId')::bigint)
        else 'n:' || least(lower(btrim(g.players->0->>'name')), lower(btrim(g.players->1->>'name')))
          || '|' || greatest(lower(btrim(g.players->0->>'name')), lower(btrim(g.players->1->>'name')))
      end as pair_key
    from selected_round_sources srs
    join public.tours t on t.id = srs.selected_tour_id
    join public.rounds r on r.id = srs.source_round_id
      and r.tour_id = t.id
    join public.games g on g.round_id = r.id and g.tour_id = t.id
    join public.group_broadcasts gb on gb.id = t.group_broadcast_id
    where not g.is_mirror
      and (
        g.fen is distinct from 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'
        or nullif(g.last_move, '') is not null
        or g.last_move_time is not null
        or coalesce(g.pgn, '') ~ '(?m)^1[.]'
      )
      and jsonb_array_length(coalesce(g.players, '[]'::jsonb)) >= 2
      and lower(btrim(coalesce(g.players->0->>'name', ''))) not in ('', '?', '??', 'tbd', 'tba', 'unknown')
      and lower(btrim(coalesce(g.players->1->>'name', ''))) not in ('', '?', '??', 'tbd', 'tba', 'unknown')
  ),
  pair_games as (
    select
      rg.*,
      row_number() over (partition by rg.event_id, rg.pair_key order by rg.id) as pair_row,
      bool_or(rg.is_live) over (partition by rg.event_id, rg.pair_key) as pair_live,
      max(rg.last_move_time) filter (
        where rg.last_move_time <= now() + interval '2 minutes'
      ) over (partition by rg.event_id, rg.pair_key) as pair_activity
    from round_games rg
  ),
  match_games as (
    select
      pg.*,
      count(*) over (partition by pg.event_id)
        >= 2 * count(*) filter (where pg.pair_row = 1) over (partition by pg.event_id)
        as match_play_round
    from pair_games pg
  ),
  candidate_games as (
    select
      mg.*,
      row_number() over (
        partition by mg.event_id
        order by
          -- A stage may contain a month of match-play games. Its live board
          -- must fit in the home preview even after many finished games.
          mg.is_live desc,
          -- Match-play round: the rest of the live match, then the most
          -- recently active match, newest game first. Other rounds: no-ops.
          (mg.match_play_round and mg.pair_live) desc,
          case when mg.match_play_round then mg.pair_activity end desc nulls last,
          case when mg.match_play_round then mg.pair_key end,
          case when mg.match_play_round then mg.last_move_time end desc nulls last,
          mg.board_nr asc nulls last,
          mg.player_max_rating desc nulls last,
          mg.date_start desc nulls last,
          mg.last_move_time desc nulls last,
          mg.id asc
      ) as board_rank
    from match_games mg
  )
  select
    top_games.event_id,
    g.id,
    g.round_id,
    g.round_slug,
    g.tour_id,
    g.tour_slug,
    g.name,
    g.fen,
    g.pgn,
    g.players,
    g.last_move,
    g.think_time,
    g.status,
    g.search,
    g.lichess_id,
    g.player_white,
    g.player_black,
    g.date_start,
    g.time_start,
    g.board_nr,
    g.last_move_time,
    g.game_day,
    g.last_clock_white,
    g.last_clock_black,
    g.eco,
    g.opening_name,
    gb.time_control,
    t.avg_elo
  from candidate_games top_games
  cross join params p
  join public.games g on g.id = top_games.id
  join public.tours t on t.id = g.tour_id
  join public.group_broadcasts gb on gb.id = t.group_broadcast_id
  where top_games.board_rank <= p.board_count
  order by
    top_games.event_id,
    top_games.board_rank;
$function$;

create or replace function public.get_for_you_group_broadcasts(p_limit integer DEFAULT 20, p_offset integer DEFAULT 0, p_time_controls text[] DEFAULT NULL::text[], p_min_elo integer DEFAULT NULL::integer, p_max_elo integer DEFAULT NULL::integer, p_statuses text[] DEFAULT NULL::text[])
 RETURNS TABLE(id text, created_at timestamp with time zone, name text, search text[], max_avg_elo smallint, date_start timestamp with time zone, date_end timestamp with time zone, time_control text, date_closest_round timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with params as (
    select
      greatest(0, least(coalesce(p_limit, 20), 100)) as limit_count,
      greatest(0, coalesce(p_offset, 0)) as offset_count,
      coalesce(p_time_controls, '{}'::text[]) as time_controls,
      coalesce(p_statuses, '{}'::text[]) as statuses
  ),
  live_settings as (
    select coalesce(s.live_group_broadcast_ids, '{}'::text[]) as live_ids
    from public.settings s
    where s.id = 1
  ),
  window_current as (
    select distinct t.group_broadcast_id as id
    from public.rounds r
    join public.tours t on t.id = r.tour_id
    where t.group_broadcast_id is not null
      and r.starts_at is not null
      and r.starts_at >= now() - interval '1 day'
      and r.starts_at <= now() + interval '3 days'
  ),
  -- A board in play makes its event current whatever its rounds' starts_at
  -- say (idx_games_status_last_move covers status '*').
  live_activity_current as (
    select distinct t.group_broadcast_id as id
    from public.games g
    join public.tours t on t.id = g.tour_id
    where g.status = '*'
      and g.last_move_time >= now() - interval '120 minutes'
      and g.last_move_time <= now() + interval '2 minutes'
      and nullif(btrim(g.last_move), '') is not null
      and not g.is_mirror
      and t.group_broadcast_id is not null
  ),
  fallback_current as (
    select gb.id
    from public.group_broadcasts gb
    where gb.date_start < now()
      and (gb.date_end is null or gb.date_end > now() - interval '3 days')
      and exists (
        select 1
        from public.tours t
        where t.group_broadcast_id = gb.id
      )
      and not exists (
        select 1
        from public.tours t
        join public.rounds r on r.tour_id = t.id
        where t.group_broadcast_id = gb.id
          and r.starts_at is not null
      )
  ),
  current_ids as (
    select id from window_current
    union
    select id from live_activity_current
    union
    select id from fallback_current
  )
  select
    gb.id,
    gb.created_at,
    gb.name,
    gb.search,
    gb.max_avg_elo,
    gb.date_start,
    gb.date_end,
    gb.time_control,
    gb.date_closest_round
  from current_ids ci
  join public.group_broadcasts gb on gb.id = ci.id
  cross join params p
  cross join live_settings ls
  where (
      cardinality(p.time_controls) = 0
      or gb.time_control = any(p.time_controls)
    )
    and (p_min_elo is null or gb.max_avg_elo >= p_min_elo)
    and (p_max_elo is null or gb.max_avg_elo <= p_max_elo)
    and (
      cardinality(p.statuses) = 0
      or ('live' = any(p.statuses) and gb.id = any(ls.live_ids))
      or ('completed' = any(p.statuses) and not gb.id = any(ls.live_ids))
    )
  order by gb.max_avg_elo desc nulls last
  limit (select limit_count from params)
  offset (select offset_count from params);
$function$;
