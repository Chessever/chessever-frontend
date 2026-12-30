-- The live event ids are computed once every 5 seconds instead of once per call.
--
-- get_strict_live_group_broadcast_ids() took 810 ms per call during the World
-- Blitz (2026-12-29), 437 ms of it in live_between_games_group_broadcast_ids(),
-- and was the largest query by total time. Its answer is the same for every
-- user, and the apps pass settings.live_round_ids and 7200 seconds.
--
-- live_cache_private.strict_live_cache holds the answers for: the events between
-- games; the current settings.live_round_ids; the last different one (apps that
-- have not received the new settings yet); and no rounds at all. The pg_cron job
-- "refresh-strict-live-cache" renews them every 5 seconds.
--
-- Both public functions keep their signature, columns, order, comment and
-- grants. They compute the answer as before when it is not in the cache: other
-- rounds, another p_stale_after_seconds, an answer older than 20 seconds (the
-- job stopped), or an empty table (UNLOGGED tables are emptied by a crash).
--
-- They become SECURITY DEFINER, because anon and authenticated get no rights on
-- the cache. That exposes nothing new: the tables read (games, rounds, tours,
-- group_broadcasts) have a SELECT policy of "true" for everyone.
--
-- The _compute_* bodies are the definitions live on 2026-12-29, unchanged.
-- _compute_strict_live_* still calls the public between-games function, so a
-- refresh, and a call that misses, reuses the between-games answer.
--
-- Run the whole file as one transaction.
-- Pause (calls then compute live after 20 s): select cron.alter_job(jobid,
--   active := false) from cron.job where jobname = 'refresh-strict-live-cache';
-- Undo: supabase/rollbacks/20261229181000_strict_live_cache_rollback.sql

-- Stop if either function changed since its body was copied below.
do $guard$
begin
  if (select md5(prosrc) from pg_catalog.pg_proc
      where oid = 'public.live_between_games_group_broadcast_ids()'::regprocedure)
        is distinct from '040a08db8a7c97fcea6d398ffe36c53e'
    or (select md5(prosrc) from pg_catalog.pg_proc
      where oid = 'public.get_strict_live_group_broadcast_ids(text[],integer)'::regprocedure)
        is distinct from '02d8c15c2eb710b2d2f0f58113c3fb63'
  then
    raise exception 'strict_live_cache: the live definitions differ from the ones copied here';
  end if;
end;
$guard$;

create schema live_cache_private;
revoke all on schema live_cache_private from public, anon, authenticated, service_role;

create unlogged table live_cache_private.strict_live_cache (
  slot text primary key
    check (slot in ('between_games', 'current', 'previous', 'empty')),
  -- Sorted, without duplicates or nulls. Not used by between_games.
  live_round_ids text[] not null,
  group_broadcast_ids text[] not null,
  refreshed_at timestamptz not null
);
alter table live_cache_private.strict_live_cache enable row level security;
revoke all on table live_cache_private.strict_live_cache
  from public, anon, authenticated, service_role;

create function live_cache_private.normalize_ids(p_ids text[])
returns text[]
language sql
immutable
set search_path to ''
as $function$
  select array(
    select distinct x.id from unnest(p_ids) as x(id) where x.id is not null order by x.id
  );
$function$;

CREATE FUNCTION live_cache_private._compute_live_between_games_group_broadcast_ids()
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

CREATE FUNCTION live_cache_private._compute_strict_live_group_broadcast_ids(p_live_round_ids text[], p_stale_after_seconds integer)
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

create or replace function public.live_between_games_group_broadcast_ids()
returns table (group_broadcast_id text)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_ids text[];
begin
  select c.group_broadcast_ids into v_ids
  from live_cache_private.strict_live_cache c
  where c.slot = 'between_games'
    and c.refreshed_at >= now() - interval '20 seconds';

  if found then
    return query select x.id from unnest(v_ids) with ordinality as x(id, n) order by x.n;
  else
    return query
      select f.group_broadcast_id
      from live_cache_private._compute_live_between_games_group_broadcast_ids() f;
  end if;
