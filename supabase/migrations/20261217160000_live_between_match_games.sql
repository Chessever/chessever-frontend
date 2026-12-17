-- An event stays live between the games of a match, and between the rounds
-- of an arena.
--
-- Speed Chess Championship (gb_fqCjSUpE, 2026-12-17 14:40Z, Carlsen-Movahed):
-- a match is many short games back to back. Every time one ended, the data
-- hub took its round out of settings.live_round_ids (no undecided board), so
-- for the minutes until the next game's first move the event was not live.
-- With Live first on, the 2712 event then dropped below a 2072 league that
-- had a board in play, and came back up at the next move. Ordering inside the
-- live block was already by strength (desktop: compareGroupEventsByRating;
-- phone: the server's max_avg_elo order); membership was the bug.
--
-- live_between_games_group_broadcast_ids(): events that are between games,
-- not only while a board is in play:
--   * a game moved or finished in the last 15 minutes in a match-play round
--     (its unordered pair has another game in the same round);
--   * a game moved or finished in the last 15 minutes and the tour has a
--     later round starting within 30 minutes (Titled Tuesday, 3+0 Thursday
--     and other arenas between rounds);
--   * a tours.info.matchSchedule kickoff in the last 30 minutes (a match
--     that started before its first move reached us).
-- A classical round that just ended matches none of these and leaves live
-- exactly as before.
--
-- get_strict_live_group_broadcast_ids (both apps' live ids: LIVE labels, the
-- phone's Live first, the desktop live stream) and
-- get_for_you_group_broadcasts (its 'live' status slice, which is desktop's
-- Live first cohort, and its current list) add those events. Same
-- signatures, columns and grants.
--
-- Rollback: supabase/rollbacks/20261217160000_live_between_match_games_rollback.sql

create or replace function public.live_between_games_group_broadcast_ids()
returns table (group_broadcast_id text)
language sql
stable
set search_path to ''
as $function$
  with recent as materialized (
    select
      g.id,
      g.round_id,
      g.tour_id,
      least(lower(btrim(coalesce(g.player_white, ''))), lower(btrim(coalesce(g.player_black, '')))) as side_a,
      greatest(lower(btrim(coalesce(g.player_white, ''))), lower(btrim(coalesce(g.player_black, '')))) as side_b
    from public.games g
    where g.last_move_time >= now() - interval '15 minutes'
      and g.last_move_time <= now() + interval '2 minutes'
      and g.last_move_time is not null
      and not g.is_mirror
      and nullif(btrim(g.last_move), '') is not null
  ),
  match_play as (
    select rc.tour_id
    from recent rc
    where rc.side_a <> ''
      and rc.side_b <> ''
      and exists (
        select 1
        from public.games g2
        where g2.round_id = rc.round_id
          and g2.id <> rc.id
          and not g2.is_mirror
          and least(lower(btrim(coalesce(g2.player_white, ''))), lower(btrim(coalesce(g2.player_black, '')))) = rc.side_a
          and greatest(lower(btrim(coalesce(g2.player_white, ''))), lower(btrim(coalesce(g2.player_black, '')))) = rc.side_b
      )
  ),
  next_round_soon as (
    select rc.tour_id
    from (select distinct round_id, tour_id from recent) rc
    join public.rounds r on r.id = rc.round_id
    where exists (
      select 1
      from public.rounds r2
      where r2.tour_id = rc.tour_id
        and r2.id <> r.id
        and r2.starts_at is not null
        and r2.starts_at > coalesce(r.starts_at, '-infinity'::timestamptz)
        and r2.starts_at >= now() - interval '15 minutes'
        and r2.starts_at <= now() + interval '30 minutes'
    )
  ),
  kickoff as (
    select t.id as tour_id
    from public.group_broadcasts gb
    join public.tours t on t.group_broadcast_id = gb.id
    where gb.date_start <= now() + interval '1 day'
      and (gb.date_end is null or gb.date_end >= now() - interval '1 day')
      and jsonb_typeof(t.info->'matchSchedule') = 'array'
      and exists (
        select 1
        from jsonb_array_elements(t.info->'matchSchedule') e
        where jsonb_typeof(e) = 'object'
          and public.for_you_schedule_time(e->>'startsAt')
            between now() - interval '30 minutes' and now()
      )
  ),
  tours_between as (
    select tour_id from match_play
    union
    select tour_id from next_round_soon
    union
    select tour_id from kickoff
  )
  select distinct t.group_broadcast_id
  from tours_between tb
  join public.tours t on t.id = tb.tour_id
  where t.group_broadcast_id is not null
    and t.group_broadcast_id <> '';
$function$;

revoke all on function public.live_between_games_group_broadcast_ids() from public, anon;
grant execute on function public.live_between_games_group_broadcast_ids() to authenticated;

create or replace function public.get_strict_live_group_broadcast_ids(p_live_round_ids text[], p_stale_after_seconds integer DEFAULT 7200)
 RETURNS TABLE(group_broadcast_id text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with live_rounds as materialized (
    select
      r.id,
      r.tour_id,
      r.starts_at
    from public.rounds r
    where r.id = any(coalesce(p_live_round_ids, '{}'::text[]))
  ),
  latest_game_activity as materialized (
    select
      g.round_id,
      max(g.last_move_time) as last_move_time
    from public.games g
    join live_rounds lr on lr.id = g.round_id
    where g.last_move_time is not null
    group by g.round_id
  ),
  strict_live as (
    select
      t.group_broadcast_id
    from live_rounds lr
    join public.tours t on t.id = lr.tour_id
    join public.group_broadcasts gb on gb.id = t.group_broadcast_id
    left join latest_game_activity lga on lga.round_id = lr.id
    where t.group_broadcast_id is not null
      and t.group_broadcast_id <> ''
      and now() <= coalesce(lga.last_move_time, lr.starts_at)
        + pg_catalog.make_interval(
            secs => greatest(coalesce(p_stale_after_seconds, 7200), 0)
          )
  ),
  -- Between the games of a match or the rounds of an arena (see
  -- live_between_games_group_broadcast_ids).
  between_games as (
    select bg.group_broadcast_id
    from public.live_between_games_group_broadcast_ids() bg
    join public.group_broadcasts gb on gb.id = bg.group_broadcast_id
  )
  select group_broadcast_id from strict_live
  union
  select group_broadcast_id from between_games
  order by group_broadcast_id;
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
  between_games as materialized (
    select coalesce(array_agg(distinct bg.group_broadcast_id), '{}'::text[]) as ids
    from public.live_between_games_group_broadcast_ids() bg
  ),
  live_settings as (
    -- The hub's live list, plus events between the games of a match or the
    -- rounds of an arena.
    select coalesce(s.live_group_broadcast_ids, '{}'::text[]) || bg.ids as live_ids
    from public.settings s
    cross join between_games bg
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
    select unnest(bg.ids) from between_games bg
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
