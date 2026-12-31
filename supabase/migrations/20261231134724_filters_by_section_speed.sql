-- Blitz and Rapid in the app's filters mean how a section was played.
--
-- group_broadcasts.time_control is one word for a whole event: the World Rapid
-- & Blitz is "rapid", its blitz too, so "Blitz" left those games out and
-- "Rapid" listed them. A section says it itself in tours.info.fideTC (fideTc
-- in rows from before 2026). Lichess fills `standard` in there, so only rapid
-- and blitz are a statement. The app asks the same: playedSpeed() in
-- lib/utils/event_time_control.dart.
--
-- Applied to production on December 31, 2026.
--
-- Safe for every app version: signatures and results keep their shape. Not
-- included: report_search_row(), whose rows are stored, so changing it means
-- filling report_search again.

create or replace function public.played_speed(p_info jsonb, p_event text)
returns text
language sql
immutable
set search_path to ''
as $$
  select case
    when stated in ('rapid', 'blitz') then stated
    else p_event
  end
  from (
    select pg_catalog.lower(pg_catalog.btrim(coalesce(
      nullif(pg_catalog.btrim(p_info->>'fideTC'), ''),
      p_info->>'fideTc'
    ))) as stated
  ) s;
$$;

grant execute on function public.played_speed(jsonb, text)
  to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_distinct_dates_for_favorites(fide_ids bigint[], limit_count integer DEFAULT 30, offset_count integer DEFAULT 0, p_status text DEFAULT NULL::text, p_result text DEFAULT NULL::text, p_time_control text DEFAULT NULL::text, p_min_year integer DEFAULT NULL::integer, p_max_year integer DEFAULT NULL::integer, p_min_rating integer DEFAULT NULL::integer, p_max_rating integer DEFAULT NULL::integer, p_eco text DEFAULT NULL::text, p_color text DEFAULT NULL::text)
 RETURNS TABLE(date_start date)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT DISTINCT COALESCE(g.game_day, g.last_move_time::date, g.date_start) AS date_start
  FROM public.games g
  WHERE NOT g.is_mirror
    AND g.player_fide_ids && fide_ids
    AND COALESCE(g.game_day, g.last_move_time::date, g.date_start) IS NOT NULL
    AND COALESCE(g.game_day, g.last_move_time::date, g.date_start) <= CURRENT_DATE
    AND (p_status IS NULL
         OR (p_status = 'live'      AND (g.status IS NULL OR g.status = '*'))
         OR (p_status = 'completed' AND g.status IS NOT NULL AND g.status <> '*'))
    AND (p_result IS NULL
         OR (p_result = '1-0' AND g.status = '1-0')
         OR (p_result = '0-1' AND g.status = '0-1')
         OR (p_result IN ('1/2','1/2-1/2','draw')
             AND g.status IN ('1/2','1/2-1/2','½-½')))
    AND (p_time_control IS NULL
         OR g.tour_slug IN (
              SELECT t.slug
              FROM public.tours t
              JOIN public.group_broadcasts gb ON gb.id = t.group_broadcast_id
              WHERE public.played_speed(t.info, gb.time_control) = p_time_control))
    AND (p_min_year   IS NULL OR EXTRACT(year FROM COALESCE(g.game_day, g.last_move_time::date, g.date_start)) >= p_min_year)
    AND (p_max_year   IS NULL OR EXTRACT(year FROM COALESCE(g.game_day, g.last_move_time::date, g.date_start)) <= p_max_year)
    AND (p_min_rating IS NULL OR g.player_max_rating >= p_min_rating)
    AND (p_max_rating IS NULL OR g.player_max_rating <= p_max_rating)
    AND (p_eco IS NULL OR g.eco ILIKE (p_eco || '%'))
    AND (p_color IS NULL
         OR (p_color = 'white'
             AND (NULLIF(g.players->0->>'fideId',''))::bigint = ANY(fide_ids))
         OR (p_color = 'black'
             AND (NULLIF(g.players->1->>'fideId',''))::bigint = ANY(fide_ids)))
  ORDER BY date_start DESC
  OFFSET offset_count
  LIMIT limit_count;
$function$;

