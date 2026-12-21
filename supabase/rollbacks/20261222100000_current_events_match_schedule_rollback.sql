-- Rollback for 20261222100000_current_events_match_schedule.sql: the
-- definitions live on production before it (pg_get_viewdef and
-- pg_get_functiondef, 2026-12-21 22:30Z; the view matches
-- chessever-admin-portal 20261206195000_group_broadcasts_current_indexed, the
-- function matches 20261217160000_live_between_match_games). Grants are kept
-- by CREATE OR REPLACE. The optional index can stay or go:
--   drop index concurrently if exists public.idx_tours_match_schedule;

set lock_timeout = '3s';

create or replace view public.group_broadcasts_current
with (security_invoker = true) as
select gb.id, gb.created_at, gb.name, gb.search, gb.max_avg_elo,
  gb.date_start, gb.date_end, gb.time_control, gb.date_closest_round,
  (select pin.pinned_at from admin_portal.broadcast_event_pins pin where pin.event_id = gb.id) as pinned_at
from public.group_broadcasts gb
join (
  select t.group_broadcast_id as id
  from public.rounds r
  join public.tours t on t.id = r.tour_id
  where r.starts_at >= now() - interval '1 day'
    and r.starts_at <= now() + interval '3 days'
  union
  select undated.id
  from public.group_broadcasts undated
  where undated.date_start < now()
    and (undated.date_end is null or undated.date_end > now() - interval '3 days')
    and exists (select 1 from public.tours tr where tr.group_broadcast_id = undated.id)
    and not exists (
      select 1 from public.tours t2
      join public.rounds r2 on r2.tour_id = t2.id
      where t2.group_broadcast_id = undated.id and r2.starts_at is not null
    )
) current_ids on current_ids.id = gb.id;

CREATE OR REPLACE FUNCTION public.get_for_you_group_broadcasts(p_limit integer DEFAULT 20, p_offset integer DEFAULT 0, p_time_controls text[] DEFAULT NULL::text[], p_min_elo integer DEFAULT NULL::integer, p_max_elo integer DEFAULT NULL::integer, p_statuses text[] DEFAULT NULL::text[])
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

reset lock_timeout;
