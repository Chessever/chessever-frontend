-- Rollback for 20261222150000_normalize_saved_game_pairing_events.sql: the
-- definitions live on production before it (pg_get_functiondef, 2026-12-22).
--
-- Data first, if the repaired rows should go back too: every batch the
-- backfill ran, newest first, puts back each field that still holds what the
-- repair wrote (updated_at kept):
--
--   select public.saved_event_repair_revert(b)
--   from (select distinct batch b from public.saved_analysis_event_repairs
--         where reverted_at is null order by 1 desc) x;
--
-- The journal table and saved_event_repair_revert are kept by this file so
-- the data can be put back later; drop them by hand once nothing needs them.
-- One batch per transaction. Run with:
-- supabase db query --linked -f supabase/rollbacks/20261222150000_normalize_saved_game_pairing_events_rollback.sql

begin;

set local lock_timeout = '3s';

CREATE OR REPLACE FUNCTION public.usa_set_filter_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  md jsonb := new.chess_game -> 'md';
  we int := public.usa_md_int(md ->> 'WhiteElo');
  be int := public.usa_md_int(md ->> 'BlackElo');
begin
  new.white_elo := we;
  new.black_elo := be;
  new.avg_elo := case
    when we is not null and be is not null then (we + be) / 2
    when we is not null then we
    else be end;
  new.result := public.usa_md_result(md ->> 'Result');
  new.game_date := coalesce(
    public.usa_md_date(md ->> 'Date'),
    public.usa_md_date(md ->> 'UTCDate'),
    public.usa_md_date(md ->> 'EventDate'));
  new.eco := public.usa_md_eco(md ->> 'ECO');
  new.time_control := public.usa_md_tc(md ->> 'TimeControl', md ->> 'TcCategory');
  new.white_name := nullif(trim(coalesce(md ->> 'White', '')), '');
  new.black_name := nullif(trim(coalesce(md ->> 'Black', '')), '');
  new.event := nullif(trim(coalesce(md ->> 'Event', '')), '');
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finish_live_saved_game(p_id uuid, p_expected_updated_at timestamp with time zone, p_game_id text, p_outcome text, p_chess_game jsonb, p_game_plies integer DEFAULT 0)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_current jsonb;
  v_fresh boolean;
  v_finished boolean := p_outcome in ('extended', 'regrafted', 'replaced', 'result_only');
begin
  if not v_finished and p_outcome not in ('skipped', 'restored') then
    raise exception 'unknown outcome %', p_outcome;
  end if;
  if (p_outcome = 'skipped') <> (p_chess_game is null) then
    raise exception 'outcome % does not match the game given', p_outcome;
  end if;
  if p_chess_game is not null and (
    jsonb_typeof(p_chess_game->'m') is distinct from 'array'
    or jsonb_typeof(p_chess_game->'md') is distinct from 'object'
  ) then
    raise exception 'not a saved game';
  end if;
  if v_finished
     and coalesce(p_chess_game->'md'->>'Result', '') not in ('1-0', '0-1', '1/2-1/2') then
    raise exception 'not a finished game';
  end if;
  if p_outcome = 'restored'
     and coalesce(p_chess_game->'md'->>'Result', '') <> '*' then
    raise exception 'not a saved live game';
  end if;

  select s.chess_game, (s.chess_game->'md'->>'Result') = '*'
    into v_current, v_fresh
  from public.user_saved_analyses s
  where s.id = p_id
    and s.updated_at = p_expected_updated_at
  for update;
  if not found then
    return false;
  end if;
  v_fresh := coalesce(v_fresh, false);

  if not v_fresh then
    if not exists (
      select 1
      from public.user_saved_analysis_live_finishes l
      where l.analysis_id = p_id
        and l.outcome in ('extended', 'regrafted', 'replaced', 'result_only')
        and l.written_hash = md5(v_current::text)
    ) then
      update public.user_saved_analysis_live_finishes
      set outcome = 'released'
      where analysis_id = p_id
        and outcome in ('extended', 'regrafted', 'replaced', 'result_only');
      return false;
    end if;
  elsif p_outcome = 'restored' then
    return false;
  end if;

  if p_outcome = 'skipped' and not v_fresh then
    update public.user_saved_analysis_live_finishes
    set game_plies = coalesce(p_game_plies, 0)
    where analysis_id = p_id;
    return true;
  end if;

  if p_chess_game is not null and p_chess_game is distinct from v_current then
    update public.user_saved_analyses
    set chess_game = p_chess_game
    where id = p_id;
  end if;

  insert into public.user_saved_analysis_live_finishes
    as l (analysis_id, game_id, outcome, previous_chess_game, game_plies,
          written_hash, finished_at)
  values (
    p_id, p_game_id,
    case when p_outcome = 'restored' then 'skipped' else p_outcome end,
    v_current, coalesce(p_game_plies, 0),
    case when v_finished then md5(p_chess_game::text) end,
    now()
  )
  on conflict (analysis_id) do update
    set game_id = excluded.game_id,
        outcome = excluded.outcome,
        previous_chess_game = case
          when v_fresh then excluded.previous_chess_game
          else l.previous_chess_game
        end,
        game_plies = excluded.game_plies,
        written_hash = excluded.written_hash,
        finished_at = excluded.finished_at;
  return true;
end;
$function$;

drop function if exists public.saved_event_repair_run(integer, integer);
drop function if exists public.saved_event_repair_preview(integer);
drop function if exists public.saved_event_repair_rule(jsonb, text);
drop function if exists public.usa_normalize_source_tournament_id(text, jsonb);
drop function if exists public.usa_normalize_saved_event(jsonb);
drop function if exists public.usa_saved_event_name(jsonb);
drop function if exists public.usa_event_pairing_rule(text, text, text);

commit;
