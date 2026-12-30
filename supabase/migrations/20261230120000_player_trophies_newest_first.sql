-- Order published player trophies newest-first with tier and kind tie-breakers.
--
-- Keeps the exact response shape, artwork rule lookup, 200-row cap, total
-- counts, and grants from 20261229030000_player_trophy_art.sql.
--
-- Test: supabase/tests/player_trophies_test.sql

create or replace function public.player_trophies(p_fide_id bigint)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  with own as (
    select
      t.*,
      a.art_url as rule_art_url,
      case when t.art_url is null then coalesce(a.kind, t.kind) else t.kind end as shown_kind
    from public.player_trophies t
    left join lateral (
      select art.art_url, art.kind
      from public.player_trophy_art_rules r
      join public.player_trophy_art art on art.key = r.art_key
      where r.active
        and (r.place is null or r.place = t.place)
        and (r.year_from is null or extract(year from t.event_date) >= r.year_from)
        and (r.year_to is null or extract(year from t.event_date) <= r.year_to)
        and public.player_trophy_has_words(t.title, r.title_words)
        and public.player_trophy_has_words(t.section, r.section_words)
        and not exists (
          select 1 from unnest(r.not_words) w
          where strpos(lower(t.title || ' ' || coalesce(t.section, '')), lower(w)) > 0
        )
      order by r.priority desc, r.id
      limit 1
    ) a on t.art_url is null
    where t.status = 'published'
      and t.fide_id = p_fide_id
  ),
  rows as (
    select
      o.*,
      row_number() over (
        order by
          o.featured desc,
          o.sort_order desc,
          o.event_date desc nulls last,
          case o.tier when 'gold' then 0 when 'silver' then 1 else 2 end,
          case o.shown_kind when 'cup' then 0 else 1 end,
          o.id
      ) as rn
    from own o
  ),
  limited as (
    select * from rows where rn <= 200
  ),
  counts as (
    select
      count(*) filter (where shown_kind = 'cup')::integer as cups,
      count(*) filter (where tier = 'gold')::integer as gold,
      count(*) filter (where tier = 'silver')::integer as silver,
      count(*) filter (where tier = 'bronze')::integer as bronze
    from rows
  )
  select jsonb_build_object(
    'version', 1,
    'fideId', p_fide_id,
    'counts', jsonb_build_object(
      'cups', coalesce((select cups from counts), 0),
      'gold', coalesce((select gold from counts), 0),
      'silver', coalesce((select silver from counts), 0),
      'bronze', coalesce((select bronze from counts), 0)
    ),
    'trophies', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'id', l.id::text,
            'kind', l.shown_kind,
            'tier', l.tier,
            'place', l.place,
            'title', l.title,
            'section', l.section,
            'eventDate', to_char(l.event_date, 'YYYY-MM-DD'),
            'timeControl', l.time_control,
            'score', l.score,
            'players', l.players,
            'featured', l.featured,
            'artUrl', coalesce(l.art_url, l.rule_art_url),
            'event', jsonb_build_object(
              'broadcastId', l.group_broadcast_id,
              'tourId', l.tour_id,
              'url', l.event_url
            )
          )
          order by l.rn
        )
        from limited l
      ),
      '[]'::jsonb
    )
  );
$function$;

revoke all on function public.player_trophies(bigint) from public;
grant execute on function public.player_trophies(bigint) to anon, authenticated, service_role;
