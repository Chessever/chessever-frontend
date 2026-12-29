-- PREPARED, NOT APPLIED (Dec 27, 2026). Production writes need Berkay's yes.
-- Way back: merge_double_favorites_undo.sql.
--
-- 25 users have a player twice (35 pairs): "Carlsen, Magnus" and
-- "GM Carlsen, Magnus" with the same FIDE ID. The older row without the title
-- in its name stays and takes over what only the other row knows. Left out:
-- name, score, fideId, matchScore and scoreChange, the old storage's copies
-- of the row's own fields. On Dec 27 no pair had anything else to add.
-- A FIDE ID of "0" is none: two players stored with it are two people.

-- Step 1, the dry run (read only): one line per pair.
with ranked as (
  select f.*,
    row_number() over (
      partition by user_id, fide_id
      order by (player_name ~ '^(GM|IM|FM|CM|WGM|WIM|WFM|WCM) '), created_at, id
    ) as place
  from public.user_favorite_players f
  where fide_id ~ '^[1-9][0-9]*$'
)
select k.id as keeps, g.id as goes, k.player_name as keeps_name,
  g.player_name as goes_name, g.place as copy
from ranked k
join ranked g using (user_id, fide_id)
where k.place = 1 and g.place > 1
order by k.created_at;

-- Step 2, the merge, all or nothing. Set v_expected to the number of lines
-- step 1 has just returned.
do $merge$
declare
  v_expected constant integer := 35;
  v_found integer;
begin
  set local lock_timeout = '3s';
  set local statement_timeout = '30s';
  -- Readers go on; a star set meanwhile waits for the end of this block.
  lock table public.user_favorite_players in share row exclusive mode;

  if exists (
    select 1 from public.user_favorite_players
    where fide_id ~ '^[1-9][0-9]*$'
    group by user_id, fide_id having count(*) > 2
  ) then
    raise exception 'A player is there three times: nothing changed.';
  end if;

  -- Without the foreign key, a deleted account would live on in here.
  create table public.user_favorite_players_doubles_20261227 (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    fide_id text not null,
    player_name text not null,
    metadata jsonb,
    created_at timestamptz,
    updated_at timestamptz,
    kept_id uuid not null,
    kept_metadata_before jsonb,
    kept_metadata_after jsonb
  );
  alter table public.user_favorite_players_doubles_20261227
    enable row level security;
  revoke all on public.user_favorite_players_doubles_20261227
    from anon, authenticated;

  insert into public.user_favorite_players_doubles_20261227
  with ranked as (
    select f.*,
      row_number() over (
        partition by user_id, fide_id
        order by (player_name ~ '^(GM|IM|FM|CM|WGM|WIM|WFM|WCM) '),
          created_at, id
      ) as place
    from public.user_favorite_players f
    where fide_id ~ '^[1-9][0-9]*$'
  )
  select g.id, g.user_id, g.fide_id, g.player_name, g.metadata, g.created_at,
    g.updated_at, k.id, k.metadata,
    (coalesce(g.metadata, '{}')
      - array['name', 'score', 'fideId', 'matchScore', 'scoreChange'])
      || coalesce(k.metadata, '{}')
  from ranked g
  join ranked k using (user_id, fide_id)
  where k.place = 1 and g.place = 2;
  get diagnostics v_found = row_count;

  if v_found <> v_expected then
    raise exception 'Found % pairs, expected %: nothing changed.',
      v_found, v_expected;
  end if;
  -- A notification choice or a memorial player needs a person to decide.
  if exists (
    select 1 from public.user_favorite_players_doubles_20261227 b
    where coalesce(b.metadata, '{}') || coalesce(b.kept_metadata_before, '{}')
      ?| array['starAlertsOptIn', 'alerts', 'memorialSourceIdentity']
  ) then
    raise exception 'A pair carries a notification choice: nothing changed.';
  end if;

  update public.user_favorite_players k
  set metadata = b.kept_metadata_after
  from public.user_favorite_players_doubles_20261227 b
  where k.id = b.kept_id
    and coalesce(k.metadata, '{}') <> b.kept_metadata_after;

  delete from public.user_favorite_players f
  using public.user_favorite_players_doubles_20261227 b
  where f.id = b.id;
  get diagnostics v_found = row_count;
  if v_found <> v_expected then
    raise exception 'Removed % rows, expected %: nothing changed.',
      v_found, v_expected;
  end if;
  raise notice 'Merged % pairs.', v_found;
end
$merge$;
