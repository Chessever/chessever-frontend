-- Rollback for 20261231124000_position_index_less_often.sql.
set local lock_timeout = '1s';
select cron.schedule('index-game-positions-sweep', '3-59/10 * * * *',
  $$select public.kick_index_game_positions('sweep')$$);
select cron.schedule('index-game-positions-backfill', '*/2 * * * *',
  $$select public.kick_index_game_positions('backfill')$$);
