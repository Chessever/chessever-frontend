-- PREPARED, NOT APPLIED (Dec 27, 2026). Needs Berkay's yes; apply outside
-- 10:30Z-17:00Z on World Rapid & Blitz days.
-- Way back: country_dates_walk_undo.sql, the live function of Dec 27.
--
-- get_distinct_dates_for_country read a federation's whole history to return
-- its 30 newest days (India: 82,259 games, 14.5 s; Turkey: 3.4 s). It now
-- steps from one day to the next older one on idx_games_game_day_last_move.
--
-- That only pays where games are played on most days. As soon as fewer than
-- about every second day has one (a small federation, a high rating floor),
-- the old query answers, as it does for every filtered list.
--
-- The walk reads game_day alone. The trigger set_game_day fills it from the
-- last move, the round and the start date: on Dec 27 25 games had none, and
-- none of them had another date either, so both ways return the same days.
-- Same signature and grants: installed apps get it without an update.
--
-- Timed on production, read only, Dec 27, 19:31Z-19:33Z.
-- The walk: India 11 ms, Turkey 43 ms, Norway 50 ms, Serbia 149 ms; Malta
-- hands over after 26-134 ms.
-- Old and new side by side, first run / second run, the same days each time:
--   Iceland              old  114 / 25 ms    new 117 / 54 ms
--   Norway, floor 2600   old 1618 / 70 ms    new 122 / 95 ms
--   Turkey, floor 2600   old 4078 / 93 ms    new 374 / 79 ms
-- Slower only where it walks far and then hands over: Serbia with a floor of
-- 2690 found 24 of 30 days, 565-610 ms on top of the old query (2.0 s cold,
-- 71 ms warm). Accepted.
create or replace function public.get_distinct_dates_for_country(
  country_code text,
  min_elo integer default 0,
  limit_count integer default 30,
  offset_count integer default 0,
  p_status text default null,
  p_result text default null,
  p_time_control text default null,
  p_min_year integer default null,
  p_max_year integer default null,
  p_max_rating integer default null,
  p_eco text default null,
  p_color text default null
)
returns table(date_start date)
language plpgsql
stable
set search_path to 'public', 'pg_temp'
-- One cached plan cannot serve both India and Malta.
set plan_cache_mode to 'force_custom_plan'
as $function$
#variable_conflict use_column
declare
  v_fed text[] := array[upper(country_code)];
  v_before date := current_date + 1;
  v_day date;
  v_days date[] := '{}';
begin
  -- A filter can match nothing for months, so only the plain list walks.
  if p_status is null and p_result is null and p_time_control is null
     and p_min_year is null and p_max_year is null and p_max_rating is null
     and p_eco is null and p_color is null
     and limit_count + offset_count <= 120 then
    while cardinality(v_days) < limit_count + offset_count loop
      select g.game_day into v_day
      from public.games g
      where g.game_day < v_before
        and g.game_day >= current_date - 14 - 2 * cardinality(v_days)
        and not g.is_mirror
        and g.player_feds @> v_fed
        and g.player_max_rating >= min_elo
      order by g.game_day desc nulls last
      limit 1;
      exit when v_day is null;
      v_days := v_days || v_day;
      v_before := v_day;
    end loop;
    if cardinality(v_days) >= limit_count + offset_count then
      return query
        select d.day
        from unnest(v_days) with ordinality as d(day, n)
        where d.n > offset_count
        order by d.n;
      return;
    end if;
  end if;

  return query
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
              WHERE gb.time_control = p_time_control))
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
end;
$function$;
