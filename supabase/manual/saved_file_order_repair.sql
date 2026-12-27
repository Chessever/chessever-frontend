-- Puts PGN files uploaded before the apps kept a file's order (Trello #1584)
-- back into that order, where that order is certain.
--
-- PREPARED, NOT APPROVED. This is not a migration and must not become one. It
-- refuses to install, to plan, to change a row or to undo unless the session
-- says so first, and that takes the owner's yes for the rule being run,
-- outside live events:
--
--   set saved_file_order.approved = 'yes';
--
-- Until the apps' fix every request of 200 or 250 games shared one created_at.
-- Two rules find a game's place in its file:
--
--   index  chess_game->>'id' holds it: "imported_17", "imported_<hash>_17".
--   disk   "local_<hash>" holds none (the installed desktop app's local
--          files). The order of the rows on disk stands in for it, and only
--          while no row of the upload was ever written again.
--
-- The unit is one upload: an account's requests that follow each other within
-- ten seconds, over all its databases. saved_file_order_judge says for each
-- why it is left out, or null when all of this holds:
--
--   * nothing but this rule's games was saved in between, and none of them is
--     already in order (times less than a millisecond apart);
--   * every request but the last was full, and nothing follows a full last one
--     within two minutes;
--   * index: places start at 0 and run on from request to request, one game
--     per place, with next to none missing;
--   * disk: one database, and every request as its one transaction wrote it.
--
-- One failed test leaves the whole upload as it is.
--
-- A game's new created_at is its upload's last created_at minus one
-- microsecond per place, what the apps write now. updated_at follows only on
-- rows nobody changed since. Nothing else is touched, and the plan keeps the
-- old times.
--
-- Published books are snapshots and do not change. The next time an owner
-- refreshes a book's games, its source reads as changed and the book is
-- imported once more, in the file's order. People following a shared database
-- see the new order at once.
--
--   select * from saved_file_order_count('index');     -- reads only
--   select saved_file_order_prepare('index');          -- replaces an open plan
--   select saved_file_order_run('index', 1, 5000);     -- until uploads = 0
--   select saved_file_order_revert(1);

begin;
set local lock_timeout = '3s';

create or replace function pg_temp.approved() returns void
language plpgsql as $$
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
end;
$$;
select pg_temp.approved();

create table if not exists public.saved_file_order_repairs (
  analysis_id uuid primary key,
  rule text not null,
  user_id uuid not null,
  upload timestamptz not null,
  old_created_at timestamptz not null,
  new_created_at timestamptz not null,
  old_updated_at timestamptz not null,
  new_updated_at timestamptz not null,
  batch integer
);
create index if not exists saved_file_order_repairs_open
  on public.saved_file_order_repairs (rule, user_id, upload) where batch is null;
alter table public.saved_file_order_repairs enable row level security;
revoke all on public.saved_file_order_repairs from public, anon, authenticated;

