# Broadcast clocks and FIDE rating changes

## A clock at zero that jumps back: the live feed lost a change

Under load Supabase Realtime drops changes for up to three minutes and reports
no error. `LiveCatchUp` (`lib/repository/supabase/game/live_catch_up.dart`)
finds them for every card and board: all live rows pass through its `follow`.

- One small shared read 10 to 20 s after a running clock reached zero, when an
  open stream is silent for 25 to 50 s, then 50, then 100 s, 2 to 5 s after such
  a silence ends, about 15 s after a result that came without a new move, and
  every 5 minutes in any case. Never two within 10 s.
- A game without a move is asked for only when the event page's own read says
  that it has begun (`noteBegun`), so pages of pairings cost nothing.
- Only a game that moved on is read in full, and the row goes into the same
  stream. The Supabase client sends its own old copy again with every change,
  so a repair is laid over it until the feed brings something newer.
- Do not repair a card's stored game alone: the last stream row covers it.
- The event page reads the rounds in play every 10 s and the whole event once
  a minute (`GamesTourNotifier._changingRounds`), and at once when a round is
  new, after a longer time on another screen, or after a failed whole read.
- Time comes from the moves that just arrived, not from the phone alone: with a
  wrong phone clock every chess clock would be at zero, or no game running.
- Other copies of the rule: the Wear OS watch (`LiveGames` in `watch/wear`) has
  its on branch `t3/live-games-catch-up`, the Apple Watch with its live moves on
  `t3/watch-live-moves`, chessever_frontend_desktop one of its own. None of the
  watches has it on `stable` yet.

## Cards read their round from `/api/live-round/<round id>`

Realtime can also run a minute and more late while the rows themselves are
current. `LiveRoundRows` (`lib/screens/chessboard/provider/live_round_rows.dart`)
asks chessever.com for the rounds on screen every 3 s while a game is played:
position, clocks and result of each game, no moves. The Worker
(`web_worker/live_round.js` in chessever_frontend_desktop) shares one database
read between all readers of a place.

- **Drawn, never stored.** A card widget gets the feed's game and, beside it,
  the row (`watchLiveRoundRow`), and draws `withLiveRoundRow`. Never pass the
  drawn game on: `watchLiveGameClock` in the player rows, taps, Share and the
  scorecard would put a game without its moves into `baseGameProvider` or a
  board. A new card surface takes `liveRoundRow` the same way.
- The newer position wins. An earlier one shows only after two reads in a row
  say that the move was taken back.
- `LiveCatchUp` skips games that an answer of the last 15 s covers, on card
  streams only (`onlyCards`). An open board needs the moves and keeps its look.
- Nothing is asked in the background, while the list scrolls, or once the
  round is over. Under an open board only that board's round is asked for, and
  only while it is streamed.
