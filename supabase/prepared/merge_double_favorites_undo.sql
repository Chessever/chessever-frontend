-- The way back from merge_double_favorites.sql. A player the user has removed
-- since stays removed, and a row the user has changed since keeps the change.
do $undo$
declare
  v_rows integer;
begin
  set local lock_timeout = '3s';
  set local statement_timeout = '30s';
  lock table public.user_favorite_players in share row exclusive mode;

  insert into public.user_favorite_players
    (id, user_id, fide_id, player_name, metadata, created_at, updated_at)
  select b.id, b.user_id, b.fide_id, b.player_name, b.metadata, b.created_at,
    b.updated_at
  from public.user_favorite_players_doubles_20261227 b
  join public.user_favorite_players k on k.id = b.kept_id
  on conflict do nothing;
  get diagnostics v_rows = row_count;

  update public.user_favorite_players k
  set metadata = b.kept_metadata_before
  from public.user_favorite_players_doubles_20261227 b
  where k.id = b.kept_id
    and k.metadata = b.kept_metadata_after
    and k.metadata is distinct from b.kept_metadata_before;

  raise notice 'Brought back % rows.', v_rows;
end
$undo$;
-- Then, once checked: drop table public.user_favorite_players_doubles_20261227;
