-- Rollback for 20261222171000_player_search_uses_name_index.sql.
alter function public.search_chess_players(text, integer) security invoker;
