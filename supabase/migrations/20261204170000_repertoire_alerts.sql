-- Repertoire uses a separate private subscription. Never put an ECO union in
-- an ordinary Smart Event favorite: older digest workers interpret a null ECO
-- as all openings. Roll out the dispatcher before applying this migration.
create table public.repertoire_alerts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  eco_codes text[] not null check (cardinality(eco_codes) between 1 and 501),
  pace text not null check (pace in ('all', 'classical', 'rapid', 'blitz')),
  min_rating integer not null check (min_rating between 0 and 3500),
  max_rating integer not null check (max_rating between min_rating and 3500),
  updated_at timestamptz not null default clock_timestamp()
);

create index repertoire_alerts_eco_codes_idx on public.repertoire_alerts using gin (eco_codes);

-- Preserve once-per-game identity even after the notification outbox is pruned.
create table public.repertoire_alert_games (
  user_id uuid not null references auth.users(id) on delete cascade,
  game_id text not null,
  primary key (user_id, game_id)
);

alter table public.repertoire_alerts enable row level security;
alter table public.repertoire_alert_games enable row level security;
revoke all on public.repertoire_alerts, public.repertoire_alert_games from public, anon, authenticated;

create function public.set_repertoire_alerts(
  p_on boolean, p_eco_codes text[], p_pace text, p_min_rating integer, p_max_rating integer
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  reader uuid := auth.uid();
begin
  if reader is null or (auth.jwt()->>'is_anonymous') = 'true' then
    raise exception 'Sign in to change repertoire alerts' using errcode = '42501';
  end if;
  if p_on is false then
    delete from public.repertoire_alerts where user_id = reader;
    return;
  end if;
  if p_on is null or p_eco_codes is null or cardinality(p_eco_codes) not between 1 and 501
     or exists (select 1 from unnest(p_eco_codes) code where code is null or code !~ '^([A-E][0-9][0-9]|[?])$')
     or p_pace is null or p_pace not in ('all', 'classical', 'rapid', 'blitz')
     or p_min_rating is null or p_max_rating is null
     or p_min_rating < 0 or p_max_rating > 3500 or p_min_rating > p_max_rating then
    raise exception 'invalid repertoire alert criteria' using errcode = '22023';
  end if;
  insert into public.repertoire_alerts as a (user_id, eco_codes, pace, min_rating, max_rating)
  values (reader, array(select distinct code from unnest(p_eco_codes) code order by code),
          p_pace, p_min_rating, p_max_rating)
  on conflict (user_id) do update set
    eco_codes = excluded.eco_codes, pace = excluded.pace,
    min_rating = excluded.min_rating, max_rating = excluded.max_rating,
    updated_at = clock_timestamp()
  where (a.eco_codes, a.pace, a.min_rating, a.max_rating) is distinct from
        (excluded.eco_codes, excluded.pace, excluded.min_rating, excluded.max_rating);
end;
$$;
revoke all on function public.set_repertoire_alerts(boolean, text[], text, integer, integer) from public, anon;
grant execute on function public.set_repertoire_alerts(boolean, text[], text, integer, integer) to authenticated;

-- Mirror the combined feed's membership, not the floating ordering control.
create function public.repertoire_alert_game_matches(p_game public.games, p_alert public.repertoire_alerts, p_at timestamptz)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(
    not p_game.is_mirror and p_game.game_day <= (p_at at time zone 'UTC')::date
    and p_alert.eco_codes @> array[p_game.eco]
    and exists (select 1 from public.rounds r where r.id = p_game.round_id
                and (r.starts_at is null or r.starts_at <= p_at))
    and (p_alert.min_rating = 0 or p_game.player_max_rating >= p_alert.min_rating)
    and public.smart_event_average_rating(p_game.players) between p_alert.min_rating and p_alert.max_rating
    and (p_alert.max_rating = 3500 or public.smart_event_average_rating(p_game.players) > 0)
    and (p_alert.pace = 'all' or exists (
      select 1 from public.tours t join public.group_broadcasts b on b.id = t.group_broadcast_id
      where t.id = p_game.tour_id and p_alert.pace = case lower(btrim(b.time_control))
        when 'standard' then 'classical' when 'classical' then 'classical'
        when 'rapid' then 'rapid' when 'blitz' then 'blitz' when 'bullet' then 'blitz' end)),
  false);
$$;
revoke all on function public.repertoire_alert_game_matches(public.games, public.repertoire_alerts, timestamptz) from public, anon, authenticated;

create function public.queue_new_repertoire_game() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  prior public.games;
  at_time timestamptz := clock_timestamp();
begin
  if new.eco is null or new.is_mirror or new.game_day is null then return new; end if;
  if tg_op = 'UPDATE' then
    if (new.eco, new.is_mirror, new.game_day, new.tour_id, new.round_id, new.players, new.player_max_rating)
       is not distinct from
       (old.eco, old.is_mirror, old.game_day, old.tour_id, old.round_id, old.players, old.player_max_rating) then
      return new;
    end if;
    prior := old;
  end if;
  with seen as (
    insert into public.repertoire_alert_games(user_id, game_id)
    select a.user_id, new.id from public.repertoire_alerts a
    where a.eco_codes @> array[new.eco]
      and public.repertoire_alert_game_matches(new, a, at_time)
      and not public.repertoire_alert_game_matches(prior, a, at_time)
    on conflict do nothing
    returning user_id, game_id
  )
  insert into public.notification_outbox(event_type, payload, dedupe_key)
  select 'repertoire_game_added',
    jsonb_build_object('user_id', user_id, 'game_id', game_id),
    'repertoire_game_added:' || user_id || ':' || game_id
  from seen on conflict (dedupe_key) do nothing;
  return new;
end;
$$;
revoke all on function public.queue_new_repertoire_game() from public, anon, authenticated;
create trigger queue_new_repertoire_game
  after insert or update of eco, is_mirror, game_day, tour_id, round_id, players, player_max_rating
  on public.games for each row execute function public.queue_new_repertoire_game();

-- Recheck current criteria at dispatch: deleting an opening, signing out of
-- alerts, or a corrected game must not send an irrelevant queued push.
create function public.can_send_repertoire_game(p_user_id uuid, p_game_id text)
returns boolean language sql security definer stable set search_path = '' as $$
  select exists (
    select 1 from public.repertoire_alert_games l
    join public.repertoire_alerts a on a.user_id = l.user_id
    join public.games g on g.id = l.game_id
    where l.user_id = p_user_id and l.game_id = p_game_id
      and public.repertoire_alert_game_matches(g, a, statement_timestamp())
  );
$$;
revoke all on function public.can_send_repertoire_game(uuid, text) from public, anon, authenticated;
grant execute on function public.can_send_repertoire_game(uuid, text) to service_role;