CREATE OR REPLACE FUNCTION public.get_distinct_dates_for_country(country_code text, min_elo integer DEFAULT 0, limit_count integer DEFAULT 30, offset_count integer DEFAULT 0, p_status text DEFAULT NULL::text, p_result text DEFAULT NULL::text, p_time_control text DEFAULT NULL::text, p_min_year integer DEFAULT NULL::integer, p_max_year integer DEFAULT NULL::integer, p_max_rating integer DEFAULT NULL::integer, p_eco text DEFAULT NULL::text, p_color text DEFAULT NULL::text)
 RETURNS TABLE(date_start date)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT DISTINCT COALESCE(g.game_day, g.last_move_time::date, g.date_start) AS date_start
  FROM public.games g
  WHERE NOT g.is_mirror
    AND g.player_feds @> ARRAY[upper(country_code)]
    AND g.player_max_rating >= min_elo
    AND COALESCE(g.game_day, g.last_move_time::date, g.date_start) IS NOT NULL
    AND COALESCE(g.game_day, g.last_move_time::date, g.date_start) <= CURRENT_DATE
    AND (p_status IS NULL
         OR (p_status = 'live'      AND (g.status IS NULL OR g.status = '*'))
         OR (p_status = 'completed' AND g.status IS NOT NULL AND g.status <> '*'))
    AND (p_result IS NULL
         OR (p_result = '1-0' AND g.status = '1-0')
         OR (p_result = '0-1' AND g.status = '0-1')
         OR (p_result IN ('1/2','1/2-1/2','draw')
             AND g.status IN ('1/2','1/2-1/2','½-½')))
    AND (p_time_control IS NULL
         OR g.tour_slug IN (
              SELECT t.slug
              FROM public.tours t
              JOIN public.group_broadcasts gb ON gb.id = t.group_broadcast_id
              WHERE public.played_speed(t.info, gb.time_control) = p_time_control))
    AND (p_min_year   IS NULL OR EXTRACT(year FROM COALESCE(g.game_day, g.last_move_time::date, g.date_start)) >= p_min_year)
    AND (p_max_year   IS NULL OR EXTRACT(year FROM COALESCE(g.game_day, g.last_move_time::date, g.date_start)) <= p_max_year)
    AND (p_max_rating IS NULL OR g.player_max_rating <= p_max_rating)
    AND (p_eco IS NULL OR g.eco ILIKE (p_eco || '%'))
    AND (p_color IS NULL
         OR (p_color = 'white' AND upper(g.players->0->>'fed') = upper(country_code))
         OR (p_color = 'black' AND upper(g.players->1->>'fed') = upper(country_code)))
  ORDER BY date_start DESC
  OFFSET offset_count
  LIMIT limit_count;
$function$;

