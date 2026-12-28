-- Trophy Shelf: server-owned cups and medals for player profiles.
--
-- New objects only. No foreign keys point at the hot tours or
-- group_broadcasts tables, no backfill runs here, and the refresh reads the
-- source tables with ordinary SELECTs.
--
-- Test: supabase/tests/player_trophies_test.sql

create table public.player_trophies (
  id uuid primary key default gen_random_uuid(),
  fide_id bigint not null check (fide_id > 0),
  kind text not null check (kind in ('cup', 'medal')),
  tier text not null check (tier in ('gold', 'silver', 'bronze')),
  place smallint null check (place is null or place between 1 and 3),
  title text not null check (length(btrim(title)) > 0),
  section text null,
  event_date date null,
  time_control text null check (time_control is null or time_control in ('standard', 'rapid', 'blitz')),
  score text null,
  players integer null check (players is null or players >= 0),
  group_broadcast_id text null,
  tour_id text null,
  event_url text null check (event_url is null or event_url ~* '^https://'),
  art_url text null check (art_url is null or art_url ~* '^https://'),
  featured boolean not null default false,
  sort_order integer not null default 0,
  status text not null default 'published' check (status in ('published', 'review', 'hidden')),
  review_reason text null,
  source text not null default 'manual' check (source in ('auto', 'manual')),
  source_key text unique null,
  edited boolean not null default false,
  note text null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by text null,
  check (
    nullif(btrim(coalesce(group_broadcast_id, '')), '') is not null
    or nullif(btrim(coalesce(tour_id, '')), '') is not null
    or nullif(btrim(coalesce(event_url, '')), '') is not null
  )
);

create index player_trophies_public_idx
  on public.player_trophies (fide_id)
  where status = 'published';

create index player_trophies_admin_fide_idx
  on public.player_trophies (fide_id, updated_at desc);

create index player_trophies_admin_status_idx
  on public.player_trophies (status, updated_at desc);

create index player_trophies_tour_idx
  on public.player_trophies (tour_id)
  where tour_id is not null;

create table public.player_trophy_changes (
  id bigint generated always as identity primary key,
  trophy_id uuid not null,
  action text not null,
  before jsonb null,
  after jsonb null,
  actor text null,
  at timestamptz not null default now()
);

create index player_trophy_changes_trophy_idx
  on public.player_trophy_changes (trophy_id, at desc, id desc);

create or replace function public.player_trophy_changes_append_only()
returns trigger
language plpgsql
set search_path to 'public'
as $function$
begin
  raise exception 'player_trophy_changes is append-only';
end;
$function$;

create trigger player_trophy_changes_no_update_delete
  before update or delete on public.player_trophy_changes
  for each row execute function public.player_trophy_changes_append_only();

alter table public.player_trophies enable row level security;
alter table public.player_trophy_changes enable row level security;

revoke all on table public.player_trophies from public, anon, authenticated;
revoke all on table public.player_trophy_changes from public, anon, authenticated;
revoke all on sequence public.player_trophy_changes_id_seq from public, anon, authenticated;

grant select, insert, update, delete on table public.player_trophies to service_role;
grant select, insert on table public.player_trophy_changes to service_role;
grant usage, select on sequence public.player_trophy_changes_id_seq to service_role;

create policy player_trophies_service_role_all
  on public.player_trophies
  for all
  to service_role
  using (true)
  with check (true);

create policy player_trophy_changes_service_role_select
  on public.player_trophy_changes
  for select
  to service_role
  using (true);

create policy player_trophy_changes_service_role_insert
  on public.player_trophy_changes
  for insert
  to service_role
  with check (true);

create or replace function public.player_trophy_try_int(p text)
returns integer
language sql
immutable
set search_path to 'public'
as $function$
  select case
    when p is not null and p ~ '^[0-9]{1,9}$' then p::integer
    else null
  end;
$function$;

create or replace function public.player_trophy_try_bigint(p text)
returns bigint
language sql
immutable
set search_path to 'public'
as $function$
  select case
    when p is not null and p ~ '^[0-9]{1,15}$' then p::bigint
    else null
  end;
$function$;

create or replace function public.player_trophy_local_date(p_ts timestamptz, p_tz text)
returns date
language plpgsql
stable
set search_path to 'public'
as $function$
declare
  tz text := nullif(btrim(coalesce(p_tz, '')), '');
begin
  if p_ts is null then
    return null;
  end if;
  if tz is null then
    return (p_ts at time zone 'UTC')::date;
  end if;
  begin
    return (p_ts at time zone tz)::date;
  exception when others then
    return (p_ts at time zone 'UTC')::date;
  end;
end;
$function$;

create or replace function public.player_trophy_name_key(p_name text, p_translit boolean default false)
returns text
language plpgsql
immutable
set search_path to 'public'
as $function$
declare
  v text;
  toks text[];
  tok text;
  i integer;