- `{"off": true}` (the Worker's `LIVE_ROUND=off`) stops it for 5 minutes at a
  time; the feed and `LiveCatchUp` then work as before. How to switch it:
  `docs/agents/web.md` in chessever_frontend_desktop.

## Streamed rounds: one WebSocket per round

`LiveWsClient` (`lib/services/live_stream/live_ws_client.dart`) connects to
`live.chessever.com` where the server's rollout allows it. The contract is
`../_hubs/chessever/contracts/live-durable-objects-v1.md`; its section 5 is
`live_board_reducer.dart`, the same in chessever_frontend_desktop and checked
by the hub's 17 cases (a copy is in `test/fixtures`).

- Cards, lists, the board switcher and board grids get the frames through
  `LiveRoundRows`, so a surface that takes `liveRoundRow` needs nothing more.
  `/api/live-round` goes on every 10 s beside a stream and every 3 s without.
- An open board has `LiveBoardFeed`: the next move is played from the frame
  alone; a gap, a correction or a move taken back reads the exact row once,
  with retries, because the stream speaks before the database is written.
  Beside a stream it also takes the round's answers every 10 s. Without one it
  asks for nothing: Realtime and `LiveCatchUp` bring the moves as before. It
  lets go of the round 15 s after the result.
- The ply always comes from the notation. Do not add a counter.
- A source that lags never takes a move back, and a result stays.
- Compare move times in milliseconds. The table has microseconds and the stream
  does not, so the same moment looks earlier when compared as `DateTime`.
- Internal check: seven taps on the version in the profile, then hold it. The
  dialog shows p50/p95 from publish to paint and forces the socket on or off
  for this phone. `--dart-define=LIVE_WS_FORCE=on` does the same at build time.
  `enabled: false` and `denyRounds` win over both. The paint delay is measured
  against the phone's own clock.

## Clocks: the event's time control is only a guess for a game

`lib/utils/time_control_bonus.dart` adds a classical event's second period
("+30 min after move 40") to clocks the relay has not credited yet. It reads
the period from `tours.info->>'tc'`, the event's main control, so a shorter
control under the same tour (a rapid playoff) would get a bonus it never had.

- `secondaryPeriodFitsGame` guards both paths:
  `applySecondaryBonusToLiveClocks` (cards, countdowns) and
  `applySecondaryBonusToMoveClocks` (move lists, shares). It takes each side's
  earliest reading in the first 10 moves; when every side with a reading is
  under half the base (or under the bonus when no base is named), the game
  keeps its raw clocks. One low side is a late arrival and still gets the
  bonus.
- New clock surfaces go through one of those two helpers. Calling
  `secondaryBonusOffsetSeconds` directly skips the fit check.
- A clock off by exactly one period (30:00, 15:00, 50:00) comes from this
  rule, not broadcast delay. Compare the organizer file and Lichess before
  changing anything.
- Old builds stay wrong until users update. The emergency fix is data: rewrite
  `tours.info.tc` into a form the parser declines (a `|` or `Round N-M`), e.g.
  `Rounds 1-11: … | Playoff: 15+10 …`.
- Four copies, one rule: chessever-broadcasting
  `packages/domain/src/clockRule.ts` (ingest), chessever_web_frontend
  `src/broadcast/lib/clock-rule.ts`, chessever_frontend_desktop
  `lib/desktop/reports/report_time_control_bonus.dart` (this file's code, used
  by Reports), and here, with tests in `test/time_control_bonus_test.dart`.

## Rating changes: the section decides the list

The scorecard, the standings fallback and the team average need the FIDE list
(`standard`, `rapid`, `blitz`) for K-factor and rating. `ratingPoolForGame`
(`lib/screens/standings/utils/fide_rating_change.dart`) decides it per game and
`teamRatingPool` per team; both end in `resolveTourFidePool`
(`lib/utils/fide_time_control_pool.dart`). Nothing else may decide it.

- Order: round name, the game's `[TimeControl]` tag, stage name, then the
  section: its clock (`tours.info.tc`), then `tours.info.fideTC` when it says
  rapid or blitz, and only then `group_broadcasts.time_control`.
- `fideTC: standard` is not a statement: Lichess pre-fills it. It never
  outranks a fast clock. Read both spellings (`fideTC`, `fideTc`) via
  `Games.fideTimeControl`.
- The event label is one value for all sections (the data hub writes the
  slowest and misreads `90/40 + 30 min`). It stays what `Games.timeControl`
  means for filters and server matching, but never use it alone for rating
  math.
- `fidePoolFromTimeControlText` returns null for several controls in one
  text, an unplaceable number, or ten minutes with no increment. Add a new
  shape to `test/utils/fide_time_control_pool_test.dart` (production strings)
  first.
- A cloned section keeps another section's clock. When the section's own part
  of the name (after `|` or `:`) names a list the clock contradicts, the name
  wins (`Games.sectionName`), or when a rapid/blitz `fideTC` agrees with it. A
  list word in the event's part of the name is not read against a clock.
- With no clock, the name comes before the event label: the section's own
  part, then a rapid/blitz `fideTC`, then a list anywhere in the name.
- A PGN tag under 300 is usually minutes (`90+30`); 180 and 240 are seconds;
  60, 120, a lone number under 60 and ten minutes flat are left to the
  section.
- A game Black never moved in is not rated (`isUnplayedGame`); it scores but
  stays out of rating change and performance. With no move, only the PGN tells
  a no-show (`[Termination "Unplayed"]`, or chess.com `timeout` with no
  movetext), so the list loads PGN for such rows (`tourIndexNeedsPgn`).
  `Time forfeit` is a loss; a game both sides moved in is always rated.
- A live-patched row keeps its position and PGN; a row with `[Result "*"]` is
  never read as a forfeit.
- Only broadcast rows describe a section. Imported PGN keeps its own header in
  `timeControlText`, in seconds.
- The section fields are not part of `GamesTourModel ==`. Change checks over
  the list's rows name them explicitly: `games_tour_screen_provider.dart`,
  Combined's `_hasSameListInputs`, `standingsGamesSignature`. A new check
  needs them too.
- Fixture: `test/standings/fide_rating_change_test.dart` (nine games,
  total -3).
- Known limits: `get_for_you_top_games` rows and `getGameWithPGN` carry no
  section fields, so cards falling back to them rate by the event label.
- Three copies, one rule: desktop and chessever.com (one codebase,
  `chessever_frontend_desktop`) carry `fide_time_control_pool.dart` byte for
  byte plus their own `fide_rating_change.dart`; `chessever_web_frontend`
  (still used by embeds, server data and pages not yet migrated) ports both to
  `src/broadcast/lib/fide-time-control-pool.ts` and `fide-rating-change.ts`
  with twinned test tables. The data hub
  (`chessever_data_hub_monorepo/models/group_broadcast.py`) is the source of
  the wrong event labels older builds still read.
