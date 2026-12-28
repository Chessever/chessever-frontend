-- An event leaves Current 12 hours after it finishes; a chess.com section
-- counts for only 6 hours.
--
-- A tour is a chess.com section when its info website or location is
-- chess.com, or its event's name is a chess.com series (Titled Tuesday,
-- Freestyle Friday, Bullet Brawl, Speed Chess Championship, 3+0 Thursday).
-- The rule is copied from the website's Chess.com tab rule in
-- chessever_web_frontend src/server/event-series.ts (CHESSCOM_HOSTED and
-- CHESSCOM_NAMED). It lives in public.is_chesscom_event so every reader
-- shares one definition.
--
-- Per-section rule: each dated round, scheduled match, recent move and
-- undated fallback is tested on its own. A round, match or move in the last
-- 6 hours keeps the event current for any section; between 6 and 12 hours
-- only a non-chess.com section does. A mixed event stays while any of its
-- sections still qualifies. The 3-day look-ahead, the +2 minute future
-- clamp, the is_mirror filters and the last-move date_end + 2 days guard are
-- unchanged.
--
-- Objects:
--   * public.is_chesscom_event: new helper, immutable and parallel safe, no
--     set search_path so it can be inlined. Every role that reads the views
--     needs EXECUTE on it, because they are security_invoker.
--   * public.group_broadcasts_current: same columns, order and types, with
--     the 12-hour and 6-hour windows.
--   * public.get_for_you_group_broadcasts: reads the current view once in a
--     materialized CTE instead of keeping its own copies of the windows.
--     The live production function differed from the repo copy (it orders by
--     pinned_at) and that live definition was used as the base.
--   * public.group_broadcasts_past: drops its own windows. An event is Past
--     when it has a tour, is not Current, and either a round started or it
--     has no dated round and date_end is in the past. An event whose only
--     rounds are more than 3 days ahead is neither Current nor Past.
--
-- Applied to production 2026-12-28 20:45Z, after a rehearsal there on temporary
-- copies. Replayed hourly over the 12 days before: 53 events left Current
-- 11-12 h after their last game (23-24 h before), 4 chess.com events 5-6 h
-- after. With the old windows put back, both readers matched live row for row.
-- Timings before and after: Current 16 and 20 ms, For You 39 and 26 ms, a Past
-- page 148 and 132 ms.
--
-- Rollback: supabase/rollbacks/20261228220000_current_events_12h_chesscom_6h_rollback.sql

set local lock_timeout = '3s';

create or replace function public.is_chesscom_event(p_info jsonb, p_event_name text)
returns boolean
language sql
immutable
parallel safe
as $function$
  select coalesce(p_info->>'website', '') ~* '^https?://(www\.)?chess\.com(/|$)'
    or coalesce(p_info->>'location', '') ~* '(^|[^a-z0-9.-])chess\.com($|[^a-z0-9.-])'
    or coalesce(p_event_name, '') ~* 'titled tuesday|freestyle friday|bullet brawl|speed chess championship|3\.0 thursday|chess\.com';
$function$;

-- PUBLIC keeps its default EXECUTE: broadcast_api and the read-only roles read
-- these views too, and would otherwise get "permission denied for function".
grant execute on function public.is_chesscom_event(jsonb, text) to anon, authenticated, service_role;

create or replace view public.group_broadcasts_current
with (security_invoker = true) as
select gb.id, gb.created_at, gb.name, gb.search, gb.max_avg_elo,
  gb.date_start, gb.date_end, gb.time_control, gb.date_closest_round,
  (select pin.pinned_at from admin_portal.broadcast_event_pins pin where pin.event_id = gb.id) as pinned_at