CREATE OR REPLACE FUNCTION public.get_live_game_ids(p_tour_ids text[] DEFAULT NULL::text[], p_fide_ids bigint[] DEFAULT NULL::bigint[], p_country_code text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_result text DEFAULT NULL::text, p_time_control text DEFAULT NULL::text, p_min_year integer DEFAULT NULL::integer, p_max_year integer DEFAULT NULL::integer, p_min_rating integer DEFAULT NULL::integer, p_max_rating integer DEFAULT NULL::integer, p_eco text DEFAULT NULL::text, p_eco_codes text[] DEFAULT NULL::text[], p_color text DEFAULT NULL::text)
 RETURNS TABLE(id text, tour_id text, round_id text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with live_rounds as materialized (
    select
      r.id,
      r.starts_at
    from public.settings s
    cross join lateral unnest(coalesce(s.live_round_ids, '{}'::text[]))
      as c(round_id)
    join public.rounds r on r.id = c.round_id
    where s.id = 1
      and (p_tour_ids is null or r.tour_id = any(p_tour_ids))
  ),
  fresh_rounds as materialized (
    select lr.id
    from live_rounds lr
    left join lateral (
      select max(g.last_move_time) as last_move_time
      from public.games g
      where g.round_id = lr.id
        and g.last_move_time is not null
    ) activity on true
    where now() <= coalesce(activity.last_move_time, lr.starts_at)
      + pg_catalog.make_interval(secs => 7200)
  )
  select
    g.id,
    g.tour_id,
    g.round_id
  from fresh_rounds f
  join public.games g on g.round_id = f.id
  where not g.is_mirror
    and lower(btrim(coalesce(g.status, '*'))) in ('*', 'ongoing', 'live')
    and (nullif(btrim(g.last_move), '') is not null
         or g.last_move_time is not null)
    and (p_tour_ids is null or g.tour_id = any(p_tour_ids))
    and (p_fide_ids is null or g.player_fide_ids && p_fide_ids)
    and (p_country_code is null
         or g.player_feds @> array[upper(p_country_code)])
    and (p_status is null
         or (p_status = 'live'      and (g.status is null or g.status = '*'))
         or (p_status = 'completed' and g.status is not null and g.status <> '*'))
    and (p_result is null
         or (p_result = '1-0' and g.status = '1-0')
         or (p_result = '0-1' and g.status = '0-1')
         or (p_result in ('1/2','1/2-1/2','draw')
             and g.status in ('1/2','1/2-1/2','½-½')))
    and (p_time_control is null
         or g.tour_slug in (
              select t.slug
              from public.tours t
              join public.group_broadcasts gb on gb.id = t.group_broadcast_id
              where public.played_speed(t.info, gb.time_control) = p_time_control))
    and (p_min_year   is null or extract(year from coalesce(g.game_day, g.last_move_time::date, g.date_start)) >= p_min_year)
    and (p_max_year   is null or extract(year from coalesce(g.game_day, g.last_move_time::date, g.date_start)) <= p_max_year)
    and (p_min_rating is null or g.player_max_rating >= p_min_rating)
    and (p_max_rating is null or g.player_max_rating <= p_max_rating)
    and (p_eco is null or g.eco ilike (p_eco || '%'))
    and (p_eco_codes is null or g.eco = any(p_eco_codes))
    and (p_color is null
         or p_fide_ids is null
         or (p_color = 'white'
             and (nullif(g.players->0->>'fideId',''))::bigint = any(p_fide_ids))
         or (p_color = 'black'
             and (nullif(g.players->1->>'fideId',''))::bigint = any(p_fide_ids)))
    and (p_color is null
         or p_country_code is null
         or (p_color = 'white' and upper(g.players->0->>'fed') = upper(p_country_code))
         or (p_color = 'black' and upper(g.players->1->>'fed') = upper(p_country_code)))
  order by g.round_id, g.board_nr nulls last, g.id;
$function$;

CREATE OR REPLACE FUNCTION public.get_current_smart_event_day(p_before date DEFAULT NULL::date, p_min_rating integer DEFAULT NULL::integer, p_max_rating integer DEFAULT NULL::integer, p_eco_codes text[] DEFAULT NULL::text[], p_time_controls text[] DEFAULT NULL::text[], p_live_only boolean DEFAULT false, p_completed_only boolean DEFAULT false, p_search text DEFAULT NULL::text, p_results text[] DEFAULT NULL::text[], p_min_year integer DEFAULT NULL::integer, p_max_year integer DEFAULT NULL::integer, p_online boolean DEFAULT NULL::boolean)
 RETURNS date
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  predicates text := 'g.game_day is not null
    and g.game_day <= (now() at time zone ''UTC'')::date
    and exists (select 1 from public.rounds r where r.id = g.round_id
      and (r.starts_at is null or r.starts_at <= now()))
    and not g.is_mirror';
  query_text text;
  result_day date;
begin
  -- Build only the selected predicates. EXECUTE prevents a generic prepared
  -- plan for All Games from being reused for a rare ECO+rating+format query.
  -- Every user value is bound through USING, never concatenated into SQL.
  if p_before is not null then
    predicates := predicates || ' and g.game_day < $1';
  end if;
  if p_min_rating is not null then
    predicates := predicates || ' and g.player_max_rating >= $2
      and public.smart_event_average_rating(g.players) >= $2';
  end if;
  if p_max_rating is not null then
    predicates := predicates || ' and public.smart_event_average_rating(g.players) > 0
      and public.smart_event_average_rating(g.players) <= $3';
  end if;
  if coalesce(cardinality(p_time_controls), 0) > 0 then
    predicates := predicates || ' and exists (
      select 1 from public.tours t
      join public.group_broadcasts b on b.id = t.group_broadcast_id
      where t.id = g.tour_id and lower(btrim(public.played_speed(t.info, b.time_control))) = any($5))';
  end if;
  if p_live_only and not p_completed_only then
    predicates := predicates || ' and g.status in (''*'', ''ongoing'', ''live'')
      and g.last_move is not null and g.last_move_time >= now() - interval ''8 hours''
      and g.last_clock_white > 0 and g.last_clock_black > 0';
  elsif p_completed_only and not p_live_only then
    predicates := predicates || ' and g.status is not null
      and g.status not in (''*'', ''ongoing'', ''live'')';
  end if;
  if nullif(btrim(p_search), '') is not null then
    predicates := predicates || ' and (
      g.name ilike ''%'' || $8 || ''%'' or g.player_white ilike ''%'' || $8 || ''%''
      or g.player_black ilike ''%'' || $8 || ''%'' or g.eco ilike ''%'' || $8 || ''%''
      or g.opening_name ilike ''%'' || $8 || ''%'')';
  end if;
  if p_results is not null then
    predicates := predicates || ' and g.status = any($9)';
  end if;
  if p_min_year is not null then
    predicates := predicates || ' and g.game_day >= make_date($10, 1, 1)';
  end if;
  if p_max_year is not null then
    predicates := predicates || ' and g.game_day < make_date($11 + 1, 1, 1)';
  end if;
  if p_online is true then
    predicates := predicates || ' and g.lichess_id is not null';
  elsif p_online is false then
    predicates := predicates || ' and g.lichess_id is null';
  end if;

  if coalesce(cardinality(p_eco_codes), 0) > 1 then
    -- One ordered LIMIT per exact ECO lets an irregular family use the same
    -- index as a single code, without sorting the entire family's history.
    query_text := 'select max(hit.game_day) from unnest($4) code(eco)
      cross join lateral (
        select g.game_day from public.games g
        where g.eco = code.eco and ' || predicates ||
        ' order by g.game_day desc nulls last limit 1
      ) hit';
  else
    if cardinality(p_eco_codes) = 1 then
      predicates := predicates || ' and g.eco = ($4)[1]';
    end if;
    query_text := 'select g.game_day from public.games g where ' || predicates ||
      ' order by g.game_day desc nulls last limit 1';
  end if;
  execute query_text into result_day using
    p_before, p_min_rating, p_max_rating, p_eco_codes, p_time_controls,
    p_live_only, p_completed_only, btrim(p_search), p_results,
    p_min_year, p_max_year, p_online;
  return result_day;
