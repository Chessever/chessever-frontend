-- Starred Repertoire: tell the reader, twice a day at most and never at
-- night, when new games reach their saved openings and positions.
--
-- The star prompt the app has carried since 39.38.1 writes the reader's
-- choice here through set_repertoire_alerts: the ECO codes of their saved
-- openings, the four-field keys of their saved positions (and of named
-- lines), those lines' codes for games the index cannot answer for, and
-- the feed's pace and rating band. Saved names stay on the device; only
-- these criteria leave it.
--
-- queue_repertoire_pushes runs on the smart events' four-hour cron grid
-- (00/04/08/12/16/20 UTC), which puts a run in every reader's afternoon
-- (12:00-18:59 local) and evening (19:00-22:59 local), at most two pushes a
-- local day and never within four hours of the previous one -- the rules
-- the Prep star and smart events already run on (20261017120000,
-- 20261117200000). The afternoon push names the strongest matched board in
-- play; the evening push leads with the day's story (an upset, else the
-- strongest decisive game), the count in its body. Games are counted from
-- the reader's local midnight to the run, matched exactly as the feed
-- matches them (repertoire_games, 20261208120200), so a game cannot be
-- announced that the feed would not show. onesignal-dispatch sends the
-- rows (repertoire_live / repertoire_digest) and rechecks the
-- subscription and the reader's repertoire_alerts preference before
-- sending.
--
-- Deploy onesignal-dispatch before this migration: an older dispatcher
-- does not know these event types.
--
-- Additive: one new table, one new column on
-- user_notification_preferences (default true, so existing rows keep
-- behaving as before), two new functions and one cron job. Nothing
-- existing is altered or dropped.

begin;

-- One row per reader who answered the Repertoire star prompt. Written by
-- the app through set_repertoire_alerts; read by queue_repertoire_pushes.
create table public.repertoire_alerts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  -- The reader chose "Notify me" and the criteria below match something.
  enabled boolean not null default false,
  -- Exact ECO codes of saved openings matched by code.
  eco_codes text[] not null default '{}',
  -- Four-field FEN keys of saved positions and named lines.
  position_keys text[] not null default '{}',
  -- Codes of named lines matched by position, for games without an 'ok'
  -- index row (the feed's fallback): repertoire_games reads them the same
  -- way.
  unindexed_eco_codes text[] not null default '{}',
  -- The feed's time-control filter name: all / rapid / blitz / classical.
  pace text not null default 'all',
  min_rating integer not null default 0,
  max_rating integer not null default 3500,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint repertoire_alerts_pace_known check (
    pace in ('all', 'rapid', 'blitz', 'classical')
  ),
  constraint repertoire_alerts_rating_range check (
    min_rating between 0 and 3500 and max_rating between 0 and 3500
  ),
  constraint repertoire_alerts_list_bounds check (
    cardinality(eco_codes) <= 1024
    and cardinality(position_keys) <= 1024
    and cardinality(unindexed_eco_codes) <= 1024
  )
);

comment on table public.repertoire_alerts is
  'Starred-Repertoire push subscriptions: the ECO codes and position keys the reader chose to be notified about, written by set_repertoire_alerts and read by queue_repertoire_pushes.';

alter table public.repertoire_alerts enable row level security;

-- Service only: the app knows its own choice locally and never reads this.
revoke all on public.repertoire_alerts from public, anon, authenticated;
grant select, insert, update, delete on public.repertoire_alerts to service_role;

