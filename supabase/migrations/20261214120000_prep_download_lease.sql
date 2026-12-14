-- Import progress contract 6.4 (S1): finish_prep_download works again, a
-- lease, so the server never pushes "ready" about a download the open app is
-- doing itself, months read while it collects, and a truthful 0-game claim.
--
-- Additive: no signature an existing build calls changes. Older builds never
-- call heartbeat_prep_download, so their rows have no lease and are checked
-- exactly as before. The client treats a missing RPC (PGRST202, 42883) as
-- "not supported" and carries on. Rollback: restore the 20261209120000
-- definitions of the replaced functions and drop the two new ones.

-- Why no row was ever `done` (0 of 38 on 2026-12-14): the function stored
-- ROW_COUNT in a boolean and returned `v_closed > 0`, boolean > integer, so
-- every call failed with 42883 and its update rolled back. The phone logged
-- and swallowed the error, and the cron pushed "ready" about games already
-- on it. Same signature, same grants; only the variable's type changes.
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
  v_closed integer;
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

alter table public.prep_downloads
  add column if not exists client_seen_at timestamptz,
  add column if not exists client_stage text,
  add column if not exists client_games integer,
  add column if not exists months_done integer,
  add column if not exists months_total integer;

-- One poll that found the server still preparing, now with the months read
-- of the months selected when Gamebase reports them (1.36.0), so a phone
-- that comes back after a kill can show where its download stands. The old
-- three-argument form is replaced, not overloaded: PostgREST would find
-- two candidates for one named call. The edge function sends the months
-- only when present, so it also runs against the old form.
drop function if exists public.touch_prep_download_progress(uuid, integer, integer);
create or replace function public.touch_prep_download_progress(
  p_id uuid,
  p_prepared_games integer default null,
  p_expected_games integer default null,
  p_months_done integer default null,
  p_months_total integer default null
)
returns void
language sql
security definer
set search_path = public
as $$
  update public.prep_downloads d
     set prepared_games = coalesce(p_prepared_games, d.prepared_games),
         expected_games = coalesce(p_expected_games, d.expected_games),
         -- Months never move backward.
         months_done = case
           when p_months_done is null or p_months_total is null then d.months_done
           else greatest(coalesce(d.months_done, 0), p_months_done)
         end,
         months_total = coalesce(p_months_total, d.months_total),
         attempts = d.attempts + 1,
         last_checked_at = now(),
         updated_at = now()
   where d.id = p_id
     and d.status = 'pending';
$$;

revoke execute on function public.touch_prep_download_progress(uuid, integer, integer, integer, integer) from public, anon, authenticated;
grant execute on function public.touch_prep_download_progress(uuid, integer, integer, integer, integer) to service_role;

-- The app says it is working on the caller's pending row for this account
-- and selection, at most every 60 s while a task for it is open. With
-- p_release it lets go (iOS hide): the cron may claim the row from its next
-- run. True when a pending row was found.
create or replace function public.heartbeat_prep_download(
  p_profile_id text,
  p_source text,
  p_username text,
  p_time_controls text[] default '{}',
  p_date_from_ms bigint default null,
  p_until_ms bigint default null,
  p_stage text default null,
  p_games integer default null,
  p_release boolean default false
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_controls text[] := public.prep_download_controls_sorted(p_time_controls);
  v_found integer;
begin
  if v_user is null then
    raise exception 'Sign in to download games.' using errcode = '42501';
  end if;

  update public.prep_downloads d
     set client_seen_at = case when p_release then null else now() end,
         client_stage = case
           when p_release then null
           else left(nullif(btrim(coalesce(p_stage, '')), ''), 32)
         end,
         client_games = case
           when p_release or p_games is null then null
           else greatest(0, p_games)
         end,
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
  get diagnostics v_found = row_count;
  return v_found > 0;
end;
$$;

revoke execute on function public.heartbeat_prep_download(text, text, text, text[], bigint, bigint, text, integer, boolean) from public, anon;
grant execute on function public.heartbeat_prep_download(text, text, text, text[], bigint, bigint, text, integer, boolean) to authenticated;

-- As before, plus: a row the app has beaten for in the last 3 minutes is
-- the app's. Once the lease lapses (iOS suspends the app) or is released,
-- the next run (every 5 min) takes over.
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
     and (d.client_seen_at is null
          or d.client_seen_at < now() - interval '3 minutes')
   order by d.requested_at, d.id
   limit greatest(1, least(coalesce(p_limit, 100), 500));
$$;

-- As before, plus `games_known` in the push payload, so a claim whose
-- snapshot held no game says "No games matched" instead of "ready"
-- (contract 6.4 item 3). Older dispatchers ignore the key.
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
      'games_known', v_row.game_count is not null,
      'prepared', coalesce(v_row.prepared_games, 0),
      'expected', v_row.expected_games
    ),
    'prep_download_finished:' || v_row.id
  )
  on conflict (dedupe_key) do nothing;
  return true;
end;
$$;
