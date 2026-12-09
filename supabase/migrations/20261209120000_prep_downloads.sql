-- Downloads the reader asked for, watched server-side so completion can be
-- pushed while the app is away.
--
-- The phone registers a row when a first download, reinstall or changed
-- scope starts (register_prep_download), finishes it when the games land
-- on the device (finish_prep_download), and the prep-download-check Edge
-- Function polls the Gamebase snapshot meanwhile (prep_downloads_to_check,
-- touch_prep_download_progress). When the snapshot is ready or terminally
-- failed it claims the row (claim_prep_download_ready /
-- claim_prep_download_failed), which queues one notification_outbox push
-- that onesignal-dispatch sends naming the player and the game count.
-- A row the phone finishes or the reader cancels is never claimed, so
-- nobody is told twice.
--
-- Additive: one new table, its functions and one cron job. Nothing
-- existing is changed.

begin;

create table public.prep_downloads (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  -- PrepProfile.id: the profile lives on the owner's device.
  profile_id text not null,
  profile_name text not null,
  -- "GM", "IM", ... when the profile has one.
  profile_title text,
  -- "mine" | "opponent" | "favorite"; null from older apps.
  profile_kind text,
  source text not null,
  username text not null,
  -- The PrepTimeControl names the account downloads. Empty means every clock.
  time_controls text[] not null default '{}',
  -- The selection bounds (epoch ms, until exclusive), as the app sent them.
  date_from_ms bigint,
  until_ms bigint,
  -- pending: asked for, not yet on the device. ready / failed: claimed by
  -- prep-download-check, its push queued. done / cancelled: closed by the
  -- app itself, never claimed afterwards.
  status text not null default 'pending',
  prepared_games integer,
  expected_games integer,
  game_count integer,
  -- not_found | too_large | timeout | unavailable, once failed.
  error_code text,
  attempts integer not null default 0,
  requested_at timestamptz not null default now(),
  last_checked_at timestamptz,
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint prep_downloads_source_known check (
    source in ('lichess', 'chesscom')
  ),
  constraint prep_downloads_username_shape check (
    username ~ '^[A-Za-z0-9_-]{2,40}$'
  ),
  constraint prep_downloads_profile_id_length check (
    char_length(profile_id) between 1 and 120
  ),
  constraint prep_downloads_name_length check (
    char_length(profile_name) between 1 and 120
  ),
  constraint prep_downloads_title_length check (
    profile_title is null or char_length(profile_title) between 1 and 8
  ),
  constraint prep_downloads_kind_known check (
    profile_kind is null or profile_kind in ('mine', 'opponent', 'favorite')
  ),
  constraint prep_downloads_range_order check (
    date_from_ms is null or until_ms is null or date_from_ms < until_ms
  ),
  constraint prep_downloads_status_known check (
    status in ('pending', 'done', 'cancelled', 'failed', 'ready')
  ),
  constraint prep_downloads_counts_nonnegative check (
    (prepared_games is null or prepared_games >= 0)
    and (expected_games is null or expected_games >= 0)
    and (game_count is null or game_count >= 0)
  )
);

comment on table public.prep_downloads is
  'Downloads the reader asked for in My Prep, watched by prep-download-check so completion or terminal failure pushes while the app is away. Written by the app through register_prep_download / finish_prep_download.';

-- One pending row per account and selection: asking again reuses it.
create unique index prep_downloads_pending_key
  on public.prep_downloads (
    user_id,
    profile_id,
    source,
    lower(username),
    coalesce(date_from_ms, -8640000000000000),
    coalesce(until_ms, 8640000000000000),
    time_controls
  )
  where status = 'pending';

create index prep_downloads_pending_order
  on public.prep_downloads (requested_at)
  where status = 'pending';

alter table public.prep_downloads enable row level security;

-- Owners may read their rows. Every write goes through the functions
-- below, so a client cannot forge another reader's download state.
create policy prep_downloads_owner_read
  on public.prep_downloads for select to authenticated
  using (auth.uid() = user_id);

revoke all on public.prep_downloads from public, anon, authenticated;
grant select on public.prep_downloads to authenticated;
grant select, insert, update, delete on public.prep_downloads to service_role;

