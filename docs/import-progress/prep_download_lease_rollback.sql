-- Rollback of 20261214120000_prep_download_lease (applied to production 2026-12-14).
-- Run with: supabase db query --linked -f docs/import-progress/prep_download_lease_rollback.sql
-- Keeps the finish_prep_download fix (rolling it back would bring back the
-- 42883 that closed no row) and the new columns (unused, harmless).
begin;
drop function if exists public.heartbeat_prep_download(text, text, text, text[], bigint, bigint, text, integer, boolean);
drop function if exists public.touch_prep_download_progress(uuid, integer, integer, integer, integer);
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
revoke execute on function public.touch_prep_download_progress(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.touch_prep_download_progress(uuid, integer, integer) to service_role;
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
delete from supabase_migrations.schema_migrations where version = '20261214120000';
commit;
