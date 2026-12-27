-- Puts PGN files uploaded before the apps kept a file's order (Trello #1584)
-- back into that order.
--
-- PREPARED, NOT APPROVED. This is not a migration and must not become one. It
-- refuses to install, to plan or to change a row unless the session says so
-- first, and that takes the owner's yes for the rule being run, outside live
-- events:
--
--   set saved_file_order.approved = 'yes';
--
-- Until the apps' fix every request of 200 or 250 games shared one created_at.
-- Two rules find a game's place in its file:
--
--   index  chess_game->>'id' holds it: "imported_17", "imported_<hash>_17".
--   disk   "local_<hash>" holds none (the installed desktop app's local
--          files). Only the order of the rows on disk is left. It is close to
--          the file's but not certain, and it fades as rows change.
--
-- A game's new created_at is its file's last created_at minus one microsecond
-- per place, what the apps write now. updated_at follows only on rows nobody
-- changed since. Nothing else is touched, and the plan keeps the old times.
--
-- Left alone: games saved one by one, files the apps already order, games
-- saved from ChessEver or from My Prep (that list was newest first on purpose),
-- and, by index, every upload in which one request holds two files: both count
-- from 0, so places alone would mix them.
--
-- Published books are snapshots and do not change. The next time an owner
-- refreshes a book's games, its source reads as changed and the book is
-- imported once more, in the file's order. People following a shared database
-- see the new order at once.
--
-- A run changes whole databases, one after another in one transaction, and
-- locks only their games. On a scratch copy of 104,700 games with production's
-- 22 indexes the largest database (23,354 games) took 5.2 s and wrote 240 MB
-- of log, its undo 5.7 s. Open apps of these owners reload their list.
--
--   select * from saved_file_order_prepare('index');   -- plans, counts
--   select saved_file_order_run('index', 1, 5000);     -- until databases = 0
--   select saved_file_order_revert(1);

begin;
set local lock_timeout = '3s';

create or replace function pg_temp.saved_file_order_approved()
returns void language plpgsql as $$
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
end;
$$;
select pg_temp.saved_file_order_approved();

create table if not exists public.saved_file_order_repairs (
  analysis_id uuid primary key,
  rule text not null,
  folder_id uuid not null,
  file_no bigint not null,
  place bigint not null,
  old_created_at timestamptz not null,
  new_created_at timestamptz not null,
  old_updated_at timestamptz not null,
  new_updated_at timestamptz not null,
  batch integer
);
create index if not exists saved_file_order_repairs_open
  on public.saved_file_order_repairs (rule, folder_id) where batch is null;
alter table public.saved_file_order_repairs enable row level security;
revoke all on public.saved_file_order_repairs from public, anon, authenticated;

-- Every game that belongs to an uploaded file, with its place there. Reads
-- only.
create or replace function public.saved_file_order_plan(
  p_rule text, p_folder uuid default null
)
returns table (
  analysis_id uuid, folder_id uuid, file_no bigint, place bigint,
  old_created_at timestamptz, new_created_at timestamptz,
  old_updated_at timestamptz, new_updated_at timestamptz
) language sql stable set search_path = '' as $$
  -- plan:start
  with shared as (
    -- Databases with at least one request of several games.
    select distinct t.folder_id from (
      select s.folder_id from public.user_saved_analyses s
      where s.source_game_id is null
      group by s.folder_id, s.created_at having count(*) > 1) t
  ), candidate as (
    select s.id, s.folder_id, s.created_at, s.updated_at, s.ctid as spot,
           s.chess_game ->> 'id' as game_id
    from public.user_saved_analyses s
    where s.source_game_id is null
      and s.folder_id in (select folder_id from shared)
      and (p_folder is null or s.folder_id = p_folder)
  ), game as (
    select c.*,
           case when p_rule = 'index' then substring(
             c.game_id from '^imported_(?:[0-9a-f]{8}_)?([0-9]{1,8})$')::bigint
           end as idx
    from candidate c
    where case p_rule
      when 'index' then c.game_id ~ '^imported_([0-9a-f]{8}_)?[0-9]{1,8}$'
      when 'disk' then c.game_id ~ '^local_'
      else false end
  ), spots as (
    -- Where the places below and from each place of a request lie on disk.
    select g.folder_id, g.created_at,
           g.idx - lag(g.idx) over up as step, min(g.idx) over up as lo,
           avg(g.disk) over (up groups between unbounded preceding and 1 preceding) as below,
           avg(g.disk) over (up groups between current row and unbounded following) as above
    from (select *, (spot::text::point)[0]::bigint * 65536
                    + (spot::text::point)[1]::bigint as disk
          from game where idx is not null) g
    window up as (partition by g.folder_id, g.created_at order by g.idx)
  ), torn as (
    -- The end of one file and the start of the next: a hole in the places,
    -- counted from the start again below it, and the upper part written first.
    select distinct folder_id, created_at from spots
    where step > 1 and lo < 50 and above < below
  ), request as (
    select g.folder_id, g.created_at, count(*) as n,
           min(g.idx) as lo, max(g.idx) as hi,
           -- One place held by different games: two files. The same game twice
           -- (one upload into a folder and its database) is not. An id without
           -- a hash cannot tell, so there any repeat counts.
           p_rule = 'index' and (
             count(distinct g.idx) < count(distinct g.game_id)
             or (bool_or(g.game_id ~ '^imported_[0-9]+$')
                 and count(distinct g.idx) < count(*))) as mixed
    from game g group by 1, 2
  ), sequence as (
    select r.*, r.mixed or t.folder_id is not null as unsafe,
           r.created_at - lag(r.created_at) over w as since,
           lead(r.created_at) over w - r.created_at as until,
           lag(r.n) over w as before_n, lag(r.hi) over w as before_hi
    from request r
    left join torn t using (folder_id, created_at)
    window w as (partition by r.folder_id order by r.created_at)
  ), step as (
    select s.*,
           case when s.since is null or s.since > interval '2 minutes'
                then 1 else 0 end as new_burst,
           case
             when s.since is null or s.since > interval '2 minutes' then 1
             -- A lone game is a file's last request only when nothing follows
             -- within a millisecond: the apps' new uploads are such rows.
             when s.n = 1 and (s.since < interval '1 millisecond'
                               or coalesce(s.until < interval '1 millisecond', false)) then 1
             when p_rule = 'index' then case
               when s.n = 1 and s.lo = s.before_hi + 1 then 0
               when s.n > 1 and s.lo > s.before_hi then 0
               when s.n > 1 and s.lo = s.before_hi and s.hi > s.lo then 0
               else 1 end
             -- Requests of 200 or 250, then what was left.
             when s.before_n in (200, 250) and s.n <= s.before_n then 0
             else 1 end as new_file
    from sequence s
  ), numbered as (
    select s.*,
           sum(s.new_burst) over w as burst,
           sum(s.new_file) over w as file_no
    from step s
    window w as (partition by s.folder_id order by s.created_at)
  ), checked as (
    -- Two files in one request spoil the whole upload around it.
    select n.*, bool_or(n.unsafe) over (partition by n.folder_id, n.burst) as skip,
           max(n.n) over (partition by n.folder_id, n.file_no) as largest,
           max(n.created_at) over (partition by n.folder_id, n.file_no) as file_time
    from numbered n
  ), placed as (
    select g.id, g.folder_id, c.file_no, c.file_time, g.created_at, g.updated_at,
           row_number() over (
             partition by g.folder_id, c.file_no
             order by g.idx, g.created_at, g.spot) - 1 as place
    from game g
    join checked c using (folder_id, created_at)
    where not c.skip and c.largest > 1
  )
  select p.id, p.folder_id, p.file_no, p.place, p.created_at,
         p.file_time - p.place * interval '1 microsecond',
         p.updated_at,
         case when p.updated_at = p.created_at
              then p.file_time - p.place * interval '1 microsecond'
              else p.updated_at end
  from placed p
  -- plan:end