end;
$function$;

CREATE OR REPLACE FUNCTION public.repertoire_newest_day(p_before date DEFAULT NULL::date, p_min_rating integer DEFAULT NULL::integer, p_max_rating integer DEFAULT NULL::integer, p_eco_codes text[] DEFAULT NULL::text[], p_time_controls text[] DEFAULT NULL::text[], p_live_only boolean DEFAULT false, p_completed_only boolean DEFAULT false, p_search text DEFAULT NULL::text, p_results text[] DEFAULT NULL::text[], p_min_year integer DEFAULT NULL::integer, p_max_year integer DEFAULT NULL::integer, p_online boolean DEFAULT NULL::boolean, p_position_keys text[] DEFAULT NULL::text[], p_unindexed_eco_codes text[] DEFAULT NULL::text[])
 RETURNS date
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  predicates text := 'g.game_day is not null
    and g.game_day <= (now() at time zone ''UTC'')::date
    and exists (select 1 from public.rounds r where r.id = g.round_id
      and (r.starts_at is null or r.starts_at <= now()))
    and not g.is_mirror';
  v_today date := (pg_catalog.now() at time zone 'UTC')::date;
  v_codes text[];
  v_hashes bigint[];
  v_unindexed text[];
  -- The newest day that may be returned, and the day every candidate must
  -- be newer than (null: no such day).
  v_hi date;
  v_lo date;
  v_best date;
  v_day date;
  v_days date[];
  v_window integer;
  v_top date;
  v_bottom date;
