-- For You for readers without an account.
--
-- chessever.com's signed-out visitor has no session, so PostgREST runs its
-- calls as anon, and the For You RPCs were granted to authenticated only. The
-- browser therefore built a separate, different feed for visitors. With anon
-- allowed, the visitor reads the same ranked feed as a signed-in reader
-- (minus favourites and countrymen, which need an account).
--
-- All four functions are SECURITY INVOKER, read only public tables whose RLS
-- read policy is `true` for every role (group_broadcasts, tours, rounds,
-- games, settings), and never read auth.uid(), auth.jwt() or a per-user
-- table. live_between_games_group_broadcast_ids() is called from inside two
-- of them, so it needs the grant as well. On production (2026-12-18) each
-- call takes 50-410 ms, well inside anon's 3 s statement_timeout.
--
-- Additive only: no definition changes, authenticated keeps its grant.
--
-- Rollback:
--   revoke execute on function public.get_for_you_group_broadcasts(integer, integer, text[], integer, integer, text[]) from anon;
--   revoke execute on function public.get_for_you_top_games(text[], integer) from anon;
--   revoke execute on function public.get_strict_live_group_broadcast_ids(text[], integer) from anon;
--   revoke execute on function public.live_between_games_group_broadcast_ids() from anon;

grant execute on function public.get_for_you_group_broadcasts(integer, integer, text[], integer, integer, text[])
  to anon;
grant execute on function public.get_for_you_top_games(text[], integer)
  to anon;
grant execute on function public.get_strict_live_group_broadcast_ids(text[], integer)
  to anon;
grant execute on function public.live_between_games_group_broadcast_ids()
  to anon;
