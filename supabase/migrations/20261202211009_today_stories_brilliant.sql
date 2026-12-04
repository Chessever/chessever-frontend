-- Reserve only the daily report circles for which the reader has a playable game.
create function public.get_today_stories_v2(
  p_catalog jsonb,
  p_rotation integer,
  p_has_missed_chances boolean,
  p_has_brilliant boolean
) returns jsonb
language sql stable security invoker set search_path = ''
as $$
  with slots as (
    select 6 - coalesce(p_has_missed_chances, false)::int
             - coalesce(p_has_brilliant, false)::int as available
  ), catalog as materialized (
    select c.slug, max(c.updated_at) as updated_at
    from jsonb_to_recordset(case when jsonb_typeof(p_catalog) = 'array' then
      case when jsonb_array_length(p_catalog) <= 1500 then p_catalog else '[]'::jsonb end
      else '[]'::jsonb end) as c(slug text, game_count integer, updated_at timestamptz)
    where length(c.slug) between 1 and 160 and c.game_count > 0
    group by c.slug
  ), available as materialized (
    select distinct on (coalesce('collection:' || p.collection_slug, p.id::text)) p.*
    from public.today_story_publications p
    where p.starts_at <= statement_timestamp() and (p.ends_at is null or p.ends_at > statement_timestamp())
      and (p.superseded_at is null or p.superseded_at > statement_timestamp())
      and (p.mode in ('standalone', 'hide') or exists (
        select from catalog c where c.slug = p.collection_slug
      ))
    order by coalesce('collection:' || p.collection_slug, p.id::text),
      p.priority, p.published_at desc, p.id
  ), editorial as materialized (
    select p.*, row_number() over (order by p.priority, p.published_at desc, p.id) as sequence
    from available p where p.mode <> 'hide'
    order by p.priority, p.published_at desc, p.id
    limit (select available from slots)
  ), automatic as materialized (
    select * from catalog c where not exists (
      select from available p where p.collection_slug = c.slug
    )
  ), room as (
    select ((select available from slots) - count(*))::int as total
    from editorial
  ), recent as materialized (
    select slug, row_number() over (order by updated_at desc, slug) as sequence
    from automatic where updated_at >= statement_timestamp() - interval '7 days'
    order by updated_at desc, slug
    limit (select least(total, 3) from room)
  ), archive_pool as (
    select a.slug, row_number() over (order by a.updated_at desc nulls last, a.slug) - 1 as n,
      count(*) over () as size
    from automatic a where not exists (select from recent r where r.slug = a.slug)
  ), archive_room as (
    select total - (select count(*)::int from recent) as slots from room
  ), archive as (
    select slug, case when size <= slots then n else
      mod(n - mod(greatest(coalesce(p_rotation, 0), 0)::bigint * slots, size) + size, size) end as sequence
    from archive_pool cross join archive_room where slots > 0
    order by sequence
    limit (select slots from archive_room)
  ), entries as (
    select 0 as group_rank, 0::bigint as sequence, jsonb_build_object('kind', 'brilliant') as entry
      where p_has_brilliant
    union all
    select 0, 1, jsonb_build_object('kind', 'missed_chances')
      where p_has_missed_chances
    union all
    select 1, sequence, jsonb_strip_nulls(jsonb_build_object('kind', 'editorial', 'id', id,
      'revision', revision, 'mode', mode, 'collectionSlug', collection_slug,
      'title', story->>'title', 'coverUrl', story->>'coverUrl')) from editorial
    union all
    select 2, sequence, jsonb_build_object('kind', 'collection', 'collectionSlug', slug) from recent
    union all
    select 3, sequence, jsonb_build_object('kind', 'collection', 'collectionSlug', slug) from archive
  )
  select coalesce(jsonb_agg(entry order by group_rank, sequence), '[]'::jsonb) from entries;
$$;

revoke all on function public.get_today_stories_v2(jsonb, integer, boolean, boolean) from public;
grant execute on function public.get_today_stories_v2(jsonb, integer, boolean, boolean) to anon, authenticated, service_role;

-- Installed builds keep their original six-circle ordering.
create or replace function public.get_today_stories_v1(
  p_catalog jsonb, p_rotation integer, p_has_missed_chances boolean
) returns jsonb
language sql stable security invoker set search_path = ''
as $$
  select public.get_today_stories_v2(p_catalog, p_rotation, p_has_missed_chances, false);
$$;

notify pgrst, 'reload schema';
