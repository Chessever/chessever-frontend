-- A multi-day match event stays current around its matches, not only around
-- its rounds' starts_at (Trello #1561).
--
-- chess.com runs the Speed Chess Championship (gb_fqCjSUpE) knockout stage as
-- ONE round per stage that lasts days or weeks: the Quarterfinals round
-- starts_at is 2026-12-16 15:33, its matches ran 12-16 to 12-21, and the
-- Semifinals round starts 2027-02-05. Both readers of "current" test only
-- "some round starts between now - 1 day and now + 3 days", so from 12-17 on
-- SCC was current only while live_between_games_group_broadcast_ids() or a
-- board in play kept it there, and it left Home about 15 minutes after each
-- match (12-21 22:06, after the last game at 21:52).
--
-- Both readers now also count an event as current when:
--   * a tours.info.matchSchedule startsAt falls in the same window
--     (now - 1 day .. now + 3 days), so a scheduled match makes the event
--     current from three days before it to one day after, as a round does;
--   * one of its games moved or finished in the last day, and that move was
--     no later than two days after the event's date_end. The date_end guard
--     keeps out finished events whose games the source touches again days
--     later (troisdorf_open_2026 ended 12-15 and had 24 games rewritten on
--     12-21; chess.com one-day events gb_2b7gb5KL and gb_ffqFO8li, 3-5 days
--     after). Mirror games are ignored, as everywhere else.
-- So SCC stays about a day after its last match and then drops off, like an
-- event a day after its last round. rounds.starts_at is untouched (round
-- order and the selected round depend on it).
--
-- Objects (same columns, signatures, owners and grants; CREATE OR REPLACE
-- keeps the grants and the view's security_invoker):
--   * public.group_broadcasts_current: mobile Events "Current", desktop and
--     chessever.com (catalog-fetch.ts). Last defined by
--     chessever-admin-portal 20261206195000_group_broadcasts_current_indexed.
--   * public.get_for_you_group_broadcasts: Home "Today" on mobile and
--     desktop. Last defined by 20261217160000_live_between_match_games.
--
-- Cost (production, 2026-12-21 22:30Z): the recent-move branch reads about
-- 530 games through idx_games_last_move_time_not_null, 15 ms. The schedule
-- branch is a 3,147-buffer scan of tours (18 ms) until
-- supabase/manual/20261222100001_tours_match_schedule_index_concurrently.sql
-- is built; with it the scan reads only the tours that carry a schedule.
--
-- Applied to production 2026-12-21 23:30Z, after a begin/rollback rehearsal
-- there. Checked right after: no event that was current before left either
-- reader; added gb_fqCjSUpE, 2026_hart_house_holidays_open,
-- torneo_modesto_castell_n_castellanos_in_memoriam_2026 and
-- 2026_marshall_monthly_u2400 (last games ended after their last round's
-- 1-day window); columns, owners, grants and security_invoker unchanged;
-- anon reads both. Back-to-back view timings: about 9 ms before, 14-20 ms after.
--
-- Rollback: supabase/rollbacks/20261222100000_current_events_match_schedule_rollback.sql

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
  -- A scheduled match in the same window (multi-day match rounds).
  select t.group_broadcast_id
  from public.tours t
  where jsonb_typeof(t.info->'matchSchedule') = 'array'
    and exists (
      select 1
      from jsonb_array_elements(t.info->'matchSchedule') e
      where jsonb_typeof(e) = 'object'
        and public.for_you_schedule_time(e->>'startsAt')
          between now() - interval '1 day' and now() + interval '3 days'
    )
  union
  -- A game moved or finished in the last day, before the event's end + 2 days.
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

reset lock_timeout;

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
