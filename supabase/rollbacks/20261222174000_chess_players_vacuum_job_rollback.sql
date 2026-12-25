-- Rollback for 20261222174000_chess_players_vacuum_job.sql.
select cron.unschedule('vacuum-chess-players');
