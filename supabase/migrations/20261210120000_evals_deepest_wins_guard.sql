-- Deepest-wins guard for public.evals (live-eval contract section 8,
-- /Users/berkay/projects/_hubs/chessever/contracts/live-eval-contract.md).
--
-- Why: phones write their own local Stockfish results into this shared
-- table, and the table mixed shallow noisy rows with deep ones (Game 13 of
-- the World Championship, 2026-12-10: rows at depth 20-50 scoring -97..0
-- for one position). The guard makes the deepest row for a position win at
-- write time: a client write that is no deeper than a stored row with at
-- least as many lines is silently dropped, a client can never touch a
-- server-written row, and no update can make a row shallower.
--
-- Additive only: no rows deleted, no columns dropped. Mobile's
-- EvalRepository.upsert reads .maybeSingle() since this guard landed, so a
-- dropped insert/update returns the stored row instead of throwing.
-- Existing dominated rows stay put until Berkay approves a cleanup.

-- 1. Mark who wrote a row. Phones insert without the column -> 'client';
--    the live writer inserts source='server' with the service key.
alter table public.evals add column if not exists source text not null default 'client';
-- Backfill the live writer's rows written before this column existed.
update public.evals set source = 'server'
 where source = 'client' and pvs->0->>'source' = 'chessever-live';

-- 2. One server row per position, so the writer can upsert idempotently.
--    Guarded: if duplicate server rows pre-exist the index creation fails
--    with a notice instead of aborting the migration; dedupe comes first.
do $$
begin
  begin
    create unique index if not exists evals_one_server_row
      on public.evals (position_id) where source = 'server';
  exception when unique_violation then
    raise notice 'evals_one_server_row skipped: duplicate server rows exist for a position';
  end;
end $$;

-- 3. Read path: deepest first, then most lines.
create index if not exists evals_position_depth
  on public.evals (position_id, depth desc, pvs_count desc);

-- 4. Guard: a client insert that is no deeper than an existing row with at
--    least as many lines is dropped. A client may never touch a server row,
--    and an update may never make a row shallower (or narrower at the same
--    depth). The service role (the live writer) may only deepen.
create or replace function public.evals_deepest_wins_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  new_lines int := coalesce(
    new.pvs_count,
    case when jsonb_typeof(coalesce(new.pvs, '[]'::jsonb)) = 'array'
         then jsonb_array_length(new.pvs) else 0 end);
  old_lines int;
begin
  if auth.role() = 'service_role' then
    if tg_op = 'UPDATE' and new.depth < old.depth then return null; end if;
    return new;
  end if;
  new.source := 'client';                       -- clients cannot claim 'server'
  if tg_op = 'UPDATE' then
    if old.source = 'server' then return null; end if;
    if new.depth < old.depth then return null; end if;
    old_lines := coalesce(
      old.pvs_count,
      case when jsonb_typeof(coalesce(old.pvs, '[]'::jsonb)) = 'array'
           then jsonb_array_length(old.pvs) else 0 end);
    if new.depth = old.depth and new_lines < old_lines then return null; end if;
  end if;
  if exists (
    select 1 from public.evals e
     where e.position_id = new.position_id
       and e.id is distinct from new.id
       and e.depth >= new.depth
       and coalesce(e.pvs_count, jsonb_array_length(coalesce(e.pvs, '[]'::jsonb))) >= new_lines
  ) then
    return null;                                -- silently ignore the shallower write
  end if;
  return new;
end $$;

drop trigger if exists evals_deepest_wins_guard on public.evals;
create trigger evals_deepest_wins_guard
  before insert or update on public.evals
  for each row execute function public.evals_deepest_wins_guard();

-- 5. RLS: clients may not update server rows (belt and braces with the trigger).
drop policy if exists regular_users_update_evals on public.evals;
create policy regular_users_update_evals on public.evals for update to authenticated
  using ((select coalesce((auth.jwt()->>'is_anonymous')::boolean, false)) is false and source <> 'server')
  with check ((select coalesce((auth.jwt()->>'is_anonymous')::boolean, false)) is false and source <> 'server');