-- Every game of every upload that has equal times, with the reason why the
-- upload is left out, or null. Reads only. p_user judges one account.
create or replace function public.saved_file_order_judge(
  p_rule text, p_user uuid default null
) returns table (
  analysis_id uuid, user_id uuid, upload timestamptz, left_out text,
  old_created_at timestamptz, new_created_at timestamptz,
  old_updated_at timestamptz, new_updated_at timestamptz
) language sql stable set search_path = '' as $$
  -- judge:start
  with account as (
    select distinct t.user_id from (
      select s.user_id from public.user_saved_analyses s
      where s.source_game_id is null
      group by s.user_id, s.created_at having count(*) > 1) t
    where p_user is null or t.user_id = p_user
  ), read as (
    select s.id, s.user_id, s.folder_id, s.created_at, s.updated_at,
           s.ctid as spot, s.xmin::text as version,
           case when s.source_game_id is null then s.chess_game ->> 'id' end as game_id
    from public.user_saved_analyses s
    where s.user_id in (select a.user_id from account a)
  ), game as (
    select r.*,
           case when r.game_id ~ '^imported_([0-9a-f]{8}_)?[0-9]{1,8}$' then 'index'
                when r.game_id ~ '^local_' then 'disk'
                else 'other' end as kind,
           substring(r.game_id from
             '^imported_(?:[0-9a-f]{8}_)?([0-9]{1,8})$')::integer as place
    from read r
  ), request as (
    select g.user_id, g.created_at, count(*) as n,
           min(g.kind) as kind, min(g.kind) <> max(g.kind) as kinds,
           min(g.place) as lo, max(g.place) as hi,
           count(distinct g.place) as places,
           count(distinct g.version) as versions
    from game g group by 1, 2
  ), spaced as (
    select r.*,
           r.created_at - lag(r.created_at) over w as since,
           lead(r.created_at) over w - r.created_at as until
    from request r window w as (partition by r.user_id order by r.created_at)
  ), numbered as (
    select s.*, count(*) filter (
             where s.since is null or s.since > interval '10 seconds')
             over (partition by s.user_id order by s.created_at) as upload_no
    from spaced s
  ), linked as (
    select n.*,
           coalesce(n.until > interval '10 seconds', true) as is_last,
           first_value(n.n) over w as first_n,
           lag(n.hi) over w as before_hi
    from numbered n
    window w as (partition by n.user_id, n.upload_no order by n.created_at)
  ), measured as (
    -- The places a request ought to hold and does not.
    select l.*,
           l.hi - coalesce(l.before_hi, -1) - l.places
             + case when l.lo = l.before_hi then 1 else 0 end as missing
    from linked l
  ), held as (
    -- One place, one game. An id without a hash cannot tell two files apart,
    -- so there a place may appear only once.
    select m.user_id, m.upload_no,
           count(*) > count(distinct g.place) as repeats,
           count(distinct g.place) < count(distinct g.game_id)
             or (bool_or(g.game_id ~ '^imported_[0-9]+$')
                 and count(*) > count(distinct g.place)) as two_files,
           count(distinct g.folder_id) as databases
    from measured m join game g using (user_id, created_at)
    group by 1, 2
  ), upload as (
    select m.user_id, m.upload_no, min(m.created_at) as started,
           max(m.created_at) as ended, sum(m.n) as games,
           bool_or(m.kind = p_rule) as ours, max(m.n) as largest,
           case
             when bool_or(m.since < interval '1 millisecond'
                          or m.until < interval '1 millisecond')
               then 'already in order, or a new upload beside it'
             when bool_or(m.kinds or m.kind <> p_rule)
               then 'other games saved in between'
             when bool_or(m.is_last and m.n in (200, 250)
                          and m.until < interval '2 minutes')
               then 'may go on after a pause'
             when p_rule = 'index' then case
               when bool_or(h.two_files) then 'two files in it'
               when min(m.lo) <> 0 then 'does not start at 0'
               when bool_or(m.lo < m.before_hi
                            or (m.lo = m.before_hi and not h.repeats))
                 then 'places do not run on'
               when bool_or(m.n > 250 or (not m.is_last and case
                      when h.repeats then m.n <> 250
                      else m.n + m.missing < 250 end))
                 then 'a request was not full'
               when sum(m.missing) > greatest(2, sum(m.n) / 50)
                 then 'too many places missing'
               end
             when bool_or(h.databases > 1) then 'saved into several databases'
             when bool_or(m.versions > 1) then 'a game was changed since'
             when bool_or(not m.is_last
                          and (m.n not in (200, 250) or m.n <> m.first_n))
               or max(m.n) > max(m.first_n)
               then 'a request was not full'
           end as left_out
    from measured m join held h using (user_id, upload_no)
    group by 1, 2
  ), judged as (
    select g.id, g.user_id, u.started, u.ended, u.left_out,
           g.created_at, g.updated_at,
           row_number() over (
             partition by u.user_id, u.upload_no
             order by g.place, g.created_at, g.spot) - 1 as nth
    from upload u
    join measured m using (user_id, upload_no)
    join game g on g.user_id = m.user_id and g.created_at = m.created_at
    where u.ours and u.largest > 1
  )
  select j.id, j.user_id, j.started, j.left_out, j.created_at,
         j.ended - j.nth * interval '1 microsecond', j.updated_at,
         case when j.updated_at = j.created_at
              then j.ended - j.nth * interval '1 microsecond'
              else j.updated_at end
  from judged j
  -- judge:end
