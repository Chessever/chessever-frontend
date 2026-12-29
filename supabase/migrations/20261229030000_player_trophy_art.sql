-- Trophy artwork that follows the real cups and medals of an event.
--
-- player_trophy_art is the catalog of Lottie files, player_trophy_art_rules
-- says which event titles use which one. A trophy's own art_url still wins.
-- Rules match plain words, never patterns, so no rule can break the shelf.
--
-- Test: supabase/tests/player_trophies_test.sql

create table public.player_trophy_art (
  key text primary key check (key ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  label text not null check (btrim(label) <> ''),
  art_url text not null check (art_url ~* '^https://'),
  -- A still picture of it, for the admin page.
  preview_url text null check (preview_url ~* '^https://'),
  -- What the real award is, when it is not what the place suggests: a winner
  -- who gets a medal, or a third place who gets a small cup.
  kind text null check (kind in ('cup', 'medal')),
  -- 'photo': drawn after pictures of the real award. 'theme': only suits it.
  basis text not null check (basis in ('photo', 'theme')),
  note text null,
  updated_at timestamptz not null default now()
);

create table public.player_trophy_art_rules (
  id bigint generated always as identity primary key,
  art_key text not null references public.player_trophy_art (key) on update cascade on delete cascade,
  title_words text[] not null
    check (cardinality(title_words) > 0 and array_position(title_words, '') is null and array_position(title_words, null) is null),
  not_words text[] not null default '{}',
  section_words text[] not null default '{}',
  place smallint null check (place between 1 and 3),
  year_from integer null,
  year_to integer null,
  priority integer not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);

create index player_trophy_art_rules_art_idx on public.player_trophy_art_rules (art_key);

alter table public.player_trophy_art enable row level security;
alter table public.player_trophy_art_rules enable row level security;
revoke all on table public.player_trophy_art, public.player_trophy_art_rules from public, anon, authenticated;
revoke all on sequence public.player_trophy_art_rules_id_seq from public, anon, authenticated;
grant select, insert, update, delete on table public.player_trophy_art, public.player_trophy_art_rules to service_role;
grant usage, select on sequence public.player_trophy_art_rules_id_seq to service_role;
create policy player_trophy_art_service_role_all on public.player_trophy_art
  for all to service_role using (true) with check (true);
create policy player_trophy_art_rules_service_role_all on public.player_trophy_art_rules
  for all to service_role using (true) with check (true);

-- True when every word is somewhere in the text, whatever the case.
create or replace function public.player_trophy_has_words(p_text text, p_words text[])
returns boolean
language sql
immutable
set search_path to 'public'
as $function$
  select coalesce(bool_and(strpos(lower(coalesce(p_text, '')), lower(w)) > 0), true)
  from unnest(p_words) w;
$function$;

revoke all on function public.player_trophy_has_words(text, text[]) from public, anon, authenticated;
grant execute on function public.player_trophy_has_words(text, text[]) to service_role;

-- As before, plus the artwork and the kind the rules give.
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
          case o.shown_kind when 'cup' then 0 else 1 end,
          case o.tier when 'gold' then 0 when 'silver' then 1 else 2 end,
          o.event_date desc nulls last,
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

-- Public files, written only with server keys: storage has no write policy
-- for this bucket.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('trophy-art', 'trophy-art', true, 262144, array['application/json', 'image/png'])
on conflict (id) do nothing;