-- Run after 20261201222701_report_game_brilliant, outside a transaction.
-- Applied to production oelbsuggrzyqwzmvidju on 2026-12-02.
--
-- The Reports type filter walks games_saved_reports_page_idx in date order
-- and filters by tag, so a rare tag reads the whole index before it can
-- answer: Brilliant, empty before its backfill, took 1,066 ms a page. This
-- partial index holds only Brilliant reports, so its pages are read directly
-- (0.05 ms). Additive: no other query, tag or write path changes.
--
-- Its predicate repeats the page index's in full (plus is_mirror) so the
-- planner prefers it; with fewer conditions it chose the page index and
-- filtered. The tag test comes first: Postgres checks the conditions in
-- order, and the pgn LIKEs read TOASTed PGNs. With them first, the build
-- read every game's PGN and hit the statement timeout.
create index concurrently if not exists games_report_brilliant_page_idx
  on public.games using btree (last_move_time desc nulls last, id)
  where report_game_classification @> '{"tags":["brilliant"]}'::jsonb
    and status = any (array['1-0'::text, '0-1'::text, '1/2-1/2'::text])
    and is_mirror = false
    and pgn ~~ '%[\%eval %'::text
    and (pgn ~~ '%$24%'::text or pgn ~~* '%chessever_annotation%'::text);