begin
  if p_name is null or btrim(p_name) = '' then
    return null;
  end if;
  v := lower(p_name);
  v := replace(v, 'ß', 'ss');
  v := replace(v, 'æ', 'ae');
  v := replace(v, 'œ', 'oe');
  v := translate(
    v,
    'àáâãäåāăąçčćďđðèéêëēėęěìíîïīįñńňòóôõöøōőśšşťţùúûüūůűųýÿžźżł',
    'aaaaaaaaacccdddeeeeeeeeiiiiiinnnoooooooosssttuuuuuuuuyyzzzl'
  );
  v := regexp_replace(v, '[^[:alnum:]]+', ' ', 'g');
  toks := array(
    select t.tok
    from regexp_split_to_table(btrim(v), ' ') as t(tok)
    where t.tok <> ''
  );
  if coalesce(array_length(toks, 1), 0) = 0 then
    return null;
  end if;
  if coalesce(p_translit, false) then
    for i in 1..array_length(toks, 1) loop
      tok := toks[i];
      tok := replace(tok, 'ae', 'a');
      tok := replace(tok, 'oe', 'o');
      tok := replace(tok, 'ue', 'u');
      tok := replace(tok, 'tsch', 'c');
      tok := replace(tok, 'sch', 's');
      tok := replace(tok, 'shch', 's');
      tok := replace(tok, 'sh', 's');
      tok := replace(tok, 'ch', 'c');
      tok := replace(tok, 'ph', 'f');
      tok := replace(tok, 'kh', 'h');
      tok := replace(tok, 'gh', 'g');
      tok := replace(tok, 'th', 't');
      tok := replace(tok, 'ts', 'c');
      tok := replace(tok, 'tz', 'c');
      tok := replace(tok, 'dj', 'd');
      tok := replace(tok, 'lj', 'l');
      tok := replace(tok, 'nj', 'n');
      tok := replace(tok, 'y', 'i');
      tok := replace(tok, 'j', 'i');
      tok := replace(tok, 'w', 'v');
      tok := replace(tok, 'q', 'k');
      tok := regexp_replace(tok, '(.)\1+', '\1', 'g');
      toks[i] := tok;
    end loop;
  end if;
  select nullif(string_agg(t.tok, '|' order by t.tok), '')
  into v
  from unnest(toks) as t(tok);
  return v;
end;
$function$;

create or replace function public.player_trophy_names_match(p_tour text, p_fide text)
returns boolean
language plpgsql
immutable
set search_path to 'public'
as $function$
declare
  a text;
  b text;
begin
  if p_tour is null or p_fide is null then
    return false;
  end if;
  a := public.player_trophy_name_key(p_tour, false);
  b := public.player_trophy_name_key(p_fide, false);
  if a is not null and a = b then
    return true;
  end if;
  a := public.player_trophy_name_key(p_tour, true);
  b := public.player_trophy_name_key(p_fide, true);
  return a is not null and a = b;
end;
$function$;

create or replace function public.player_trophy_section_core(p_name text)
returns text
language sql
immutable
set search_path to 'public'
as $function$
  select coalesce(
    (
      select nullif(lower(btrim(string_agg(btrim(t.part), '|' order by t.ord))), '')
      from regexp_split_to_table(coalesce(p_name, ''), '\|') with ordinality as t(part, ord)
      where t.ord > 1
        and btrim(t.part) <> ''
        and btrim(t.part) !~* '^\s*(r|rd|round|rounds|stage|stages|phase|phases|leg|legs|part|parts|day|days|week|weekend)?\s*[0-9]'
    ),
    nullif(lower(btrim(coalesce(p_name, ''))), '')
  );
$function$;