-- The key a download row is matched by, in both write functions below:
-- the account and its selection, everywhere ordered the same way.
create or replace function public.prep_download_controls_sorted(
  p_time_controls text[]
)
returns text[]
language sql
immutable
set search_path = public
as $$
  select coalesce(
    array(
      select t
        from (
          select distinct c as t
            from unnest(coalesce(p_time_controls, '{}')) as c
           where c in (
             'ultrabullet', 'bullet', 'blitz', 'rapid', 'classical',
             'correspondence'
           )
           order by c
        ) s
    ),
    '{}'
  );
$$;

revoke execute on function public.prep_download_controls_sorted(text[]) from public, anon, authenticated;
grant execute on function public.prep_download_controls_sorted(text[]) to service_role;

-- Registers [p_source]/[p_username]'s download for the caller, or refreshes
-- the pending row for the same account and selection. Returns the row id.
create or replace function public.register_prep_download(
  p_profile_id text,
  p_profile_name text,
  p_source text,
  p_username text,
  p_time_controls text[] default '{}',
  p_date_from_ms bigint default null,
  p_until_ms bigint default null,
  p_profile_title text default null,
  p_profile_kind text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_profile text := btrim(coalesce(p_profile_id, ''));
  v_name text := left(btrim(coalesce(p_profile_name, '')), 120);
  v_title text := nullif(left(btrim(coalesce(p_profile_title, '')), 8), '');
  v_kind text := case
    when p_profile_kind in ('mine', 'opponent', 'favorite')
      then p_profile_kind
  end;
  v_controls text[] := public.prep_download_controls_sorted(p_time_controls);
  v_id uuid;
begin
  if v_user is null then
    raise exception 'Sign in to download games.' using errcode = '42501';
  end if;
  if char_length(v_profile) not between 1 and 120 then
    raise exception 'Unknown profile.' using errcode = '22023';
  end if;
  if v_name = '' then
    v_name := 'Your player';
  end if;
  if p_source not in ('lichess', 'chesscom')
     or coalesce(p_username, '') !~ '^[A-Za-z0-9_-]{2,40}$' then
    raise exception 'Unknown account.' using errcode = '22023';
  end if;
  if p_date_from_ms is not null and p_until_ms is not null
     and p_date_from_ms >= p_until_ms then
    raise exception 'Invalid date selection.' using errcode = '22023';
  end if;

  select d.id into v_id
    from public.prep_downloads d
   where d.user_id = v_user
     and d.profile_id = v_profile
     and d.source = p_source
     and lower(d.username) = lower(p_username)
     and coalesce(d.date_from_ms, -8640000000000000)
       = coalesce(p_date_from_ms, -8640000000000000)
     and coalesce(d.until_ms, 8640000000000000)
       = coalesce(p_until_ms, 8640000000000000)
     and d.time_controls = v_controls
     and d.status = 'pending'
   limit 1;
  if v_id is not null then
    update public.prep_downloads
       set profile_name = v_name,
           profile_title = v_title,
           profile_kind = coalesce(v_kind, profile_kind),
           requested_at = now(),
           updated_at = now()
     where id = v_id;
    return v_id;
  end if;

  if (select count(*) from public.prep_downloads
       where user_id = v_user and status = 'pending') >= 20 then
    raise exception 'Too many downloads in progress.' using errcode = '54000';
  end if;

  begin
    insert into public.prep_downloads (
      user_id, profile_id, profile_name, profile_title, profile_kind,
      source, username, time_controls, date_from_ms, until_ms
    ) values (
      v_user, v_profile, v_name, v_title, v_kind,
      p_source, p_username, v_controls, p_date_from_ms, p_until_ms
    )
    returning id into v_id;
  exception when unique_violation then
    -- A racing registration for the same account and selection won.
    select d.id into v_id
      from public.prep_downloads d
     where d.user_id = v_user
       and d.profile_id = v_profile
       and d.source = p_source
       and lower(d.username) = lower(p_username)
       and coalesce(d.date_from_ms, -8640000000000000)
         = coalesce(p_date_from_ms, -8640000000000000)
       and coalesce(d.until_ms, 8640000000000000)
         = coalesce(p_until_ms, 8640000000000000)
       and d.time_controls = v_controls
       and d.status = 'pending'
     limit 1;
  end;
  return v_id;
end;
$$;

-- Closes the caller's pending download for this account and selection:
-- 'done' when its games are on the device, 'failed' when asking again
-- cannot help, 'cancelled' when the reader stopped it. No pending row
-- (never registered, already claimed) is a no-op. Returns whether a row
-- was closed.
create or replace function public.finish_prep_download(
  p_profile_id text,
  p_source text,
  p_username text,
  p_status text,
  p_time_controls text[] default '{}',
  p_date_from_ms bigint default null,
  p_until_ms bigint default null,
  p_game_count integer default null
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_controls text[] := public.prep_download_controls_sorted(p_time_controls);
  v_closed boolean;
begin
  if v_user is null then
    raise exception 'Sign in to download games.' using errcode = '42501';
  end if;
  if p_status not in ('done', 'failed', 'cancelled') then
    raise exception 'Unknown download outcome.' using errcode = '22023';
  end if;

  update public.prep_downloads d
     set status = p_status,
         game_count = coalesce(p_game_count, d.game_count),
         finished_at = now(),
         updated_at = now()
   where d.user_id = v_user
     and d.profile_id = btrim(coalesce(p_profile_id, ''))
     and d.source = p_source
     and lower(d.username) = lower(coalesce(p_username, ''))
     and coalesce(d.date_from_ms, -8640000000000000)
       = coalesce(p_date_from_ms, -8640000000000000)
     and coalesce(d.until_ms, 8640000000000000)
       = coalesce(p_until_ms, 8640000000000000)
     and d.time_controls = v_controls
     and d.status = 'pending';
  get diagnostics v_closed = row_count;
  return v_closed > 0;
end;
$$;

-- Pending downloads prep-download-check polls next, oldest asked first.
-- A row checked in the last two minutes is left to the run that checked
-- it, so overlapping runs do not poll the same snapshot twice.
create or replace function public.prep_downloads_to_check(
  p_limit integer default 100
)
returns table (
  id uuid,
  source text,
  username text,
  time_controls text[],
  date_from_ms bigint,
  until_ms bigint,
  prepared_games integer,
  expected_games integer,
  attempts integer,
  requested_at timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select d.id, d.source, d.username, d.time_controls, d.date_from_ms,
         d.until_ms, d.prepared_games, d.expected_games, d.attempts,
         d.requested_at
    from public.prep_downloads d
   where d.status = 'pending'
     and (d.last_checked_at is null
          or d.last_checked_at < now() - interval '2 minutes')
   order by d.requested_at, d.id
   limit greatest(1, least(coalesce(p_limit, 100), 500));
$$;

-- Records one poll that found the server still preparing: the counts it
-- reported and when. A row the app has since finished is left alone.
create or replace function public.touch_prep_download_progress(
  p_id uuid,
  p_prepared_games integer default null,
  p_expected_games integer default null
)
returns void
language sql
security definer
set search_path = public
as $$
  update public.prep_downloads d
     set prepared_games = coalesce(p_prepared_games, d.prepared_games),
         expected_games = coalesce(p_expected_games, d.expected_games),
         attempts = d.attempts + 1,
         last_checked_at = now(),
         updated_at = now()
   where d.id = p_id
     and d.status = 'pending';
$$;

-- Claims a pending row whose snapshot is ready and queues its push, in
-- one statement: a row the app finished meanwhile is not claimed, and a
-- claimed row is never claimed again. Returns whether this call claimed.
create or replace function public.claim_prep_download_ready(
  p_id uuid,
  p_game_count integer default null,
  p_prepared_games integer default null,
  p_expected_games integer default null
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.prep_downloads%rowtype;
begin
  update public.prep_downloads d
     set status = 'ready',
         game_count = coalesce(p_game_count, d.game_count),
         prepared_games = coalesce(p_prepared_games, d.prepared_games),
         expected_games = coalesce(p_expected_games, d.expected_games),
         attempts = d.attempts + 1,
         last_checked_at = now(),
         finished_at = now(),
         updated_at = now()
   where d.id = p_id
     and d.status = 'pending'
   returning d.* into v_row;
  if not found then
    return false;
  end if;

  insert into public.notification_outbox (event_type, payload, dedupe_key)
  values (
    'prep_download_finished',
    jsonb_build_object(
      'user_id', v_row.user_id,
      'profile_id', v_row.profile_id,
      'profile_name', v_row.profile_name,
      'profile_title', v_row.profile_title,
      'profile_kind', v_row.profile_kind,
      'source', v_row.source,
      'username', v_row.username,
      'games', coalesce(
        v_row.game_count, v_row.expected_games, v_row.prepared_games, 0
      ),
      'prepared', coalesce(v_row.prepared_games, 0),
      'expected', v_row.expected_games
    ),
    'prep_download_finished:' || v_row.id
  )
  on conflict (dedupe_key) do nothing;
  return true;
end;
$$;

-- Claims a pending row whose preparation terminally failed (or has run
-- far too long) and queues its push. Returns whether this call claimed.
create or replace function public.claim_prep_download_failed(
  p_id uuid,
  p_error_code text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.prep_downloads%rowtype;
  v_code text := case
    when p_error_code in ('not_found', 'too_large', 'timeout', 'unavailable')
      then p_error_code
    else 'unavailable'
  end;
begin
  update public.prep_downloads d
     set status = 'failed',
         error_code = v_code,
         attempts = d.attempts + 1,
         last_checked_at = now(),
         finished_at = now(),
         updated_at = now()
   where d.id = p_id
     and d.status = 'pending'
   returning d.* into v_row;
  if not found then
    return false;
  end if;

  insert into public.notification_outbox (event_type, payload, dedupe_key)
  values (
    'prep_download_failed',
    jsonb_build_object(
      'user_id', v_row.user_id,
      'profile_id', v_row.profile_id,
      'profile_name', v_row.profile_name,
      'profile_title', v_row.profile_title,
      'profile_kind', v_row.profile_kind,
      'source', v_row.source,
      'username', v_row.username,
      'error_code', v_code
    ),
    'prep_download_failed:' || v_row.id
  )
  on conflict (dedupe_key) do nothing;
  return true;
end;
$$;

revoke execute on function public.register_prep_download(text, text, text, text, text[], bigint, bigint, text, text) from public, anon;
revoke execute on function public.finish_prep_download(text, text, text, text, text[], bigint, bigint, integer) from public, anon;
revoke execute on function public.prep_downloads_to_check(integer) from public, anon, authenticated;
revoke execute on function public.touch_prep_download_progress(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.claim_prep_download_ready(uuid, integer, integer, integer) from public, anon, authenticated;
revoke execute on function public.claim_prep_download_failed(uuid, text) from public, anon, authenticated;
grant execute on function public.register_prep_download(text, text, text, text, text[], bigint, bigint, text, text) to authenticated;
grant execute on function public.finish_prep_download(text, text, text, text, text[], bigint, bigint, integer) to authenticated;
grant execute on function public.prep_downloads_to_check(integer) to service_role;
grant execute on function public.touch_prep_download_progress(uuid, integer, integer) to service_role;
grant execute on function public.claim_prep_download_ready(uuid, integer, integer, integer) to service_role;
grant execute on function public.claim_prep_download_failed(uuid, text) to service_role;

-- Starts prep-download-check, which authenticates with the dispatcher's
-- stream token. Quiet when nothing is pending.
create or replace function public.kick_prep_download_check()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_url text;
  v_token text;
  v_headers jsonb := jsonb_build_object('Content-Type', 'application/json');
begin
  if not exists (select 1 from public.prep_downloads where status = 'pending') then
    return;
  end if;

  v_url := public.get_vault_secret('prep_download_check_url');
  if v_url is null or v_url = '' then
    v_url := 'https://oelbsuggrzyqwzmvidju.supabase.co/functions/v1/prep-download-check';
  end if;

  v_token := public.get_vault_secret('live_dispatch_token');
  if v_token is not null and v_token <> '' then
    v_headers := v_headers || jsonb_build_object('x-stream-token', v_token);
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := '{}'::jsonb,
      headers := v_headers
    );
  exception when others then
    null;
  end;
end;
$$;

revoke execute on function public.kick_prep_download_check() from public, anon, authenticated;
grant execute on function public.kick_prep_download_check() to service_role;

-- Every five minutes, off the other jobs' minutes.
select cron.schedule(
  'prep-download-check',
  '2-59/5 * * * *',
  $$select public.kick_prep_download_check()$$
);

commit;