begin
  -- Build only the selected predicates. EXECUTE prevents a generic prepared
  -- plan for one filter from being reused for another. Every user value is
  -- bound through USING, never concatenated into SQL.
  if p_before is not null then
    predicates := predicates || ' and g.game_day < $1';
  end if;
  if p_min_rating is not null then
    predicates := predicates || ' and g.player_max_rating >= $2
      and public.smart_event_average_rating(g.players) >= $2';
  end if;
  if p_max_rating is not null then
    predicates := predicates || ' and public.smart_event_average_rating(g.players) > 0
      and public.smart_event_average_rating(g.players) <= $3';
  end if;
  if coalesce(cardinality(p_time_controls), 0) > 0 then
    predicates := predicates || ' and exists (
      select 1 from public.tours t
      join public.group_broadcasts b on b.id = t.group_broadcast_id
      where t.id = g.tour_id and lower(btrim(public.played_speed(t.info, b.time_control))) = any($5))';
  end if;
  if p_live_only and not p_completed_only then
    predicates := predicates || ' and g.status in (''*'', ''ongoing'', ''live'')
      and g.last_move is not null and g.last_move_time >= now() - interval ''8 hours''
      and g.last_clock_white > 0 and g.last_clock_black > 0';
  elsif p_completed_only and not p_live_only then
    predicates := predicates || ' and g.status is not null
      and g.status not in (''*'', ''ongoing'', ''live'')';
  end if;
  if nullif(btrim(p_search), '') is not null then
    predicates := predicates || ' and (
      g.name ilike ''%'' || $8 || ''%'' or g.player_white ilike ''%'' || $8 || ''%''
      or g.player_black ilike ''%'' || $8 || ''%'' or g.eco ilike ''%'' || $8 || ''%''
      or g.opening_name ilike ''%'' || $8 || ''%'')';
  end if;
  if p_results is not null then
    predicates := predicates || ' and g.status = any($9)';
  end if;
  if p_min_year is not null then
    predicates := predicates || ' and g.game_day >= make_date($10, 1, 1)';
  end if;
  if p_max_year is not null then
    predicates := predicates || ' and g.game_day < make_date($11 + 1, 1, 1)';
  end if;
  if p_online is true then
    predicates := predicates || ' and g.lichess_id is not null';
  elsif p_online is false then
    predicates := predicates || ' and g.lichess_id is null';
  end if;

  select pg_catalog.array_agg(distinct c)
    into v_codes
  from pg_catalog.unnest(p_eco_codes) c
  where c is not null;
  select pg_catalog.array_agg(distinct public.repertoire_position_key_hash(k))
    into v_hashes
  from pg_catalog.unnest(p_position_keys) k
  where k is not null;
  select pg_catalog.array_agg(distinct c)
    into v_unindexed
  from pg_catalog.unnest(p_unindexed_eco_codes) c
  where c is not null;
  if v_codes is null and v_hashes is null and v_unindexed is null then
    return null;
  end if;

  -- Bounds the predicates above already imply, stated as days so the index
  -- walks start and stop in the right place. They exclude nothing the
  -- predicates would keep.
  v_hi := v_today;
  if p_before is not null then
    v_hi := least(v_hi, p_before - 1);
  end if;
  if p_max_year is not null then
    v_hi := least(v_hi, pg_catalog.make_date(p_max_year + 1, 1, 1) - 1);
  end if;
  if p_min_year is not null then
    v_lo := pg_catalog.make_date(p_min_year, 1, 1) - 1;
  end if;
  if p_live_only and not p_completed_only then
    -- A live game moved in the last eight hours, so its day is today or
    -- yesterday; one more day of room for a day written in another zone.
    v_lo := greatest(
      v_lo,
      ((pg_catalog.now() - interval '8 hours') at time zone 'UTC')::date - 2
    );
  end if;

  -- 1. ECO codes, from the index: each code newest day first.
  if v_codes is not null and (v_lo is null or v_hi > v_lo) then
    execute
      'select max(hit.game_day) from unnest($4) code(eco)
       cross join lateral (
         select g.game_day
         from public.game_position_index i
         join public.games g on g.id = i.game_id
         where i.eco = code.eco
           and i.game_day <= $16
           and ($15::date is null or i.game_day > $15)
           and g.game_day = i.game_day
           and ' || predicates || '
         order by i.game_day desc
         limit 1
       ) hit'
      into v_day
      using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
        p_live_only, p_completed_only, btrim(p_search), p_results,
        p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_hi,
        v_unindexed;
    if v_day is not null then
      v_best := v_day;
      v_lo := greatest(v_lo, v_day);
    end if;
  end if;

  -- 2. Positions: settled rows through the GIN index, rows in play through
  -- their partial index.
  if v_hashes is not null then
    v_top := v_hi;
    v_window := 1;
    v_day := null;
    while v_window <= 27 and (v_lo is null or v_top > v_lo) loop
      v_bottom := v_top - v_window + 1;
      if v_lo is not null then
        v_bottom := greatest(v_bottom, v_lo + 1);
      end if;
      select pg_catalog.array_agg(d::date)
        into v_days
      from pg_catalog.generate_series(
        v_bottom::timestamp, v_top::timestamp, interval '1 day'
      ) d;
      execute
        'select c.game_day
         from (
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.game_day = any($14)
             and i.position_keys operator(pg_catalog.&&) $13
           union all
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.is_live
             and i.game_day = any($14)
             and i.live_keys operator(pg_catalog.&&) $13
           order by 2 desc
           offset 0
         ) c
         where exists (
           select 1 from public.games g
           where g.id = c.game_id
             and g.game_day = c.game_day
             and ' || predicates || '
         )
         order by c.game_day desc
         limit 1'
        into v_day
        using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
          p_live_only, p_completed_only, btrim(p_search), p_results,
          p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_top,
          v_unindexed;
      exit when v_day is not null;
      v_top := v_bottom - 1;
      v_window := v_window * 3;
    end loop;

    if v_day is null and (v_lo is null or v_top > v_lo) then
      -- Not in the last 40 days: from the keys alone. (`+ 0` keeps the day
      -- out of the index condition, where a range would read every day.)
      -- One join over everything older, not a game at a time: a filter that
      -- almost nothing passes (a search with no match) is then applied once
      -- to `games`, not tried on each of a common position's games in turn.
      execute
        'select max(g.game_day)
         from (
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.position_keys operator(pg_catalog.&&) $13
             and i.game_day + 0 <= $16
             and ($15::date is null or i.game_day + 0 > $15)
           union all
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.is_live
             and i.game_day <= $16
             and ($15::date is null or i.game_day > $15)
             and i.live_keys operator(pg_catalog.&&) $13
         ) i
         join public.games g
           on g.id = i.game_id
          and g.game_day = i.game_day
         where ' || predicates
        into v_day
        using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
          p_live_only, p_completed_only, btrim(p_search), p_results,
          p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_top,
          v_unindexed;
    end if;

    if v_day is not null then
      v_best := greatest(v_best, v_day);
      v_lo := greatest(v_lo, v_day);
    end if;
  end if;

  -- 3. ECO codes, for games whose index row has no code or does not exist
  -- yet: games.eco, as get_current_smart_event_day reads it.
  if v_codes is not null and (v_lo is null or v_hi > v_lo) then
    execute
      'select max(hit.game_day) from unnest($4) code(eco)
       cross join lateral (
         select g.game_day from public.games g
         where g.eco = code.eco
           and g.game_day <= $16
           and ($15::date is null or g.game_day > $15)
           and ' || predicates || '
           and not exists (
             select 1 from public.game_position_index i
             where i.game_id = g.id and i.eco is not null
           )
         order by g.game_day desc nulls last
         limit 1
       ) hit'
      into v_day
      using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
        p_live_only, p_completed_only, btrim(p_search), p_results,
        p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_hi,
        v_unindexed;
    if v_day is not null then
      v_best := greatest(v_best, v_day);
      v_lo := greatest(v_lo, v_day);
    end if;
  end if;

  -- 4. Codes of a named line, for games the index cannot answer for (no
  -- row, or a row that is not 'ok'): games.eco, newest day first. Below the
  -- backfill floor no game has a row, so the walk stops at its first game
  -- there; above it, it passes the indexed games of the code once, and
  -- only down to the best day already found.
  if v_unindexed is not null and (v_lo is null or v_hi > v_lo) then
    execute
      'select max(hit.game_day) from unnest($17) code(eco)
       cross join lateral (
         select g.game_day from public.games g
         where g.eco = code.eco
           and g.game_day <= $16
           and ($15::date is null or g.game_day > $15)
           and ' || predicates || '
           and not exists (
             select 1 from public.game_position_index i
             where i.game_id = g.id and i.parse_status = ''ok''
           )
         order by g.game_day desc nulls last
         limit 1
       ) hit'
      into v_day
      using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
        p_live_only, p_completed_only, btrim(p_search), p_results,
        p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_hi,
        v_unindexed;
    v_best := greatest(v_best, v_day);
  end if;

  return v_best;
end;
$function$;