$$;

-- Stores the plan, so that running it reads no games and holds locks briefly.
-- p_folder plans one database: the largest take a minute to read.
create or replace function public.saved_file_order_prepare(
  p_rule text, p_folder uuid default null
)
returns table (databases bigint, files bigint, games bigint)
language plpgsql set search_path = '' as $$
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
  insert into public.saved_file_order_repairs
    (analysis_id, rule, folder_id, file_no, place, old_created_at,
     new_created_at, old_updated_at, new_updated_at)
  select p.analysis_id, p_rule, p.folder_id, p.file_no, p.place, p.old_created_at,
         p.new_created_at, p.old_updated_at, p.new_updated_at
  from public.saved_file_order_plan(p_rule, p_folder) p
  on conflict (analysis_id) do nothing;
  return query
    select count(distinct r.folder_id), count(distinct (r.folder_id, r.file_no)), count(*)
    from public.saved_file_order_repairs r
    where r.rule = p_rule and r.batch is null;
end;
$$;

-- Repairs whole databases until at least p_rows games are done.
create or replace function public.saved_file_order_run(
  p_rule text, p_batch integer, p_rows integer default 5000
) returns jsonb language plpgsql set search_path = '' as $$
declare
  v_folder uuid;
  v_n integer;
  v_rows integer := 0;
  v_databases integer := 0;
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
  -- Keeps updated_at, and queues no notifications for the change.
  set local session_replication_role = replica;
  set local lock_timeout = '3s';
  for v_folder in
    select distinct r.folder_id from public.saved_file_order_repairs r
    where r.rule = p_rule and r.batch is null
  loop
    exit when v_rows >= p_rows;
    -- A game deleted since is gone, one changed since keeps its change time.
    update public.user_saved_analyses s
    set created_at = r.new_created_at,
        updated_at = case when s.updated_at = r.old_updated_at
                          then r.new_updated_at else s.updated_at end
    from public.saved_file_order_repairs r
    where r.analysis_id = s.id and r.rule = p_rule and r.folder_id = v_folder
      and r.batch is null and s.created_at = r.old_created_at;
    get diagnostics v_n = row_count;
    update public.saved_file_order_repairs r set batch = p_batch
    where r.rule = p_rule and r.folder_id = v_folder and r.batch is null;
    v_rows := v_rows + v_n;
    v_databases := v_databases + 1;
  end loop;
  return jsonb_build_object(
    'batch', p_batch, 'databases', v_databases, 'games', v_rows);
end;
$$;

-- Puts a batch back; games changed since keep their change time.
create or replace function public.saved_file_order_revert(p_batch integer)
returns integer language plpgsql set search_path = '' as $$
declare v_n integer;
begin
  set local session_replication_role = replica;
  set local lock_timeout = '3s';
  update public.user_saved_analyses s
  set created_at = r.old_created_at,
      updated_at = case when s.updated_at = r.new_updated_at
                        then r.old_updated_at else s.updated_at end
  from public.saved_file_order_repairs r
  where r.analysis_id = s.id and r.batch = p_batch
    and s.created_at = r.new_created_at;
  get diagnostics v_n = row_count;
  update public.saved_file_order_repairs set batch = null where batch = p_batch;
  return v_n;
end;
$$;

revoke execute on function public.saved_file_order_plan(text, uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_prepare(text, uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_run(text, integer, integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_revert(integer)
  from public, anon, authenticated, service_role;

commit;
