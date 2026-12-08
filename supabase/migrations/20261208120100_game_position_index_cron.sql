-- Keeps game_position_index current (20261208120000).
--
--   live      every minute. When a game moved or settled and is not indexed
--             as it stands, the edge function re-reads the games that move
--             every ten seconds for about fifty seconds, so a position
--             reached on the board is in the index within seconds.
--   backfill  every two minutes: games with no row or a stale one, newest
--             day first, back 90 days; each older day re-checked every six
--             hours, and the rows of each day past 90 days once a week.
--             Costs two days of stamps once the history is indexed.
--   sweep     every ten minutes: the last seven days by stamp, the last two
--             down to the PGN hash, and rows of deleted games.
--
-- Each job is one SQL call that looks for work first and sends a request
-- only when there is some and no loop of that mode is running
-- (kick_index_game_positions). Idle, a run is a few index reads and no
-- request. The function answers 202 at once and works in the background,
-- so a request never holds pg_net's queue. Before the edge function is
-- deployed the request is answered 404 and nothing happens.
--
-- cron.schedule() with a name updates the schedule and command of the job
-- of that name and leaves it paused if it was (pg_cron 1.6): safe to run
-- twice. To pause without dropping anything:
--   select cron.alter_job(jobid, active := false)
--   from cron.job where jobname like 'index-game-positions-%';
-- Record a psql apply with
--   supabase migration repair --status applied 20261208120100
select cron.schedule(
  'index-game-positions-live',
  '* * * * *',
  $$select public.kick_index_game_positions('live')$$
);

select cron.schedule(
  'index-game-positions-backfill',
  '*/2 * * * *',
  $$select public.kick_index_game_positions('backfill')$$
);

select cron.schedule(
  'index-game-positions-sweep',
  '3-59/10 * * * *',
  $$select public.kick_index_game_positions('sweep')$$
);
