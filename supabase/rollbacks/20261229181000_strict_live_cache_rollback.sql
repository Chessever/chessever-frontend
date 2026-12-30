-- Rollback for 20261229181000_strict_live_cache.sql: the definitions live before
-- it (pg_get_functiondef, 2026-12-29 15:46Z; prosrc md5
-- 040a08db8a7c97fcea6d398ffe36c53e and 02d8c15c2eb710b2d2f0f58113c3fb63).
-- CREATE OR REPLACE keeps the owner, grants and comment, and makes both
-- functions SECURITY INVOKER again.
--
-- Run the whole file as one transaction.

CREATE OR REPLACE FUNCTION public.live_between_games_group_broadcast_ids()
 RETURNS TABLE(group_broadcast_id text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
  recent_rounds as materialized (
    select distinct round_id from recent
  ),
  repeated_pairs as materialized (
    select g2.round_id,
      least(lower(btrim(coalesce(g2.player_white, ''))), lower(btrim(coalesce(g2.player_black, '')))) as side_a,
      greatest(lower(btrim(coalesce(g2.player_white, ''))), lower(btrim(coalesce(g2.player_black, '')))) as side_b
    from recent_rounds rr
    join public.games g2 on g2.round_id = rr.round_id
    where not g2.is_mirror
    group by 1, 2, 3
    having count(*) > 1
  ),
  match_play as (
    select distinct rc.tour_id
    from recent rc
    join repeated_pairs p on p.round_id = rc.round_id and p.side_a = rc.side_a and p.side_b = rc.side_b
    where rc.side_a <> '' and rc.side_b <> ''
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

CREATE OR REPLACE FUNCTION public.get_strict_live_group_broadcast_ids(p_live_round_ids text[], p_stale_after_seconds integer DEFAULT 7200)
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

select cron.unschedule(jobid) from cron.job where jobname = 'refresh-strict-live-cache';

drop function live_cache_private.refresh_strict_live_cache();
drop function live_cache_private._compute_strict_live_group_broadcast_ids(text[], integer);
drop function live_cache_private._compute_live_between_games_group_broadcast_ids();
drop function live_cache_private.normalize_ids(text[]);
drop table live_cache_private.strict_live_cache;
drop schema live_cache_private;
