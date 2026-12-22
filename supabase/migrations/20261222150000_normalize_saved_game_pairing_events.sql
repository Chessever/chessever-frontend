-- Saved games whose Event is a Lichess pairing label (Trello #1540).
--
-- Lichess writes a broadcast game's PGN `Event` as
-- "{round}: {White} - {Black}" when the organizer's file has none
-- ("Round 4: Flores, Diego - Oro, Faustino",
-- "Semifinals | Game 1: Ding, Yixin - Shuvalova, Polina"). The tournament is
-- in `BroadcastName`. A like or a save is a snapshot of that PGN, and
-- usa_set_filter_columns copied the label into the `event` column, so My
-- Likes' event search missed the game and every app that prints the raw
-- header (desktop, chessever.com, old phone builds) showed the pairing.
--
-- From now on the row is stored with the tournament's name:
--
-- * usa_event_pairing_rule: the one rule, shared with the apps
--   (library_game_event.dart). A label when the text after the LAST ": " is
--   exactly "{White} - {Black}" from the game's own headers (`exact`), or
--   when it reads "Round N: A - B" (`round`) or "[Stage |] Game N: A - B"
--   (`game`). Real names with a colon ("Speed Chess Championship: Final")
--   are never labels.
-- * usa_saved_event_name: the name to write, the first of `BroadcastName`,
--   `ChessEverTourName`, `ChessEverGroupBroadcastName` that is set and not a
--   label itself. With none, the row is left exactly as saved. That is what
--   keeps a reader's own titles ("King's Indian: Chapter 2 - Line 5" with the
--   chapter and line as White and Black): they match the rule, but only a
--   broadcast game carries one of these headers. (A lookup in
--   `tours` by id finds no row the headers miss on production, 2026-12-18,
--   and would make every save depend on reading `tours`; it is left out.)
-- * usa_set_filter_columns rewrites `md.Event` (and so `event`) on insert and
--   whenever chess_game is written, and clears a `source_tournament_id` that
--   holds the label (the game's `ChessEverTourId` when it has one), under the
--   same condition. Every old build is fixed by this, as they all read
--   `md.Event`. The trigger runs as the reader, so the helpers are granted to
--   the API roles.
-- * finish_live_saved_game normalizes the game it is given before it compares
--   and hashes it, so its write is the row as stored: a finished like is not
--   taken for a reader's edit (`written_hash`), and a refinish from the copy
--   saved before the job never puts the label back.
-- * Rows already saved: saved_event_repair_preview (dry run),
--   saved_event_repair_run (batches, journaled in
--   saved_analysis_event_repairs, compare-and-swap on md.Event, updated_at
--   kept) and saved_event_repair_revert (journal in reverse).
--
-- Dry run on production, 2026-12-22: 1,365 of 100,035 rows (1,362 events, 7
-- source_tournament_id labels), 59 labels with no name left as they are. Run
-- one batch per transaction: the run and revert functions turn triggers off
-- until the transaction ends.
--
-- Additive. Test: supabase/tests/saved_game_pairing_events.sql. Rollback: supabase/rollbacks/20261222150000_normalize_saved_game_pairing_events_rollback.sql.

begin;

set local lock_timeout = '3s';

-- ---- the rule --------------------------------------------------------------

-- 'exact' | 'round' | 'game' when p_event is a pairing label, else null.
create or replace function public.usa_event_pairing_rule(
  p_event text, p_white text, p_black text)
returns text language sql immutable set search_path = '' as $$
  select case
    when nullif(btrim(coalesce(p_event, '')), '') is null then null
    when nullif(btrim(coalesce(p_white, '')), '') is not null
     and nullif(btrim(coalesce(p_black, '')), '') is not null
     and strpos(p_event, ': ') > 0
     -- `^.*: ` is greedy: what follows the last ": ".
     and btrim(regexp_replace(p_event, '^.*: ', ''))
         = btrim(p_white) || ' - ' || btrim(p_black)
      then 'exact'
    when btrim(p_event) ~* '^(round|rd|r) ?[0-9]+[a-z]?(\.[0-9]+)? ?: ?\S.* [-–—] \S'
      then 'round'
    when btrim(p_event) ~* '^(.+\| ?)?(game|match|board) ?[0-9]+[a-z]?(\.[0-9]+)? ?: ?\S.* [-–—] \S'
      then 'game'
    else null end
$$;

-- The game's tournament name from its own headers, or null.
create or replace function public.usa_saved_event_name(p_md jsonb)
returns text language sql immutable set search_path = '' as $$
  select v.name
  from (values
    (1, btrim(p_md ->> 'BroadcastName')),
    (2, btrim(p_md ->> 'ChessEverTourName')),
    (3, btrim(p_md ->> 'ChessEverGroupBroadcastName'))
  ) as v(rank, name)
  where coalesce(v.name, '') not in ('', '?', '-')
    and public.usa_event_pairing_rule(
          v.name, p_md ->> 'White', p_md ->> 'Black') is null
  order by v.rank
  limit 1
$$;

-- p_chess_game with md.Event set to the tournament when Event is a pairing
-- label and the headers name the tournament; otherwise p_chess_game as given.
create or replace function public.usa_normalize_saved_event(p_chess_game jsonb)
returns jsonb language plpgsql immutable set search_path = '' as $$
declare
  md jsonb := p_chess_game -> 'md';
  v_name text;
begin
  if jsonb_typeof(md) is distinct from 'object'
     or jsonb_typeof(md -> 'Event') is distinct from 'string'
     or public.usa_event_pairing_rule(
          md ->> 'Event', md ->> 'White', md ->> 'Black') is null then
    return p_chess_game;
  end if;
  v_name := public.usa_saved_event_name(md);
  if v_name is null or v_name = md ->> 'Event' then
    return p_chess_game;
  end if;
  return jsonb_set(p_chess_game, '{md,Event}', to_jsonb(v_name));
end;
$$;

-- source_tournament_id as it should be stored: a pairing label of this game
-- becomes the game's ChessEverTourId, or null. A game whose headers name no
-- tournament keeps what it has.
create or replace function public.usa_normalize_source_tournament_id(
  p_source_tournament_id text, p_md jsonb)
returns text language sql immutable set search_path = '' as $$
  select case
    when public.usa_event_pairing_rule(
           p_source_tournament_id, p_md ->> 'White', p_md ->> 'Black') is null
      then p_source_tournament_id
    when public.usa_saved_event_name(p_md) is null
     and nullif(btrim(coalesce(p_md ->> 'ChessEverTourId', '')), '') is null
      then p_source_tournament_id
    else nullif(btrim(coalesce(p_md ->> 'ChessEverTourId', '')), '')
  end
$$;

-- usa_set_filter_columns runs with the rights of whoever saves the row.
grant execute on function public.usa_event_pairing_rule(text, text, text)
  to anon, authenticated, service_role;
grant execute on function public.usa_saved_event_name(jsonb)
  to anon, authenticated, service_role;
grant execute on function public.usa_normalize_saved_event(jsonb)
  to anon, authenticated, service_role;
grant execute on function public.usa_normalize_source_tournament_id(text, jsonb)
  to anon, authenticated, service_role;

-- ---- the trigger -----------------------------------------------------------

create or replace function public.usa_set_filter_columns()
returns trigger language plpgsql set search_path = '' as $$
declare
  md jsonb;
  we int;
  be int;
begin
  new.chess_game := public.usa_normalize_saved_event(new.chess_game);
  md := new.chess_game -> 'md';
  new.source_tournament_id :=
    public.usa_normalize_source_tournament_id(new.source_tournament_id, md);
  we := public.usa_md_int(md ->> 'WhiteElo');
  be := public.usa_md_int(md ->> 'BlackElo');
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
$$;

-- ---- the live finisher -----------------------------------------------------
-- The body live on production on 2026-12-22 (20261114064616), with p_chess_game normalized first: the trigger
-- would store it normalized, so the compare and written_hash use that.

create or replace function public.finish_live_saved_game(
  p_id uuid,
  p_expected_updated_at timestamptz,
  p_game_id text,
  p_outcome text,
  p_chess_game jsonb,
  p_game_plies integer default 0
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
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

  -- The row is stored with its tournament's name (usa_set_filter_columns):
  -- compare and hash the game as it will be stored.
  if p_chess_game is not null then
    p_chess_game := public.usa_normalize_saved_event(p_chess_game);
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
    -- Only a row the job finished is ever put back.
    return false;
  end if;

  if p_outcome = 'skipped' and not v_fresh then
    -- Keep the earlier write; wait for the game to change again.
    update public.user_saved_analysis_live_finishes
    set game_plies = coalesce(p_game_plies, 0)
    where analysis_id = p_id;
    return true;
  end if;

  -- An identical game is not written again: the row, its updated_at and
  -- every app's copy stay as they are when a run is repeated.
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
        -- A refinish keeps the copy from before the job's first write.
        previous_chess_game = case
          when v_fresh then excluded.previous_chess_game
          else l.previous_chess_game
        end,
        game_plies = excluded.game_plies,
        written_hash = excluded.written_hash,
        finished_at = excluded.finished_at;
  return true;
end;
$$;

-- ---- repairing rows already saved -----------------------------------------

-- One row per field changed. Revert puts old_value back where the field
-- still holds new_value.
create table if not exists public.saved_analysis_event_repairs (
  id bigint generated always as identity primary key,
  analysis_id uuid not null,
  -- md.Event | event | source_tournament_id | live_finish.written_hash
  field text not null,
  old_value text,
  new_value text,
  -- '<pairing rule>><name header>', e.g. 'exact>BroadcastName'
  rule text not null,
  batch integer not null,
  applied_at timestamptz not null default now(),
  reverted_at timestamptz
);

create index if not exists saved_analysis_event_repairs_batch_idx
  on public.saved_analysis_event_repairs (batch);
create index if not exists saved_analysis_event_repairs_analysis_idx
  on public.saved_analysis_event_repairs (analysis_id);

alter table public.saved_analysis_event_repairs enable row level security;
revoke all on table public.saved_analysis_event_repairs
  from public, anon, authenticated, service_role;

-- The rule that names the row's fix, for the journal.
create or replace function public.saved_event_repair_rule(p_md jsonb, p_source_tournament_id text)
returns text language sql immutable set search_path = '' as $$
  select coalesce(
    public.usa_event_pairing_rule(p_md ->> 'Event', p_md ->> 'White', p_md ->> 'Black'),
    'sti:' || public.usa_event_pairing_rule(
      p_source_tournament_id, p_md ->> 'White', p_md ->> 'Black'),
    'none')
  || '>' || case public.usa_saved_event_name(p_md)
    when btrim(p_md ->> 'BroadcastName') then 'BroadcastName'
    when btrim(p_md ->> 'ChessEverTourName') then 'ChessEverTourName'
    when btrim(p_md ->> 'ChessEverGroupBroadcastName') then 'ChessEverGroupBroadcastName'
    else case when nullif(btrim(coalesce(p_md ->> 'ChessEverTourId', '')), '') is not null
      then 'ChessEverTourId' else 'none' end
  end
$$;

-- Dry run: what saved_event_repair_run would change, counted, with samples.
create or replace function public.saved_event_repair_preview(p_samples integer default 10)
returns jsonb language sql stable set search_path = '' as $$
  with c as (
    select s.id, s.folder_id, s.chess_game -> 'md' as md, s.event,
           s.source_tournament_id,
           public.usa_normalize_saved_event(s.chess_game) -> 'md' ->> 'Event' as new_event,
           public.usa_normalize_source_tournament_id(
             s.source_tournament_id, s.chess_game -> 'md') as new_sti,
           exists (select 1 from public.user_folders f
                   where f.id = s.folder_id and f.is_liked_games) as is_like
    from public.user_saved_analyses s
    where (s.chess_game -> 'md' ->> 'Event') like '%:%'
       or s.source_tournament_id like '%:%'
  ), d as (
    select c.*,
           (new_event is distinct from md ->> 'Event') as fix_event,
           (new_sti is distinct from source_tournament_id) as fix_sti,
           public.saved_event_repair_rule(md, source_tournament_id) as rule
    from c
  )
  select jsonb_build_object(
    'rows', count(*) filter (where fix_event or fix_sti),
    'event_rows', count(*) filter (where fix_event),
    'event_likes', count(*) filter (where fix_event and is_like),
    'event_other_saves', count(*) filter (where fix_event and not is_like),
    'sti_rows', count(*) filter (where fix_sti),
    'labels_left_unnamed', count(*) filter (
      where not fix_event
        and public.usa_event_pairing_rule(md ->> 'Event', md ->> 'White', md ->> 'Black') is not null),
    'by_rule', (select jsonb_object_agg(rule, n) from (
      select rule, count(*) n from d where fix_event or fix_sti group by rule) r),
    'samples', (select jsonb_agg(x) from (
      select id, md ->> 'Event' as old_event, new_event,
             source_tournament_id as old_sti, new_sti, rule
      from d where fix_event or fix_sti
      order by md5(id::text) limit greatest(0, coalesce(p_samples, 10))) x)
  )
  from d
$$;

-- Repairs up to p_limit rows as batch p_batch and journals every field it
-- changes. Rows are locked, the write is compare-and-swap on md.Event and
-- source_tournament_id, and updated_at is kept: triggers are off for this
-- transaction only (session_replication_role), so `event` is set here as
-- usa_set_filter_columns sets it. A second run finds nothing to change.
create or replace function public.saved_event_repair_run(
  p_batch integer, p_limit integer default 200)
returns jsonb language plpgsql set search_path = '' as $$
declare
  r record;
  v_new_cg jsonb;
  v_new_sti text;
  v_new_col text;
  v_rule text;
  v_rows integer := 0;
  v_fields integer := 0;
  v_hashes integer := 0;
  v_n integer;
begin
  if p_batch is null or p_batch < 1 then
    raise exception 'a batch number is required';
  end if;
  if exists (select 1 from public.saved_analysis_event_repairs where batch = p_batch) then
    raise exception 'batch % is already in the journal', p_batch;
  end if;
  set local session_replication_role = replica;
  set local lock_timeout = '3s';

  for r in
    select s.id, s.chess_game, s.event, s.source_tournament_id
    from public.user_saved_analyses s
    where ((s.chess_game -> 'md' ->> 'Event') like '%:%'
           or s.source_tournament_id like '%:%')
      and (public.usa_normalize_saved_event(s.chess_game) is distinct from s.chess_game
           or public.usa_normalize_source_tournament_id(
                s.source_tournament_id, s.chess_game -> 'md')
              is distinct from s.source_tournament_id)
    order by s.id
    limit greatest(1, least(coalesce(p_limit, 200), 500))
    for update of s skip locked
  loop
    v_new_cg := public.usa_normalize_saved_event(r.chess_game);
    v_new_sti := public.usa_normalize_source_tournament_id(
      r.source_tournament_id, r.chess_game -> 'md');
    v_new_col := nullif(trim(coalesce(v_new_cg -> 'md' ->> 'Event', '')), '');
    v_rule := public.saved_event_repair_rule(r.chess_game -> 'md', r.source_tournament_id);

    update public.user_saved_analyses s
    set chess_game = case
          when v_new_cg is distinct from r.chess_game
            then jsonb_set(s.chess_game, '{md,Event}', v_new_cg -> 'md' -> 'Event')
          else s.chess_game end,
        event = case
          when v_new_cg is distinct from r.chess_game then v_new_col
          else s.event end,
        source_tournament_id = v_new_sti
    where s.id = r.id
      and (s.chess_game -> 'md' ->> 'Event') is not distinct from (r.chess_game -> 'md' ->> 'Event')
      and s.source_tournament_id is not distinct from r.source_tournament_id;
    get diagnostics v_n = row_count;
    continue when v_n = 0;
    v_rows := v_rows + 1;

    if v_new_cg is distinct from r.chess_game then
      insert into public.saved_analysis_event_repairs
        (analysis_id, field, old_value, new_value, rule, batch)
      values (r.id, 'md.Event', r.chess_game -> 'md' ->> 'Event',
              v_new_cg -> 'md' ->> 'Event', v_rule, p_batch);
      v_fields := v_fields + 1;
      if r.event is distinct from v_new_col then
        insert into public.saved_analysis_event_repairs
          (analysis_id, field, old_value, new_value, rule, batch)
        values (r.id, 'event', r.event, v_new_col, v_rule, p_batch);
        v_fields := v_fields + 1;
      end if;
      -- A finished like the job may finish again: its hash follows the row.
      update public.user_saved_analysis_live_finishes l
      set written_hash = md5(v_new_cg::text)
      where l.analysis_id = r.id
        and l.written_hash = md5(r.chess_game::text);
      if found then
        insert into public.saved_analysis_event_repairs
          (analysis_id, field, old_value, new_value, rule, batch)
        values (r.id, 'live_finish.written_hash', md5(r.chess_game::text),
                md5(v_new_cg::text), v_rule, p_batch);
        v_fields := v_fields + 1;
        v_hashes := v_hashes + 1;
      end if;
    end if;
    if v_new_sti is distinct from r.source_tournament_id then
      insert into public.saved_analysis_event_repairs
        (analysis_id, field, old_value, new_value, rule, batch)
      values (r.id, 'source_tournament_id', r.source_tournament_id, v_new_sti,
              v_rule, p_batch);
      v_fields := v_fields + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'batch', p_batch, 'rows', v_rows, 'journal_rows', v_fields,
    'written_hashes', v_hashes);
end;
$$;

-- Puts batch p_batch back from the journal, field by field, only where the
-- field still holds what the repair wrote. updated_at is kept.
create or replace function public.saved_event_repair_revert(p_batch integer)
returns jsonb language plpgsql set search_path = '' as $$
declare
  j record;
  v_reverted integer := 0;
  v_skipped integer := 0;
begin
  set local session_replication_role = replica;
  set local lock_timeout = '3s';
  for j in
    select * from public.saved_analysis_event_repairs
    where batch = p_batch and reverted_at is null
    order by id desc
    for update
  loop
    if j.field = 'md.Event' then
      update public.user_saved_analyses s
      set chess_game = jsonb_set(s.chess_game, '{md,Event}', to_jsonb(j.old_value))
      where s.id = j.analysis_id and s.chess_game -> 'md' ->> 'Event' = j.new_value;
    elsif j.field = 'event' then
      update public.user_saved_analyses s
      set event = j.old_value
      where s.id = j.analysis_id and s.event is not distinct from j.new_value;
    elsif j.field = 'source_tournament_id' then
      update public.user_saved_analyses s
      set source_tournament_id = j.old_value
      where s.id = j.analysis_id
        and s.source_tournament_id is not distinct from j.new_value;
    elsif j.field = 'live_finish.written_hash' then
      update public.user_saved_analysis_live_finishes l
      set written_hash = j.old_value
      where l.analysis_id = j.analysis_id and l.written_hash = j.new_value;
    end if;
    if found then
      update public.saved_analysis_event_repairs set reverted_at = now() where id = j.id;
      v_reverted := v_reverted + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;
  return jsonb_build_object('batch', p_batch, 'reverted', v_reverted, 'skipped', v_skipped);
end;
$$;

revoke execute on function public.saved_event_repair_rule(jsonb, text)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_event_repair_preview(integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_event_repair_run(integer, integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_event_repair_revert(integer)
  from public, anon, authenticated, service_role;

commit;