end;
$function$;

create or replace function public.get_strict_live_group_broadcast_ids(
  p_live_round_ids text[],
  p_stale_after_seconds integer default 7200
)
returns table (group_broadcast_id text)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_round_ids text[];
  v_ids text[];
begin
  if coalesce(p_stale_after_seconds, 7200) = 7200 then
    v_round_ids := live_cache_private.normalize_ids(p_live_round_ids);

    select c.group_broadcast_ids into v_ids
    from live_cache_private.strict_live_cache c
    where c.slot in ('current', 'previous', 'empty')
      and c.live_round_ids = v_round_ids
      and c.refreshed_at >= now() - interval '20 seconds'
    limit 1;

    if found then
      return query select x.id from unnest(v_ids) with ordinality as x(id, n) order by x.n;
      return;
    end if;
  end if;

  return query
    select f.group_broadcast_id
    from live_cache_private._compute_strict_live_group_broadcast_ids(
      p_live_round_ids, p_stale_after_seconds) f;
end;
$function$;

-- False when another refresh is still running.
create function live_cache_private.refresh_strict_live_cache()
returns boolean
language plpgsql
volatile
set search_path to ''
as $function$
declare
  v_live text[];
  v_current text[];
  v_previous text[];
  v_slot record;
begin
  -- Released when the transaction ends, also after an error.
  if not pg_try_advisory_xact_lock(hashtextextended('live_cache_private.strict_live_cache', 0)) then
    return false;
  end if;

  -- First: the strict answers below read this row.
  insert into live_cache_private.strict_live_cache as c
    (slot, live_round_ids, group_broadcast_ids, refreshed_at)
  values (
    'between_games',
    '{}',
    array(select f.group_broadcast_id
          from live_cache_private._compute_live_between_games_group_broadcast_ids() f),
    now()
  )
  on conflict (slot) do update
    set group_broadcast_ids = excluded.group_broadcast_ids,
        refreshed_at = excluded.refreshed_at;

  select live_cache_private.normalize_ids(s.live_round_ids) into v_live
  from public.settings s where s.id = 1;
  select c.live_round_ids into v_current
  from live_cache_private.strict_live_cache c where c.slot = 'current';
  select c.live_round_ids into v_previous
  from live_cache_private.strict_live_cache c where c.slot = 'previous';

  -- No live rounds is the 'empty' slot, so it does not push a snapshot out.
  if cardinality(v_live) > 0 and v_live is distinct from v_current then
    v_previous := v_current;
    v_current := v_live;
  end if;

  for v_slot in
    select s.slot, s.round_ids
    from (values ('current', v_current), ('previous', v_previous), ('empty', '{}'::text[]))
      as s(slot, round_ids)
    where s.round_ids is not null
  loop
    insert into live_cache_private.strict_live_cache as c
      (slot, live_round_ids, group_broadcast_ids, refreshed_at)
    values (
      v_slot.slot,
      v_slot.round_ids,
      array(select f.group_broadcast_id
            from live_cache_private._compute_strict_live_group_broadcast_ids(
              v_slot.round_ids, 7200) f),
      now()
    )
    on conflict (slot) do update
      set live_round_ids = excluded.live_round_ids,
          group_broadcast_ids = excluded.group_broadcast_ids,
          refreshed_at = excluded.refreshed_at;
  end loop;

  return true;
end;
$function$;

revoke all on all functions in schema live_cache_private
  from public, anon, authenticated, service_role;

select cron.schedule(
  'refresh-strict-live-cache',
  '5 seconds',
  'select live_cache_private.refresh_strict_live_cache()'
);

-- The first callers after this commits already find an answer.
select live_cache_private.refresh_strict_live_cache();
