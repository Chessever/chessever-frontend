-- NOT APPLIED. Two safety nets of game_position_index run less often.
--
-- The live job (every minute) keeps games that are being played current and
-- stays as it is. These two look for what it missed, and looking is the
-- expensive part: 2.7 s for each sweep and, when there is work, the same search
-- again in the edge function.
--   sweep     every 10 minutes -> every hour
--   backfill  every 2 minutes  -> every 10 minutes
--
-- What changes for a reader: a game corrected more than 30 minutes after its
-- last move is right in "games by position" after an hour at most, not ten
-- minutes. Nothing is lost; the next run finds it.
--
-- Rollback: supabase/rollbacks/20261231124000_position_index_less_often_rollback.sql
set local lock_timeout = '1s';
select cron.schedule('index-game-positions-sweep', '3 * * * *',
  $$select public.kick_index_game_positions('sweep')$$);
select cron.schedule('index-game-positions-backfill', '8-59/10 * * * *',
  $$select public.kick_index_game_positions('backfill')$$);
