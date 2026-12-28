-- Rollback for 20261228220000_current_events_12h_chesscom_6h.
-- Restores the exact live definitions of the current view, the past view and
-- the For You function, then drops the helper. The current view goes first
-- because the other two read it and the new version uses the helper.

set local lock_timeout = '3s';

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
  select t.group_broadcast_id
  from public.tours t
  where jsonb_typeof(t.info->'matchSchedule') = 'array'
    and exists (
      select 1
      from jsonb_array_elements(t.info->'matchSchedule') e(value)
      where jsonb_typeof(e.value) = 'object'
        and public.for_you_schedule_time(e.value->>'startsAt')
          between now() - interval '1 day' and now() + interval '3 days'
    )
  union
  select t.group_broadcast_id
  from (
    select g.tour_id, max(g.last_move_time) as last_move_time
    from public.games g
    where g.last_move_time >= now() - interval '1 day'
      and g.last_move_time <= now() + interval '2 minutes'
      and g.last_move_time is not null
      and not g.is_mirror
    group by g.tour_id
  ) recent
  join public.tours t on t.id = recent.tour_id
  join public.group_broadcasts recent_gb on recent_gb.id = t.group_broadcast_id
  where recent_gb.date_end is null
     or recent.last_move_time <= recent_gb.date_end + interval '2 days'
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
  and (
    (rb.last_round_start < now() - interval '1 day'
     and (rb.next_round_start is null or rb.next_round_start > now() + interval '3 days'))
    or (rb.last_round_start is null and rb.next_round_start is null and gb.date_end < now())
  )
  and not exists (select 1 from public.group_broadcasts_current c where c.id = gb.id);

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
  -- A scheduled match in the same window (multi-day match rounds, see
  -- group_broadcasts_current).
  schedule_current as (
    select t.group_broadcast_id as id
    from public.tours t
    where t.group_broadcast_id is not null
      and jsonb_typeof(t.info->'matchSchedule') = 'array'
      and exists (
        select 1
        from jsonb_array_elements(t.info->'matchSchedule') e
        where jsonb_typeof(e) = 'object'
          and public.for_you_schedule_time(e->>'startsAt')
            between now() - interval '1 day' and now() + interval '3 days'
      )
  ),
  -- A game moved or finished in the last day, before the event's end + 2 days.
  recent_move_current as (
    select t.group_broadcast_id as id
    from (
      select g.tour_id, max(g.last_move_time) as last_move_time
      from public.games g
      where g.last_move_time >= now() - interval '1 day'
        and g.last_move_time <= now() + interval '2 minutes'
        and g.last_move_time is not null
        and not g.is_mirror
      group by g.tour_id
    ) recent
    join public.tours t on t.id = recent.tour_id
    join public.group_broadcasts recent_gb on recent_gb.id = t.group_broadcast_id
    where recent_gb.date_end is null
       or recent.last_move_time <= recent_gb.date_end + interval '2 days'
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
    select id from schedule_current
    union
    select id from recent_move_current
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
  left join public.group_broadcasts_current pins on pins.id = gb.id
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

drop function public.is_chesscom_event(jsonb, text);
