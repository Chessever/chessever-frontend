-- PREPARED, NOT APPLIED (Dec 27, 2026). Production writes need Berkay's yes.
--
-- 25 users have a player twice (35 pairs): "Carlsen, Magnus" and
-- "GM Carlsen, Magnus" with the same FIDE ID. The older row without the title
-- in its name stays. It takes over what only the other row knows (its own
-- values win), and the row that goes is copied to a backup table first.
-- Left out: name, score, fideId, matchScore and scoreChange, the old storage's
-- copies of the row's own fields. On Dec 27 no pair had anything else to add.

-- Step 1, the dry run (read only): one line per pair.
with ranked as (
  select f.*,
    row_number() over (
      partition by user_id, fide_id
      order by (player_name ~ '^(GM|IM|FM|CM|WGM|WIM|WFM|WCM) '), created_at, id
    ) as place,
    count(*) over (partition by user_id, fide_id) as copies
  from public.user_favorite_players f
  where coalesce(fide_id, '') <> ''
)
select k.id as keeps, g.id as goes, k.player_name as keeps_name,
  g.player_name as goes_name,
  (select array_agg(key) from jsonb_object_keys(g.metadata) key
   where not k.metadata ? key) as keys_taken_over
from ranked k
join ranked g using (user_id, fide_id)
where k.copies > 1 and k.place = 1 and g.place > 1
order by k.created_at;

-- Step 2, the merge. Expect 35 rows in the backup; anything else: roll back.
/*
begin;
create table public.user_favorite_players_doubles_20261227 as
with ranked as (
  select f.*,
    row_number() over (
      partition by user_id, fide_id
      order by (player_name ~ '^(GM|IM|FM|CM|WGM|WIM|WFM|WCM) '), created_at, id
    ) as place
  from public.user_favorite_players f
  where coalesce(fide_id, '') <> ''
)
select g.id, g.user_id, g.fide_id, g.player_name, g.metadata, g.created_at,
  g.updated_at, k.id as kept_id
from ranked g
join ranked k using (user_id, fide_id)
where k.place = 1 and g.place > 1;
alter table public.user_favorite_players_doubles_20261227 enable row level security;
revoke all on public.user_favorite_players_doubles_20261227 from anon, authenticated;

update public.user_favorite_players k
set metadata = (b.metadata - array['name', 'score', 'fideId', 'matchScore', 'scoreChange']) || k.metadata
from public.user_favorite_players_doubles_20261227 b
where k.id = b.kept_id;

delete from public.user_favorite_players f
using public.user_favorite_players_doubles_20261227 b
where f.id = b.id;
commit;
*/
