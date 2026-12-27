-- Puts PGN files uploaded before the apps kept a file's order (Trello #1584)
-- back into that order. NOT part of the migrations: run by hand, with the
-- owner's yes, outside live events.
--
-- Until then every request of up to 250 games shared one created_at. The
-- games' place in the file survives in chess_game->>'id' ("imported_17",
-- "imported_<hash>_17", "prep:mine-...:17"). Where it does not ("local_<hash>",
-- the installed desktop app's local files) only the order of the rows on disk
-- is left. That order is close to the file's but not certain, so it is its own
-- rule and runs only when asked for.
--
-- A game's new created_at is its file's last created_at minus one microsecond
-- per place, what the apps write now. updated_at follows only on rows nobody
-- changed since. Nothing else is touched, and the journal holds the old times.
--
--   select * from saved_file_order_preview('index');       -- counts only
--   select saved_file_order_run('index', 1, 5000);         -- until rows = 0
--   select saved_file_order_revert(1);

begin;
set local lock_timeout = '3s';

create table if not exists public.saved_file_order_repairs (
  analysis_id uuid primary key,
  batch integer not null,
  rule text not null,
  old_created_at timestamptz not null,
  new_created_at timestamptz not null,
  old_updated_at timestamptz not null,
  new_updated_at timestamptz not null,
  repaired_at timestamptz not null default now()
);
alter table public.saved_file_order_repairs enable row level security;
revoke all on public.saved_file_order_repairs from public, anon, authenticated;

-- Every game that belongs to an uploaded file, with its place there.
-- p_folder limits the work to one database.
create or replace function public.saved_file_order_plan(
  p_rule text, p_folder uuid default null
) returns table (
  analysis_id uuid, folder_id uuid, file_no bigint, place bigint,
  old_created_at timestamptz, new_created_at timestamptz,
  old_updated_at timestamptz, new_updated_at timestamptz
) language sql stable set search_path = '' as $$
  with candidate as (
    select s.id, s.folder_id, s.created_at, s.updated_at, s.ctid as spot,
           s.chess_game ->> 'id' as game_id
    from public.user_saved_analyses s
    where s.source_game_id is null
      and (p_folder is null or s.folder_id = p_folder)
  ), game as (
    select c.*,
           case when p_rule = 'index' then
             substring(c.game_id from
               '^(?:imported_(?:[0-9a-f]{8}_)?|prep:mine-.*:)([0-9]{1,8})$')::bigint
           end as idx
    from candidate c
    where case p_rule
      when 'index' then c.game_id ~ '^(imported_([0-9a-f]{8}_)?|prep:mine-.*:)[0-9]{1,8}$'
      when 'disk' then c.game_id ~ '^local_'
      else false end
  ), request as (
    select g.folder_id, g.created_at, min(g.idx) as lo, max(g.idx) as hi,
           count(*) as n
    from game g group by 1, 2
  ), request_step as (
    -- A request goes on with the file of the one before when it follows within
    -- two minutes and, by index, counts on; by disk, when that one was full.
    select r.*,
           case when r.created_at - lag(r.created_at) over w < interval '2 minutes'
                 and case p_rule
                   when 'index' then r.lo > lag(r.hi) over w
                     or (r.lo = lag(r.hi) over w and r.hi > r.lo)
                   else lag(r.n) over w = 250 end
                then 0 else 1 end as starts
    from request r
    window w as (partition by r.folder_id order by r.created_at)
  ), request_file as (
    select q.*, sum(q.starts) over (
             partition by q.folder_id order by q.created_at) as file_no
    from request_step q
  ), placed as (
    select g.id, g.folder_id, f.file_no, g.created_at, g.updated_at,
           max(g.created_at) over file as file_time,
           row_number() over (
             partition by g.folder_id, f.file_no
             order by g.idx, g.created_at, g.spot) - 1 as place,
           count(*) over file as games
    from game g
    join request_file f using (folder_id, created_at)
    window file as (partition by g.folder_id, f.file_no)
  )
  select p.id, p.folder_id, p.file_no, p.place, p.created_at,
         p.file_time - p.place * interval '1 microsecond',
         p.updated_at,
         case when p.updated_at = p.created_at
              then p.file_time - p.place * interval '1 microsecond'
              else p.updated_at end
  from placed p
  where p.games > 1
    -- Files the apps already keep in order have a time per game.
    and exists (
      select 1 from request r
      where r.folder_id = p.folder_id and r.created_at = p.created_at and r.n > 1);
$$;

create or replace function public.saved_file_order_preview(p_rule text)
returns table (databases bigint, files bigint, games bigint, moved bigint)
language sql stable set search_path = '' as $$
  select count(distinct folder_id), count(distinct (folder_id, file_no)),
         count(*), count(*) filter (where new_created_at <> old_created_at)
  from public.saved_file_order_plan(p_rule);
$$;

-- Repairs whole databases until about p_rows rows are done.
create or replace function public.saved_file_order_run(
  p_rule text, p_batch integer, p_rows integer default 5000
) returns jsonb language plpgsql set search_path = '' as $$
declare
  v_folder uuid;
  v_n integer;
  v_rows integer := 0;
  v_databases integer := 0;
begin
  -- Keeps updated_at, and sends no notifications for the change.
  set local session_replication_role = replica;
  set local lock_timeout = '3s';
  for v_folder in
    select s.folder_id
    from public.user_saved_analyses s
    where s.source_game_id is null
      and not exists (select 1 from public.saved_file_order_repairs j
                      where j.analysis_id = s.id)
    group by s.folder_id, s.created_at having count(*) > 1
  loop
    exit when v_rows >= p_rows;
    insert into public.saved_file_order_repairs
      (analysis_id, batch, rule, old_created_at, new_created_at,
       old_updated_at, new_updated_at)
    select analysis_id, p_batch, p_rule, old_created_at, new_created_at,
           old_updated_at, new_updated_at
    from public.saved_file_order_plan(p_rule, v_folder)
    on conflict (analysis_id) do nothing;

    update public.user_saved_analyses s
    set created_at = j.new_created_at, updated_at = j.new_updated_at
    from public.saved_file_order_repairs j
    where j.analysis_id = s.id and s.folder_id = v_folder
      and j.batch = p_batch
      and s.created_at = j.old_created_at and s.updated_at = j.old_updated_at
      and (s.created_at, s.updated_at)
          is distinct from (j.new_created_at, j.new_updated_at);
    get diagnostics v_n = row_count;
    v_rows := v_rows + v_n;
    if v_n > 0 then v_databases := v_databases + 1; end if;
  end loop;
  return jsonb_build_object(
    'batch', p_batch, 'databases', v_databases, 'rows', v_rows);
end;
$$;

-- Puts a batch back; rows changed since keep their change time.
create or replace function public.saved_file_order_revert(p_batch integer)
returns integer language plpgsql set search_path = '' as $$
declare v_n integer;
begin
  set local session_replication_role = replica;
  set local lock_timeout = '3s';
  update public.user_saved_analyses s
  set created_at = j.old_created_at,
      updated_at = case when s.updated_at = j.new_updated_at
                        then j.old_updated_at else s.updated_at end
  from public.saved_file_order_repairs j
  where j.analysis_id = s.id and j.batch = p_batch
    and s.created_at = j.new_created_at;
  get diagnostics v_n = row_count;
  delete from public.saved_file_order_repairs where batch = p_batch;
  return v_n;
end;
$$;

revoke execute on function public.saved_file_order_plan(text, uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_preview(text)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_run(text, integer, integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_revert(integer)
  from public, anon, authenticated, service_role;

commit;
