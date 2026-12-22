-- live_between_games_group_broadcast_ids() looked through every game of the
-- round for each recent game, to see whether the same two players meet again
-- there. With 283-board rounds that took 26 s and 1.7M buffers (2026-12-22
-- 16:16Z), so get_strict_live_group_broadcast_ids hit its 3 s limit on almost
-- every call. Each round's repeated pairs are now collected once.
--
-- Same result. Only match_play changes; the rest is the definition live on
-- 2026-12-22 (prosrc md5 21bb8b672da46a81ff987079e5fbd1dc, from 20261222100000).
-- CREATE OR REPLACE keeps the owner and grants.
-- Undo: supabase/rollbacks/20261222181000_live_between_games_repeated_pairs_rollback.sql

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