from public.group_broadcasts gb
join (
  -- A round in the window; chess.com sections leave after 6 hours.
  select t.group_broadcast_id as id
  from public.rounds r
  join public.tours t on t.id = r.tour_id
  join public.group_broadcasts gb on gb.id = t.group_broadcast_id
  where r.starts_at between now() - interval '12 hours' and now() + interval '3 days'
    and (r.starts_at >= now() - interval '6 hours'
         or not public.is_chesscom_event(t.info, gb.name))
  union
  -- A scheduled match in the same window (multi-day match rounds).
  select t.group_broadcast_id
  from public.tours t
  join public.group_broadcasts gb on gb.id = t.group_broadcast_id
  where jsonb_typeof(t.info->'matchSchedule') = 'array'
    and exists (
      select 1
      from jsonb_array_elements(t.info->'matchSchedule') e
      where jsonb_typeof(e) = 'object'
        and public.for_you_schedule_time(e->>'startsAt')
          between now() - interval '12 hours' and now() + interval '3 days'
        and (public.for_you_schedule_time(e->>'startsAt') >= now() - interval '6 hours'
             or not public.is_chesscom_event(t.info, gb.name))
    )
  union
  -- A game moved or finished in the last 12 hours, before the event's end + 2 days.
  select t.group_broadcast_id
  from (
    select g.tour_id, max(g.last_move_time) as last_move_time
    from public.games g
    where g.last_move_time >= now() - interval '12 hours'
      and g.last_move_time <= now() + interval '2 minutes'
      and g.last_move_time is not null
      and not g.is_mirror
    group by g.tour_id
  ) recent
  join public.tours t on t.id = recent.tour_id
  join public.group_broadcasts recent_gb on recent_gb.id = t.group_broadcast_id
  where (recent_gb.date_end is null
         or recent.last_move_time <= recent_gb.date_end + interval '2 days')
    and (recent.last_move_time >= now() - interval '6 hours'
         or not public.is_chesscom_event(t.info, recent_gb.name))
  union
  -- An undated event stays while any of its tours is not chess.com.
  select undated.id
  from public.group_broadcasts undated
  where undated.date_start < now()
    and (undated.date_end is null
         or (undated.date_end > now() - interval '12 hours'
             and (undated.date_end > now() - interval '6 hours'
                  or exists (
                    select 1
                    from public.tours tr
                    where tr.group_broadcast_id = undated.id
                      and not public.is_chesscom_event(tr.info, undated.name)
                  ))))
    and exists (select 1 from public.tours tr where tr.group_broadcast_id = undated.id)
    and not exists (
      select 1 from public.tours t2
      join public.rounds r2 on r2.tour_id = t2.id
      where t2.group_broadcast_id = undated.id and r2.starts_at is not null
    )
) current_ids on current_ids.id = gb.id;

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
  -- Read the current view once so its windows live in one place.
  current_broadcasts as materialized (
    select c.id, c.pinned_at
    from public.group_broadcasts_current c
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
  current_ids as (
    select id from current_broadcasts
    union
    select id from live_activity_current
    union
    select unnest(bg.ids) from between_games bg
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
  left join current_broadcasts pins on pins.id = gb.id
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
  order by pins.pinned_at desc nulls last, gb.max_avg_elo desc nulls last, gb.id
  limit (select limit_count from params)
  offset (select offset_count from params);
$function$;

create or replace view public.group_broadcasts_past
with (security_invoker = true) as
with round_bounds as (
  select t.group_broadcast_id as gb_id,
    max(r.starts_at) filter (where r.starts_at <= now()) as last_round_start,
    min(r.starts_at) filter (where r.starts_at > now()) as next_round_start
  from public.tours t
  join public.rounds r on r.tour_id = t.id
  group by t.group_broadcast_id
)
select gb.id, gb.created_at, gb.name, gb.search, gb.max_avg_elo,
  gb.date_start, gb.date_end, gb.time_control,
  (select pin.pinned_at from admin_portal.broadcast_event_pins pin where pin.event_id = gb.id) as pinned_at
from public.group_broadcasts gb
left join round_bounds rb on rb.gb_id = gb.id
where exists (select 1 from public.tours tr where tr.group_broadcast_id = gb.id)
  -- No window here: an event outside Current has no round inside Current's.
  and (rb.last_round_start is not null
       or (rb.next_round_start is null and gb.date_end < now()))
  and not exists (select 1 from public.group_broadcasts_current c where c.id = gb.id);