$$;

create or replace function public.saved_file_order_count(p_rule text)
returns table (outcome text, uploads bigint, games bigint)
language sql stable set search_path = '' as $$
  select coalesce(j.left_out, 'certain'), count(distinct (j.user_id, j.upload)), count(*)
  from public.saved_file_order_judge(p_rule) j group by 1 order by 3 desc;
$$;

-- Stores the plan for what is certain, in place of an open one. Accounts that
-- saved anything in the last ten minutes wait for the next plan. p_user plans
-- one account: the largest take most of a minute to read.
create or replace function public.saved_file_order_prepare(
  p_rule text, p_user uuid default null
) returns jsonb language plpgsql set search_path = '' as $$
declare v_games integer;
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
  delete from public.saved_file_order_repairs r
  where r.rule = p_rule and r.batch is null
    and (p_user is null or r.user_id = p_user);
  insert into public.saved_file_order_repairs
    (analysis_id, rule, user_id, upload, old_created_at, new_created_at,
     old_updated_at, new_updated_at)
  select j.analysis_id, p_rule, j.user_id, j.upload, j.old_created_at,
         j.new_created_at, j.old_updated_at, j.new_updated_at
  from public.saved_file_order_judge(p_rule, p_user) j
  where j.left_out is null
    and not exists (
      select 1 from public.user_saved_analyses s
      where s.user_id = j.user_id and s.created_at > now() - interval '10 minutes');
  get diagnostics v_games = row_count;
  return jsonb_build_object('games', v_games);
end;
$$;

-- Repairs whole uploads until at least p_rows games are done.
create or replace function public.saved_file_order_run(
  p_rule text, p_batch integer, p_rows integer default 5000
) returns jsonb language plpgsql set search_path = '' as $$
declare
  v_upload record;
  v_n integer;
  v_games integer := 0;
  v_uploads integer := 0;
  v_changed integer := 0;
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
  -- Keeps updated_at, and queues no notifications for the change.
  set local session_replication_role = replica;
  set local lock_timeout = '3s';
  for v_upload in
    select r.user_id, r.upload, count(*) as games
    from public.saved_file_order_repairs r
    where r.rule = p_rule and r.batch is null
    group by 1, 2 order by 1, 2
  loop
    exit when v_games >= p_rows;
    update public.user_saved_analyses s
    set created_at = r.new_created_at,
        updated_at = case when s.updated_at = r.old_updated_at
                          then r.new_updated_at else s.updated_at end
    from public.saved_file_order_repairs r
    where r.analysis_id = s.id and r.rule = p_rule and r.batch is null
      and r.user_id = v_upload.user_id and r.upload = v_upload.upload
      and s.created_at = r.old_created_at;
    get diagnostics v_n = row_count;
    update public.saved_file_order_repairs r set batch = p_batch
    where r.rule = p_rule and r.batch is null
      and r.user_id = v_upload.user_id and r.upload = v_upload.upload;
    v_games := v_games + v_n;
    v_uploads := v_uploads + 1;
    -- Games removed since the plan was made.
    v_changed := v_changed + v_upload.games - v_n;
  end loop;
  return jsonb_build_object('batch', p_batch, 'uploads', v_uploads,
    'games', v_games, 'gone_since', v_changed);
end;
$$;

-- Puts a batch back; games changed since keep their change time.
create or replace function public.saved_file_order_revert(p_batch integer)
returns integer language plpgsql set search_path = '' as $$
declare v_n integer;
begin
  if current_setting('saved_file_order.approved', true) is distinct from 'yes' then
    raise exception 'saved_file_order_repair is prepared, not approved';
  end if;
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
  delete from public.saved_file_order_repairs where batch = p_batch;
  return v_n;
end;
$$;

revoke execute on function public.saved_file_order_judge(text, uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_count(text)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_prepare(text, uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_run(text, integer, integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.saved_file_order_revert(integer)
  from public, anon, authenticated, service_role;

commit;