-- The reader's master switch for these pushes, next to the other alert
-- categories. Missing row, or true, allows (the dispatcher's rule).
alter table public.user_notification_preferences
  add column if not exists repertoire_alerts boolean not null default true;

-- Writes the caller's subscription. [p_on] false (Just star, or the star
-- coming off) keeps the row with its criteria but announces nothing; a
-- subscription with no criteria at all is stored off, since it could only
-- match everything. Entries the table cannot hold are filtered out rather
-- than failing the star. Older app builds send only the first five
-- parameters; the position keys default to none.
create or replace function public.set_repertoire_alerts(
  p_on boolean default false,
  p_eco_codes text[] default '{}',
  p_pace text default 'all',
  p_min_rating integer default 0,
  p_max_rating integer default 3500,
  p_position_keys text[] default '{}',
  p_unindexed_eco_codes text[] default '{}'
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_codes text[];
  v_keys text[];
  v_unindexed text[];
  v_pace text := lower(btrim(coalesce(p_pace, 'all')));
  v_min integer := least(greatest(coalesce(p_min_rating, 0), 0), 3500);
  v_max integer := least(greatest(coalesce(p_max_rating, 3500), 0), 3500);
  v_on boolean;
begin
  if v_user is null then
    raise exception 'repertoire alerts need a signed-in user'
      using errcode = '42501';
  end if;

  select array_agg(distinct code) into v_codes from (
    select upper(btrim(code)) as code
    from pg_catalog.unnest(coalesce(p_eco_codes, '{}')) code
    where code ~* '^[a-z][0-9]{2}$'
    limit 1024
  ) clean;
  select array_agg(distinct code) into v_unindexed from (
    select upper(btrim(code)) as code
    from pg_catalog.unnest(coalesce(p_unindexed_eco_codes, '{}')) code
    where code ~* '^[a-z][0-9]{2}$'
    limit 1024
  ) clean;
  select array_agg(distinct k) into v_keys from (
    select btrim(k) as k
    from pg_catalog.unnest(coalesce(p_position_keys, '{}')) k
    where char_length(btrim(k)) between 10 and 256
      and btrim(k) like '%/%/%/%'
    limit 1024
  ) clean;

  v_codes := coalesce(v_codes, '{}');
  v_unindexed := coalesce(v_unindexed, '{}');
  v_keys := coalesce(v_keys, '{}');
  if v_pace not in ('all', 'rapid', 'blitz', 'classical') then
    v_pace := 'all';
  end if;
  if v_min > v_max then
    select v_max, v_min into v_min, v_max;
  end if;
  v_on := coalesce(p_on, false)
    and (cardinality(v_codes) + cardinality(v_keys)
         + cardinality(v_unindexed)) > 0;

  insert into public.repertoire_alerts (
    user_id, enabled, eco_codes, position_keys, unindexed_eco_codes,
    pace, min_rating, max_rating, updated_at
  ) values (
    v_user, v_on, v_codes, v_keys, v_unindexed,
    v_pace, v_min, v_max, now()
  )
  on conflict (user_id) do update set
    enabled = excluded.enabled,
    eco_codes = excluded.eco_codes,
    position_keys = excluded.position_keys,
    unindexed_eco_codes = excluded.unindexed_eco_codes,
    pace = excluded.pace,
    min_rating = excluded.min_rating,
    max_rating = excluded.max_rating,
    updated_at = now();
end;
$$;

revoke all on function public.set_repertoire_alerts(
    boolean, text[], text, integer, integer, text[], text[])
  from public, anon;
grant execute on function public.set_repertoire_alerts(
    boolean, text[], text, integer, integer, text[], text[])
  to authenticated;

-- Queues at most one repertoire push per reader for this run: the
-- afternoon live board (12:00-18:59 local, once a day) or the evening
-- story (19:00-22:59 local), from the games matched since the reader's
-- local midnight. Service only; the cron job below runs it.
create or replace function public.queue_repertoire_pushes()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  run_at timestamptz := now();
  queued integer := 0;
  ins integer;
  sub record;
  v_tz text;
  v_offset integer;
  v_local_now timestamp;
  v_hour integer;
  v_since timestamptz;
  v_local_day date;
  v_hashes bigint[];
  stats record;
  v_sent_today integer;
  v_sent_recently boolean;
begin
  -- Starrers OneSignal was not asked about for a day: onesignal-dispatch
  -- looks them up (user_timezone_refresh), as the smart-event queue does.
  insert into public.notification_outbox (event_type, payload, dedupe_key)
  select
    'user_timezone_refresh',
    jsonb_build_object('user_ids', jsonb_agg(stale.user_id)),
    'user_timezone_refresh:' || extract(epoch from date_trunc('hour', run_at))::bigint ||
      ':' || stale.batch
  from (
    select s.user_id, (row_number() over (order by s.user_id) - 1) / 100 as batch
    from (
      select distinct a.user_id
      from public.repertoire_alerts a
      where a.enabled
    ) s
    left join public.user_timezones tz on tz.user_id = s.user_id
    where tz.user_id is null or tz.checked_at < run_at - interval '1 day'
  ) stale
  group by stale.batch
  on conflict (dedupe_key) do nothing;

  for sub in
    select a.*
    from public.repertoire_alerts a
    where a.enabled
    order by a.user_id
  loop
    begin
      -- Only a device on a build that can open the push where it points
      -- (repertoire_game_added exists since 39.31.7; the subscription
      -- itself is written since 39.38.1, build 4123).
      if not exists (
        select 1
        from admin_portal.devices d
        where d.user_id = sub.user_id
          and case when split_part(d.app_version, '+', 2) ~ '^[0-9]{1,9}$'
            then split_part(d.app_version, '+', 2)::integer end >= 4123
      ) then
        continue;
      end if;

      select z.timezone into v_tz
      from public.reader_timezones(array[sub.user_id]) z;
      if v_tz is null then
        -- The offset a reader's Prep stars carry, for a reader no zone is
        -- known for: no DST, but the right evening.
        select max(w.utc_offset_minutes)::integer into v_offset
        from public.prep_profile_watches w
        where w.user_id = sub.user_id;
      else
        v_offset := null;
      end if;
      if v_tz is null and v_offset is null then
        continue;
      end if;

      if v_tz is not null then
        v_local_now := run_at at time zone v_tz;
      else
        v_local_now := (run_at at time zone 'utc')
          + make_interval(mins => v_offset);
      end if;
      v_hour := extract(hour from v_local_now)::integer;
      if v_hour < 12 or v_hour > 22 then
        continue;
      end if;
      v_local_day := v_local_now::date;
      if v_tz is not null then
        v_since := date_trunc('day', v_local_now) at time zone v_tz;
      else
        v_since := (date_trunc('day', v_local_now)
          - make_interval(mins => v_offset)) at time zone 'utc';
      end if;

      -- Pushes already queued for this reader in the last day: at most two
      -- a local day, at least four hours apart.
      select count(*), bool_or(o.created_at > run_at - interval '3 hours 50 minutes')
        into v_sent_today, v_sent_recently
      from public.notification_outbox o
      where o.event_type in ('repertoire_live', 'repertoire_digest')
        and o.created_at > run_at - interval '26 hours'
        and (o.payload->>'user_id')::uuid = sub.user_id
        and o.payload->>'local_day' = v_local_day::text;
      v_sent_today := coalesce(v_sent_today, 0);
      v_sent_recently := coalesce(v_sent_recently, false);
      if v_sent_recently then
        continue;
      end if;
      if v_hour between 12 and 18 and v_sent_today >= 1 then
        continue;
      end if;
      if v_hour between 19 and 22 and v_sent_today >= 2 then
        continue;
      end if;

      select array_agg(distinct public.repertoire_position_key_hash(k))
        into v_hashes
      from pg_catalog.unnest(sub.position_keys) k
      where k is not null;

      -- The day's matched games, exactly as the feed matches them, then
      -- the window and the subscription's pace and rating band: tallies,
      -- the strongest game, the day's upset and the strongest live board
      -- in one pass.
      with matched as materialized (
        select
          g.id,
          g.status,
          g.eco,
          g.opening_name,
          g.player_white,
          g.player_black,
          nullif(btrim(g.players->0->>'title'), '') as white_title,
          nullif(btrim(g.players->1->>'title'), '') as black_title,
          case when g.players->0->>'rating' ~ '^[0-9]{3,4}$'
            then (g.players->0->>'rating')::integer end as white_rating,
          case when g.players->1->>'rating' ~ '^[0-9]{3,4}$'
            then (g.players->1->>'rating')::integer end as black_rating,
          case when g.live_ply_count > 0
            then (g.live_ply_count + 1) / 2 end as moves,
          g.last_move_time,
          public.smart_event_average_rating(g.players) as average,
          case when g.status in ('*', 'ongoing', 'live')
            and g.last_move is not null
            and g.last_move_time >= now() - interval '8 hours'
            and g.last_clock_white > 0 and g.last_clock_black > 0
            then true else false end as is_live,
          (select k from pg_catalog.unnest(sub.position_keys) k
           where v_hashes is not null
             and public.repertoire_position_key_hash(k)
               = any (coalesce(i.position_keys, '{}')
                      || coalesce(i.live_keys, '{}'))
           limit 1) as matched_key
        from public.repertoire_games(
               sub.position_keys, sub.eco_codes,
               ((v_since at time zone 'utc')::date - 1),
               ((run_at at time zone 'utc')::date + 1),
               sub.unindexed_eco_codes) g
        left join public.game_position_index i on i.game_id = g.id
        left join public.tours t on t.id = g.tour_id
        left join public.group_broadcasts b on b.id = t.group_broadcast_id
        where g.last_move_time > v_since
          and g.last_move_time <= run_at
          and not g.is_mirror
          and exists (
            select 1 from public.rounds r
            where r.id = g.round_id
              and (r.starts_at is null or r.starts_at <= now()))
          and (sub.pace = 'all' or case sub.pace
                when 'classical' then lower(btrim(b.time_control))
                  in ('standard', 'classical')
                when 'rapid' then lower(btrim(b.time_control)) = 'rapid'
                when 'blitz' then lower(btrim(b.time_control))
                  in ('blitz', 'bullet')
                else true end)
          and (sub.min_rating <= 0
               or (g.player_max_rating >= sub.min_rating
                   and public.smart_event_average_rating(g.players)
                     >= sub.min_rating))
          and (sub.max_rating >= 3500
               or (public.smart_event_average_rating(g.players) > 0
                   and public.smart_event_average_rating(g.players)
                     <= sub.max_rating))
      ),
      tallies as (
        select
          count(*)::integer as games,
          count(*) filter (where is_live)::integer as live_games,
          count(*) filter (where status = '1-0')::integer as white_wins,
          count(*) filter (where status = '0-1')::integer as black_wins,
          count(*) filter (where status in ('1/2-1/2', '½-½'))::integer as draws
        from matched
      ),
      tops as (
        select m.*
        from matched m
        order by average desc nulls last, last_move_time desc nulls last, id
        limit 1
      ),
      upsets as (
        select u.*
        from (
          select m.id, m.moves, m.last_move_time,
            case when m.status = '1-0' then m.player_white else m.player_black end as winner,
            case when m.status = '1-0' then m.white_title else m.black_title end as winner_title,
            case when m.status = '1-0' then m.white_rating else m.black_rating end as winner_rating,
            case when m.status = '1-0' then m.player_black else m.player_white end as loser,
            case when m.status = '1-0' then m.black_title else m.white_title end as loser_title,
            case when m.status = '1-0' then m.black_rating else m.white_rating end as loser_rating
          from matched m
          where m.status in ('1-0', '0-1')
        ) u
        -- Below 1600, or past 450 points, a relay's rating is more often
        -- wrong than the result is a story (the smart-event rule).
        where u.winner_rating >= 1600 and u.loser_rating >= 1600
          and u.loser_rating - u.winner_rating between 150 and 450
        order by u.loser_rating - u.winner_rating desc,
          u.last_move_time desc, u.id
        limit 1
      ),
      lives as (
        select m.*
        from matched m
        where m.is_live
        order by average desc nulls last, moves desc nulls last, id
        limit 1
      )
      select t.games, t.live_games, t.white_wins, t.black_wins, t.draws,
        top.id as top_id, top.status as top_status, top.eco as top_eco,
        top.opening_name as top_opening,
        top.player_white as top_white, top.player_black as top_black,
        top.white_title as top_white_title,
        top.black_title as top_black_title,
        coalesce(top.average, 0) as top_average,
        coalesce(top.moves, 0) as top_moves,
        top.matched_key as top_key,
        up.id as upset_id, up.winner as upset_winner,
        up.winner_title as upset_winner_title,
        coalesce(up.winner_rating, 0) as upset_winner_rating,
        up.loser as upset_loser, up.loser_title as upset_loser_title,
        coalesce(up.loser_rating, 0) as upset_loser_rating,
        coalesce(up.moves, 0) as upset_moves,
        lv.id as live_id, lv.eco as live_eco,
        lv.opening_name as live_opening,
        lv.player_white as live_white, lv.player_black as live_black,
        lv.white_title as live_white_title,
        lv.black_title as live_black_title,
        coalesce(lv.average, 0) as live_average,
        coalesce(lv.moves, 0) as live_move,
        lv.matched_key as live_key
      into stats
      from tallies t
      left join tops top on true
      left join upsets up on true
      left join lives lv on true;
      if stats.games is null or stats.games <= 0 then
        continue;
      end if;

      if v_hour between 12 and 18 then
        -- Afternoon: the strongest matched board in play, once a day.
        if stats.live_id is null then
          continue;
        end if;
        insert into public.notification_outbox (event_type, payload, dedupe_key)
        values (
          'repertoire_live',
          jsonb_build_object(
            'user_id', sub.user_id,
            'games', stats.games,
            'live_games', stats.live_games,
            'live_game_id', stats.live_id,
            'live_white', stats.live_white,
            'live_black', stats.live_black,
            'live_white_title', stats.live_white_title,
            'live_black_title', stats.live_black_title,
            'live_average', coalesce(stats.live_average, 0),
            'live_move', coalesce(stats.live_move, 0),
            'live_opening', stats.live_opening,
            'live_eco', stats.live_eco,
            'live_position_key', stats.live_key,
            'timezone', v_tz,
            'local_day', v_local_day,
            'since', v_since,
            'window_end', run_at),
          'repertoire_live:' || sub.user_id || ':' || v_local_day
        )
        on conflict (dedupe_key) do nothing;
        get diagnostics ins = row_count;
        queued := queued + ins;
      elsif v_hour between 19 and 22 then
        -- Evening: the day's story -- an upset first, then the strongest
        -- game -- with the count in the payload.
        insert into public.notification_outbox (event_type, payload, dedupe_key)
        values (
          'repertoire_digest',
          jsonb_build_object(
            'user_id', sub.user_id,
            'games', stats.games,
            'live_games', stats.live_games,
            'white_wins', stats.white_wins,
            'black_wins', stats.black_wins,
            'draws', stats.draws,
            'top_game_id', stats.top_id,
            'top_white', stats.top_white,
            'top_black', stats.top_black,
            'top_white_title', stats.top_white_title,
            'top_black_title', stats.top_black_title,
            'top_status', stats.top_status,
            'top_average', coalesce(stats.top_average, 0),
            'top_moves', coalesce(stats.top_moves, 0),
            'top_opening', stats.top_opening,
            'top_eco', stats.top_eco,
            'top_position_key', stats.top_key,
            'upset_game_id', stats.upset_id,
            'upset_winner', stats.upset_winner,
            'upset_winner_title', stats.upset_winner_title,
            'upset_winner_rating', coalesce(stats.upset_winner_rating, 0),
            'upset_loser', stats.upset_loser,
            'upset_loser_title', stats.upset_loser_title,
            'upset_loser_rating', coalesce(stats.upset_loser_rating, 0),
            'upset_moves', coalesce(stats.upset_moves, 0),
            'live_game_id', stats.live_id,
            'live_white', stats.live_white,
            'live_black', stats.live_black,
            'live_white_title', stats.live_white_title,
            'live_black_title', stats.live_black_title,
            'live_average', coalesce(stats.live_average, 0),
            'live_move', coalesce(stats.live_move, 0),
            'live_opening', stats.live_opening,
            'live_eco', stats.live_eco,
            'live_position_key', stats.live_key,
            'timezone', v_tz,
            'local_day', v_local_day,
            'since', v_since,
            'window_end', run_at),
          'repertoire_digest:' || sub.user_id || ':' || v_local_day
        )
        on conflict (dedupe_key) do nothing;
        get diagnostics ins = row_count;
        queued := queued + ins;
      end if;
    exception when others then
      raise warning 'repertoire push for user % failed: %', sub.user_id, sqlerrm;
      continue;
    end;
  end loop;

  return queued;
end;
$$;

revoke all on function public.queue_repertoire_pushes()
  from public, anon, authenticated;
grant execute on function public.queue_repertoire_pushes() to service_role;

-- 00:00, 04:00, 08:00, 12:00, 16:00 and 20:00 UTC, the smart events' grid.
select cron.schedule(
  'queue-repertoire-pushes',
  '0 */4 * * *',
  $cron$select public.queue_repertoire_pushes()$cron$
);

commit;