create or replace function public.player_trophies(p_fide_id bigint)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  with rows as (
    select
      t.*,
      row_number() over (
        order by
          t.featured desc,
          t.sort_order desc,
          case t.kind when 'cup' then 0 else 1 end,
          case t.tier when 'gold' then 0 when 'silver' then 1 else 2 end,
          t.event_date desc nulls last,
          t.id
      ) as rn
    from public.player_trophies t
    where t.status = 'published'
      and t.fide_id = p_fide_id
  ),
  limited as (
    select * from rows where rn <= 200
  ),
  counts as (
    select
      count(*) filter (where kind = 'cup')::integer as cups,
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
            'kind', l.kind,
            'tier', l.tier,
            'place', l.place,
            'title', l.title,
            'section', l.section,
            'eventDate', to_char(l.event_date, 'YYYY-MM-DD'),
            'timeControl', l.time_control,
            'score', l.score,
            'players', l.players,
            'featured', l.featured,
            'artUrl', l.art_url,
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

create or replace function public.player_trophy_save(p jsonb, p_actor text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_in jsonb := coalesce(p, '{}'::jsonb);
  v_id uuid;
  v_existing public.player_trophies%rowtype;
  v_new public.player_trophies%rowtype;
  v_found boolean := false;
  v_txt text;
  v_fide_id bigint;
  v_kind text;
  v_tier text;
  v_place smallint;
  v_title text;
  v_section text;
  v_event_date date;
  v_time_control text;
  v_score text;
  v_players integer;
  v_group_broadcast_id text;
  v_tour_id text;
  v_event_url text;
  v_art_url text;
  v_featured boolean;
  v_sort_order integer;
  v_status text;
  v_review_reason text;
  v_source text;
  v_source_key text;
  v_edited boolean;
  v_note text;
begin
  if v_in ? 'id' and nullif(btrim(coalesce(v_in->>'id', '')), '') is not null then
    begin
      v_id := (v_in->>'id')::uuid;
    exception when invalid_text_representation then
      raise exception 'invalid id';
    end;
  else
    v_id := gen_random_uuid();
  end if;

  perform pg_advisory_xact_lock(hashtext(v_id::text));
  if v_in ? 'id' and nullif(btrim(coalesce(v_in->>'id', '')), '') is not null then
    select * into v_existing from public.player_trophies where id = v_id for update;
    v_found := found;
  end if;

  if v_in ? 'fide_id' or v_in ? 'fideId' then
    v_txt := btrim(coalesce(v_in->>'fide_id', v_in->>'fideId', ''));
    if v_txt !~ '^[0-9]{1,15}$' or v_txt::bigint <= 0 then
      raise exception 'invalid fide_id';
    end if;
    v_fide_id := v_txt::bigint;
  elsif v_found then
    v_fide_id := v_existing.fide_id;
  else
    raise exception 'fide_id is required';
  end if;

  if v_in ? 'kind' then
    v_kind := lower(btrim(coalesce(v_in->>'kind', '')));
  elsif v_found then
    v_kind := v_existing.kind;
  else
    raise exception 'kind is required';
  end if;
  if v_kind not in ('cup', 'medal') then
    raise exception 'invalid kind';
  end if;

  if v_in ? 'tier' then
    v_tier := lower(btrim(coalesce(v_in->>'tier', '')));
  elsif v_found then
    v_tier := v_existing.tier;
  else
    raise exception 'tier is required';
  end if;
  if v_tier not in ('gold', 'silver', 'bronze') then
    raise exception 'invalid tier';
  end if;

  if v_in ? 'place' then
    if jsonb_typeof(v_in->'place') = 'null' or nullif(btrim(coalesce(v_in->>'place', '')), '') is null then
      v_place := null;
    else
      v_txt := btrim(v_in->>'place');
      if v_txt !~ '^[0-9]{1,2}$' or v_txt::integer not between 1 and 3 then
        raise exception 'invalid place';
      end if;
      v_place := v_txt::smallint;
    end if;
  elsif v_found then
    v_place := v_existing.place;
  else
    v_place := null;
  end if;

  if v_in ? 'title' then
    v_title := nullif(btrim(coalesce(v_in->>'title', '')), '');
  elsif v_found then
    v_title := v_existing.title;
  else
    v_title := null;
  end if;
  if v_title is null then
    raise exception 'title is required';
  end if;

  if v_in ? 'section' then
    v_section := nullif(btrim(coalesce(v_in->>'section', '')), '');
  elsif v_found then
    v_section := v_existing.section;
  else
    v_section := null;
  end if;

  if v_in ? 'event_date' or v_in ? 'eventDate' then
    v_txt := nullif(btrim(coalesce(v_in->>'event_date', v_in->>'eventDate', '')), '');
    if v_txt is null then
      v_event_date := null;
    elsif v_txt !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
      raise exception 'invalid event_date';
    else
      begin
        v_event_date := v_txt::date;
      exception when others then
        raise exception 'invalid event_date';
      end;
    end if;
  elsif v_found then
    v_event_date := v_existing.event_date;
  else
    v_event_date := null;
  end if;

  if v_in ? 'time_control' or v_in ? 'timeControl' then
    v_txt := nullif(lower(btrim(coalesce(v_in->>'time_control', v_in->>'timeControl', ''))), '');
    if v_txt is not null and v_txt not in ('standard', 'rapid', 'blitz') then
      raise exception 'invalid time_control';
    end if;
    v_time_control := v_txt;
  elsif v_found then
    v_time_control := v_existing.time_control;
  else
    v_time_control := null;
  end if;

  if v_in ? 'score' then
    v_score := nullif(btrim(coalesce(v_in->>'score', '')), '');
  elsif v_found then
    v_score := v_existing.score;
  else
    v_score := null;
  end if;

  if v_in ? 'players' then
    if jsonb_typeof(v_in->'players') = 'null' or nullif(btrim(coalesce(v_in->>'players', '')), '') is null then
      v_players := null;
    else
      v_txt := btrim(v_in->>'players');
      if v_txt !~ '^[0-9]{1,9}$' then
        raise exception 'invalid players';
      end if;
      v_players := v_txt::integer;
    end if;
  elsif v_found then
    v_players := v_existing.players;
  else
    v_players := null;
  end if;

  if v_in ? 'group_broadcast_id' or v_in ? 'groupBroadcastId' then
    v_group_broadcast_id := nullif(btrim(coalesce(v_in->>'group_broadcast_id', v_in->>'groupBroadcastId', '')), '');
  elsif v_found then
    v_group_broadcast_id := v_existing.group_broadcast_id;
  else
    v_group_broadcast_id := null;
  end if;

  if v_in ? 'tour_id' or v_in ? 'tourId' then
    v_tour_id := nullif(btrim(coalesce(v_in->>'tour_id', v_in->>'tourId', '')), '');
  elsif v_found then
    v_tour_id := v_existing.tour_id;
  else
    v_tour_id := null;
  end if;

  if v_in ? 'event_url' or v_in ? 'eventUrl' then
    v_event_url := nullif(btrim(coalesce(v_in->>'event_url', v_in->>'eventUrl', '')), '');
  elsif v_found then
    v_event_url := v_existing.event_url;
  else
    v_event_url := null;
  end if;
  if v_event_url is not null and v_event_url !~* '^https://' then
    raise exception 'event_url must be https';
  end if;

  if v_in ? 'art_url' or v_in ? 'artUrl' then
    v_art_url := nullif(btrim(coalesce(v_in->>'art_url', v_in->>'artUrl', '')), '');
  elsif v_found then
    v_art_url := v_existing.art_url;
  else
    v_art_url := null;
  end if;
  if v_art_url is not null and v_art_url !~* '^https://' then
    raise exception 'art_url must be https';
  end if;

  if v_group_broadcast_id is null and v_tour_id is null and v_event_url is null then
    raise exception 'an event reference is required';
  end if;
  if v_group_broadcast_id is not null
     and not exists (select 1 from public.group_broadcasts where id = v_group_broadcast_id) then
    raise exception 'group_broadcast not found: %', v_group_broadcast_id;
  end if;
  if v_tour_id is not null
     and not exists (select 1 from public.tours where id = v_tour_id) then
    raise exception 'tour not found: %', v_tour_id;
  end if;

  if v_in ? 'featured' then
    if jsonb_typeof(v_in->'featured') = 'null' then
      v_featured := false;
    else
      v_txt := lower(btrim(coalesce(v_in->>'featured', '')));
      if v_txt in ('true', 't', '1') then
        v_featured := true;
      elsif v_txt in ('false', 'f', '0') then
        v_featured := false;
      else
        raise exception 'invalid featured';
      end if;
    end if;
  elsif v_found then
    v_featured := v_existing.featured;
  else
    v_featured := false;
  end if;

  if v_in ? 'sort_order' or v_in ? 'sortOrder' then
    v_txt := nullif(btrim(coalesce(v_in->>'sort_order', v_in->>'sortOrder', '')), '');
    if v_txt is null then
      v_sort_order := 0;
    elsif v_txt !~ '^-?[0-9]{1,9}$' then
      raise exception 'invalid sort_order';
    else
      v_sort_order := v_txt::integer;
    end if;
  elsif v_found then
    v_sort_order := v_existing.sort_order;
  else
    v_sort_order := 0;
  end if;

  if v_in ? 'status' then
    v_status := lower(btrim(coalesce(v_in->>'status', '')));
  elsif v_found then
    v_status := v_existing.status;
  else
    v_status := 'published';
  end if;
  if v_status not in ('published', 'review', 'hidden') then
    raise exception 'invalid status';
  end if;

  if v_status = 'review' then
    if v_in ? 'review_reason' or v_in ? 'reviewReason' then
      v_review_reason := nullif(btrim(coalesce(v_in->>'review_reason', v_in->>'reviewReason', '')), '');
    elsif v_found then
      v_review_reason := v_existing.review_reason;
    else
      v_review_reason := null;
    end if;
    if v_review_reason is null then
      v_review_reason := 'manual review';
    end if;
  else
    v_review_reason := null;
  end if;

  if v_in ? 'source' then
    v_source := lower(btrim(coalesce(v_in->>'source', '')));
  elsif v_found then
    v_source := v_existing.source;
  else
    v_source := 'manual';
  end if;
  if v_source not in ('auto', 'manual') then
    raise exception 'invalid source';
  end if;

  if v_found and v_existing.source = 'auto' then
    v_source_key := v_existing.source_key;
  elsif v_in ? 'source_key' or v_in ? 'sourceKey' then
    v_source_key := nullif(btrim(coalesce(v_in->>'source_key', v_in->>'sourceKey', '')), '');
  elsif v_found then
    v_source_key := v_existing.source_key;
  else
    v_source_key := null;
  end if;
  if v_source = 'auto' and v_source_key is null then
    raise exception 'source_key is required for auto rows';
  end if;

  if v_found then
    if v_existing.source = 'auto' or v_source = 'auto' then
      v_edited := true;
    else
      v_edited := v_existing.edited;
    end if;
  else
    v_edited := (v_source = 'auto');
  end if;

  if v_in ? 'note' then
    v_note := nullif(btrim(coalesce(v_in->>'note', '')), '');
  elsif v_found then
    v_note := v_existing.note;
  else
    v_note := null;
  end if;

  if v_found then
    update public.player_trophies
    set
      fide_id = v_fide_id,
      kind = v_kind,
      tier = v_tier,
      place = v_place,
      title = v_title,
      section = v_section,
      event_date = v_event_date,
      time_control = v_time_control,
      score = v_score,
      players = v_players,
      group_broadcast_id = v_group_broadcast_id,
      tour_id = v_tour_id,
      event_url = v_event_url,
      art_url = v_art_url,
      featured = v_featured,
      sort_order = v_sort_order,
      status = v_status,
      review_reason = v_review_reason,
      source = v_source,
      source_key = v_source_key,
      edited = v_edited,
      note = v_note,
      updated_at = now(),
      updated_by = p_actor
    where id = v_id
    returning * into v_new;

    insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
    values (v_id, 'update', to_jsonb(v_existing), to_jsonb(v_new), p_actor);
  else
    insert into public.player_trophies (
      id, fide_id, kind, tier, place, title, section, event_date, time_control,
      score, players, group_broadcast_id, tour_id, event_url, art_url,
      featured, sort_order, status, review_reason, source, source_key, edited,
      note, created_at, updated_at, updated_by
    ) values (
      v_id, v_fide_id, v_kind, v_tier, v_place, v_title, v_section, v_event_date, v_time_control,
      v_score, v_players, v_group_broadcast_id, v_tour_id, v_event_url, v_art_url,
      v_featured, v_sort_order, v_status, v_review_reason, v_source, v_source_key, v_edited,
      v_note, now(), now(), p_actor
    )
    returning * into v_new;

    insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
    values (v_id, 'insert', null, to_jsonb(v_new), p_actor);
  end if;

  return to_jsonb(v_new);
end;
$function$;

create or replace function public.player_trophy_set_status(p_id uuid, p_status text, p_actor text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_old public.player_trophies%rowtype;
  v_new public.player_trophies%rowtype;
begin
  if p_id is null then
    raise exception 'id is required';
  end if;
  if p_status is null or p_status not in ('published', 'review', 'hidden') then
    raise exception 'invalid status';
  end if;
  select * into v_old from public.player_trophies where id = p_id for update;
  if not found then
    raise exception 'trophy not found: %', p_id;
  end if;
  update public.player_trophies
  set
    status = p_status,
    review_reason = case when p_status = 'review' then coalesce(review_reason, 'manual review') else null end,
    edited = case when source = 'auto' then true else edited end,
    updated_at = now(),
    updated_by = p_actor
  where id = p_id
  returning * into v_new;
  insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
  values (p_id, 'status', to_jsonb(v_old), to_jsonb(v_new), p_actor);
  return to_jsonb(v_new);
end;
$function$;

create or replace function public.player_trophy_delete(p_id uuid, p_actor text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_old public.player_trophies%rowtype;
  v_new public.player_trophies%rowtype;
begin
  if p_id is null then
    raise exception 'id is required';
  end if;
  select * into v_old from public.player_trophies where id = p_id for update;
  if not found then
    raise exception 'trophy not found: %', p_id;
  end if;
  if v_old.source = 'manual' then
    delete from public.player_trophies where id = p_id;
    insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
    values (p_id, 'delete', to_jsonb(v_old), null, p_actor);
    return jsonb_build_object('id', p_id, 'deleted', true, 'status', 'deleted');
  end if;
  update public.player_trophies
  set
    status = 'hidden',
    review_reason = null,
    edited = true,
    updated_at = now(),
    updated_by = p_actor
  where id = p_id
  returning * into v_new;
  insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
  values (p_id, 'hide', to_jsonb(v_old), to_jsonb(v_new), p_actor);
  return jsonb_build_object('id', p_id, 'deleted', false, 'status', 'hidden', 'edited', true);
end;
$function$;

create or replace function public.player_trophies_admin_list(
  p_query text default null,
  p_fide_id bigint default null,
  p_status text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_q text := nullif(btrim(coalesce(p_query, '')), '');
  v_pattern text;
  v_limit integer := greatest(1, least(coalesce(p_limit, 50), 200));
  v_offset integer := greatest(0, coalesce(p_offset, 0));
  v_status text := nullif(btrim(coalesce(p_status, '')), '');
  v_total bigint;
  v_items jsonb;
begin
  if v_q is not null then
    v_pattern := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  end if;
  with filtered as (
    select
      t.*,
      cp.name as player_name,
      coalesce(gb.name, tr.name, t.title) as event_name
    from public.player_trophies t
    left join public.chess_players cp on cp.fideid = t.fide_id
    left join public.group_broadcasts gb on gb.id = t.group_broadcast_id
    left join public.tours tr on tr.id = t.tour_id
    where (p_fide_id is null or t.fide_id = p_fide_id)
      and (v_status is null or t.status = v_status)
      and (
        v_pattern is null
        or t.title ilike v_pattern
        or coalesce(t.section, '') ilike v_pattern
        or coalesce(cp.name, '') ilike v_pattern
        or coalesce(gb.name, '') ilike v_pattern
        or coalesce(tr.name, '') ilike v_pattern
        or coalesce(t.tour_id, '') ilike v_pattern
        or coalesce(t.group_broadcast_id, '') ilike v_pattern
        or coalesce(t.note, '') ilike v_pattern
      )
  ),
  page as (
    select *
    from filtered
    order by updated_at desc, id
    limit v_limit offset v_offset
  )
  select
    (select count(*) from filtered),
    coalesce(
      (
        select jsonb_agg(
          (to_jsonb(pg) - 'player_name' - 'event_name')
          || jsonb_build_object('playerName', pg.player_name, 'eventName', pg.event_name)
          order by pg.updated_at desc, pg.id
        )
        from page pg
      ),
      '[]'::jsonb
    )
  into v_total, v_items;

  return jsonb_build_object('total', v_total, 'items', v_items);
end;
$function$;

create or replace function public.player_trophies_refresh(p_since date, p_apply boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_since date := coalesce(p_since, current_date - 30);
  v_apply boolean := coalesce(p_apply, false);
  v_tour_ids text[];
  v_keys text[] := '{}'::text[];
  v_no_fide_id integer := 0;
  v_candidates integer := 0;
  v_published integer := 0;
  v_review integer := 0;
  v_reasons jsonb := '{}'::jsonb;
  v_inserted integer := 0;
  v_updated integer := 0;
  v_unchanged integer := 0;
  v_skip_edited integer := 0;
  v_demoted integer := 0;
  c record;
  old_row public.player_trophies%rowtype;
  new_row public.player_trophies%rowtype;
  v_reason_count integer;
begin
  if v_apply then
    perform pg_advisory_xact_lock(hashtext('player_trophies_refresh'));
  end if;

  select coalesce(array_agg(t.id), '{}'::text[])
  into v_tour_ids
  from public.tours t
  where t.info->>'standingsSource' in ('chess-results', 'info64')
    and coalesce(t.is_mirror, false) = false
    and (select max(d) from unnest(t.dates) d) >= (v_since::timestamp at time zone 'UTC')
    and (select max(d) from unnest(t.dates) d) < ((current_date - 2)::timestamp at time zone 'UTC');

  for c in
    with src as (
      select
        t.id as tour_id,
        t.name as tour_name,
        t.info,
        t.players as players_raw,
        t.group_broadcast_id,
        gb.name as group_name,
        -- Some tours are named only by section ("Men", "Grupo A"); the event's
        -- name is then on the group. Any other tour name is kept, because a
        -- group can hold unrelated events.
        (
          nullif(btrim(gb.name), '') is not null
          and length(btrim(t.name)) <= 24
          and btrim(t.name) ~* '^(men|women|open|masters?|challengers?|boys|girls|juniors?|seniors?|veterans?|fase final|(group|grupo|gruppe|groupe|section|category|categoría|categoria)\s+\S{1,3}(\s.*)?)$'
        ) as bare_section,
        (select max(d) from unnest(t.dates) d) as max_ts,
        public.player_trophy_local_date((select max(d) from unnest(t.dates) d), t.info->>'timeZone') as last_date,
        coalesce(nullif(btrim(t.info->>'fideTC'), ''), nullif(btrim(t.info->>'fideTc'), '')) as tc_raw,
        coalesce(nullif(btrim(t.info->>'format'), ''), '') as fmt
      from public.tours t
      left join public.group_broadcasts gb on gb.id = t.group_broadcast_id
      where t.id = any(v_tour_ids)
    ),
    derived as materialized (
      select
        s.*,
        coalesce(
          case when s.bare_section then btrim(s.group_name) end,
          nullif(case when position('|' in coalesce(s.tour_name, '')) > 0
            then btrim(split_part(s.tour_name, '|', 1))
            else btrim(coalesce(s.tour_name, ''))
          end, ''),
          'Tournament ' || s.tour_id
        ) as title,
        case when s.bare_section then btrim(s.tour_name)
          when position('|' in coalesce(s.tour_name, '')) > 0
          then nullif(btrim(substr(s.tour_name, position('|' in s.tour_name) + 1)), '')
          else nullif(btrim(s.info->>'section'), '')
        end as section,
        case when jsonb_typeof(s.players_raw) = 'array' then s.players_raw else '[]'::jsonb end as players,
        case lower(coalesce(s.tc_raw, ''))
          when 'standard' then 'standard'
          when 'rapid' then 'rapid'
          when 'blitz' then 'blitz'
          else null
        end as time_control,
        public.player_trophy_section_core(s.tour_name) as section_core
      from src s
    ),
    stats as materialized (
      select
        d.*,
        jsonb_array_length(d.players) as player_count,
        coalesce(ps.rank1_count, 0) as rank1_count,
        coalesce(ps.rank2_count, 0) as rank2_count,
        coalesce(ps.rank3_count, 0) as rank3_count,
        ps.max_played,
        coalesce(ps.has_player_team, false) as has_player_team,
        (
          (d.info ? 'officialTeamStandings' and jsonb_typeof(d.info->'officialTeamStandings') <> 'null')
          or (d.info ? 'teamTable' and d.info->'teamTable' not in ('null'::jsonb, 'false'::jsonb))
        ) as has_team_table
      from derived d
      cross join lateral (
        select
          count(*) filter (where public.player_trophy_try_int(e->>'rank') = 1) as rank1_count,
          count(*) filter (where public.player_trophy_try_int(e->>'rank') = 2) as rank2_count,
          count(*) filter (where public.player_trophy_try_int(e->>'rank') = 3) as rank3_count,
          max(public.player_trophy_try_int(e->>'played')) as max_played,
          bool_or(nullif(btrim(coalesce(e->>'team', '')), '') is not null) as has_player_team
        from jsonb_array_elements(d.players) e
      ) ps
    ),
    flags as materialized (
      select
        st.*,
        (coalesce(st.tour_name, '') || ' ' || coalesce(st.section, '') || ' ' || st.fmt)
          ~* '\m(knock[- ]?outs?|play[- ]?offs?|playoffs?|eliminations?|eliminatoires?|eliminatorias?|semifinals?|semi[- ]?finals?|quarter[- ]?finals?|quarterfinals?|final four|final[a-z]*|finał[[:alpha:]]*|финал[[:alpha:]]*|фінал[[:alpha:]]*|halbfinale[a-z]*|semifinale[a-z]*|terafinal|stages?|preliminary|preliminaries|qualifiers?|qualification|group phase|matches?|ko)\M' as is_knockout,
        (
          st.has_player_team
          or st.has_team_table
          or (coalesce(st.tour_name, '') || ' ' || coalesce(st.section, '') || ' ' || st.fmt)
             ~* '(team|equipe|équipe|equipos?|mannschaft|команд)'
        ) as is_team,
        (
          st.group_broadcast_id is not null
          and exists (
            select 1
            from public.tours sib
            where sib.group_broadcast_id = st.group_broadcast_id
              and sib.id <> st.tour_id
              and coalesce(sib.is_mirror, false) = false
              and (select max(d) from unnest(sib.dates) d) > st.max_ts
              and (
                (st.section_core <> '' and public.player_trophy_section_core(sib.name) = st.section_core)
                or (
                  st.bare_section
                  and position('|' in coalesce(sib.name, '')) = 0
                  and coalesce(sib.name, '') ~* '\m(play[- ]?offs?|play[- ]?in|finals?|final[a-z]*|finał[[:alpha:]]*|финал[[:alpha:]]*|фінал[[:alpha:]]*|halbfinale[a-z]*|semifinale[a-z]*|semifinals?|semi[- ]?finals?|quarter[- ]?finals?|quarterfinals?|terafinal|stages?|phase|tie[- ]?break|barrage|armageddon)\M'
                )
                or (
                  lower(btrim(coalesce(split_part(sib.name, '|', 1), ''))) = lower(btrim(coalesce(st.title, '')))
                  and coalesce(sib.name, '') ~* '\m(play[- ]?offs?|play[- ]?in|finals?|final[a-z]*|finał[[:alpha:]]*|финал[[:alpha:]]*|фінал[[:alpha:]]*|halbfinale[a-z]*|semifinale[a-z]*|semifinals?|semi[- ]?finals?|quarter[- ]?finals?|quarterfinals?|terafinal|stages?|phase|tie[- ]?break|barrage|armageddon)\M'
                )
              )
          )
        ) as has_later_phase
      from stats st
    ),
    ranked as (
      select
        f.*,
        e.ord,
        e.p,
        public.player_trophy_try_int(e.p->>'rank') as rank,
        public.player_trophy_try_bigint(e.p->>'fideId') as fide_id,
        public.player_trophy_try_int(e.p->>'played') as played,
        nullif(btrim(coalesce(e.p->>'name', '')), '') as player_name,
        nullif(btrim(coalesce(e.p->>'score', '')), '') as score_text
      from flags f
      cross join lateral jsonb_array_elements(f.players) with ordinality as e(p, ord)
      where public.player_trophy_try_int(e.p->>'rank') in (1, 2, 3)
    ),
    resolved as (
      select
        r.*,
        cp.name as db_name,
        case
          when r.fide_id is null or r.fide_id <= 0 then null
          when r.is_knockout then 'knockout or playoff'
          when r.is_team then 'team event'
          when r.player_count < 8 then 'fewer than 8 players'
          when r.rank1_count <> 1 or r.rank2_count <> 1 or r.rank3_count <> 1 then 'ranks 1-3 not unique'
          when r.played is null or r.played < 5 then 'fewer than 5 games'
          when r.max_played is not null and r.max_played > 0 and r.played * 10 < r.max_played * 7 then 'low share of games'
          when cp.name is null then 'FIDE ID not in chess_players'
          when not public.player_trophy_names_match(r.player_name, cp.name) then 'player name mismatch'
          when r.has_later_phase then 'later phase in same group'
          else null
        end as review_reason,
        case when r.fide_id is not null and r.fide_id > 0
          then 'tour:' || r.tour_id || ':' || r.fide_id::text
          else null
        end as source_key,
        case r.rank when 1 then 'cup' else 'medal' end as kind,
        case r.rank when 1 then 'gold' when 2 then 'silver' else 'bronze' end as tier,
        r.rank::smallint as place,
        case
          when r.score_text is not null and r.played is not null then r.score_text || '/' || r.played::text
          else r.score_text
        end as score
      from ranked r
      left join public.chess_players cp
        on cp.fideid = case when r.fide_id > 0 then r.fide_id end
    ),
    dedup as (
      select
        rv.*,
        row_number() over (
          partition by rv.tour_id, rv.fide_id
          order by rv.rank, rv.ord
        ) as rn
      from resolved rv
    )
    select * from dedup
    where fide_id is null or fide_id <= 0 or rn = 1
  loop
    if c.fide_id is null or c.fide_id <= 0 then
      v_no_fide_id := v_no_fide_id + 1;
      continue;
    end if;

    v_candidates := v_candidates + 1;
    v_keys := array_append(v_keys, c.source_key);

    if c.review_reason is null then
      v_published := v_published + 1;
    else
      v_review := v_review + 1;
      v_reason_count := coalesce((v_reasons->>c.review_reason)::integer, 0) + 1;
      v_reasons := jsonb_set(v_reasons, array[c.review_reason], to_jsonb(v_reason_count), true);
    end if;

    if v_apply then
      select * into old_row from public.player_trophies where source_key = c.source_key for update;
    else
      select * into old_row from public.player_trophies where source_key = c.source_key;
    end if;

    if old_row.id is not null then
      if old_row.edited or old_row.source <> 'auto' then
        v_skip_edited := v_skip_edited + 1;
        continue;
      end if;
      if (
        old_row.fide_id, old_row.kind, old_row.tier, old_row.place, old_row.title,
        old_row.section, old_row.event_date, old_row.time_control, old_row.score,
        old_row.players, old_row.group_broadcast_id, old_row.tour_id, old_row.event_url,
        old_row.art_url, old_row.featured, old_row.sort_order, old_row.status,
        old_row.review_reason, old_row.source, old_row.source_key, old_row.edited, old_row.note
      ) is distinct from (
        c.fide_id, c.kind, c.tier, c.place, c.title,
        c.section, c.last_date, c.time_control, c.score,
        c.player_count, c.group_broadcast_id, c.tour_id, null::text,
        null::text, false, 0, case when c.review_reason is null then 'published' else 'review' end,
        c.review_reason, 'auto', c.source_key, false, null::text
      ) then
        if v_apply then
          update public.player_trophies
          set
            fide_id = c.fide_id,
            kind = c.kind,
            tier = c.tier,
            place = c.place,
            title = c.title,
            section = c.section,
            event_date = c.last_date,
            time_control = c.time_control,
            score = c.score,
            players = c.player_count,
            group_broadcast_id = c.group_broadcast_id,
            tour_id = c.tour_id,
            event_url = null,
            art_url = null,
            featured = false,
            sort_order = 0,
            status = case when c.review_reason is null then 'published' else 'review' end,
            review_reason = c.review_reason,
            source = 'auto',
            source_key = c.source_key,
            edited = false,
            note = null,
            updated_at = now(),
            updated_by = 'refresh'
          where id = old_row.id
          returning * into new_row;
          insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
          values (old_row.id, 'update', to_jsonb(old_row), to_jsonb(new_row), 'refresh');
        end if;
        v_updated := v_updated + 1;
      else
        v_unchanged := v_unchanged + 1;
      end if;
    else
      if v_apply then
        insert into public.player_trophies (
          fide_id, kind, tier, place, title, section, event_date, time_control,
          score, players, group_broadcast_id, tour_id, event_url, art_url,
          featured, sort_order, status, review_reason, source, source_key, edited,
          note, created_at, updated_at, updated_by
        ) values (
          c.fide_id, c.kind, c.tier, c.place, c.title, c.section, c.last_date, c.time_control,
          c.score, c.player_count, c.group_broadcast_id, c.tour_id, null, null,
          false, 0, case when c.review_reason is null then 'published' else 'review' end,
          c.review_reason, 'auto', c.source_key, false,
          null, now(), now(), 'refresh'
        )
        returning * into new_row;
        insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
        values (new_row.id, 'insert', null, to_jsonb(new_row), 'refresh');
      end if;
      v_inserted := v_inserted + 1;
    end if;
  end loop;

  for old_row in
    select pt.*
    from public.player_trophies pt
    where pt.source = 'auto'
      and not pt.edited
      and pt.tour_id = any(v_tour_ids)
      and (pt.source_key is null or not (pt.source_key = any(v_keys)))
  loop
    if v_apply then
      select * into old_row from public.player_trophies where id = old_row.id for update;
      if old_row.id is null or old_row.edited or old_row.source <> 'auto' then
        continue;
      end if;
    end if;
    if old_row.status is distinct from 'review'
       or old_row.review_reason is distinct from 'no longer in top 3' then
      if v_apply then
        update public.player_trophies
        set
          status = 'review',
          review_reason = 'no longer in top 3',
          updated_at = now(),
          updated_by = 'refresh'
        where id = old_row.id
        returning * into new_row;
        insert into public.player_trophy_changes (trophy_id, action, before, after, actor)
        values (old_row.id, 'review', to_jsonb(old_row), to_jsonb(new_row), 'refresh');
      end if;
      v_demoted := v_demoted + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'since', v_since,
    'apply', v_apply,
    'tours', coalesce(cardinality(v_tour_ids), 0),
    'candidates', v_candidates,
    'no_fide_id', v_no_fide_id,
    'published', v_published,
    'review', v_review,
    'reasons', v_reasons,
    'insert', v_inserted,
    'update', v_updated,
    'unchanged', v_unchanged,
    'skip_edited', v_skip_edited,
    'demote_review', v_demoted
  );
end;
$function$;

revoke all on function public.player_trophy_changes_append_only() from public, anon, authenticated;
revoke all on function public.player_trophy_try_int(text) from public, anon, authenticated;
revoke all on function public.player_trophy_try_bigint(text) from public, anon, authenticated;
revoke all on function public.player_trophy_name_key(text, boolean) from public, anon, authenticated;
revoke all on function public.player_trophy_names_match(text, text) from public, anon, authenticated;
revoke all on function public.player_trophy_section_core(text) from public, anon, authenticated;
revoke all on function public.player_trophy_local_date(timestamptz, text) from public, anon, authenticated;
grant execute on function public.player_trophy_try_int(text) to service_role;
grant execute on function public.player_trophy_try_bigint(text) to service_role;
grant execute on function public.player_trophy_name_key(text, boolean) to service_role;
grant execute on function public.player_trophy_names_match(text, text) to service_role;
grant execute on function public.player_trophy_section_core(text) to service_role;
grant execute on function public.player_trophy_local_date(timestamptz, text) to service_role;

revoke all on function public.player_trophies(bigint) from public;
grant execute on function public.player_trophies(bigint) to anon, authenticated, service_role;

revoke all on function public.player_trophy_save(jsonb, text) from public, anon, authenticated;
revoke all on function public.player_trophy_set_status(uuid, text, text) from public, anon, authenticated;
revoke all on function public.player_trophy_delete(uuid, text) from public, anon, authenticated;
revoke all on function public.player_trophies_admin_list(text, bigint, text, integer, integer) from public, anon, authenticated;
revoke all on function public.player_trophies_refresh(date, boolean) from public, anon, authenticated;
grant execute on function public.player_trophy_save(jsonb, text) to service_role;
grant execute on function public.player_trophy_set_status(uuid, text, text) to service_role;
grant execute on function public.player_trophy_delete(uuid, text) to service_role;
grant execute on function public.player_trophies_admin_list(text, bigint, text, integer, integer) to service_role;
grant execute on function public.player_trophies_refresh(date, boolean) to service_role;
