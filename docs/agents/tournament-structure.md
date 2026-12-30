# Knockouts, round order, match play, Combined, consultation pairs

Most rules here exist in two to four places: the phone, desktop and
chessever.com (one codebase, `chessever_frontend_desktop`),
`chessever_web_frontend` (`src/broadcast/...`, still used by embeds, server
data and pages not yet migrated) and notifications. Change one, change all,
each with its tests.

## Which section opens

An event with several sections opens the strongest live one; otherwise the one
played next; when all are over, the one played last. Ties: average Elo, then
Open before Women, then id. Before that come, in this order:

- The section a link, notification or in-app jump names. Once: it is no pick.
- The section on screen, and for 30 minutes after the page was left.
- The reader's pick, as long as its section is on (live, or between its first
  and last round with an hour on both sides). While only others are on it counts
  for 30 minutes, then the one of the same kind (Women or not) opens. While
  nothing is on it counts for 12 hours.

`selectDefaultTour` (`tour_selection_logic.dart`) alone decides;
`EventSectionVisits` holds what is on screen, was left, or a link asked for.
The website has the same rule and the same table of cases (`sectionToOpen` in
`chessever_frontend_desktop`): change both.

The menu lists what is live or still to come first, by the UTC day it starts,
then the finished sections, the one whose last round started latest first;
mirrors last, ties as above. That order lives in
`lib/screens/tour_detail/provider/event_sections.dart` and in the website's
`src/lib/event-sections.ts`: change both, with their tests.

## Games tab round order

`sortRoundsForDisplay` (`round_ordering.dart`) feeds the Games tab, round
picker and Combined.

- Newest real round on top. Started rounds sort newest first; the next round
  is pinned above them only once everything started is played.
- A knockout stage row's time is `knockoutStageSortTime`: the latest of its
  rounds with games, else its first scheduled round. Never the stage's last
  slot, the tour's last day or a creation time.
- Every round comparison is `compareRoundsByStart` (Games tab, picker, For
  You, Combined; the watch mirrors it): live first, undated last in both
  directions. Never flip a whole comparison for newest-first, because that
  lifts undated rounds to the top.
- A round with no games and no start never moves a real round; the picker
  drops the `created_at` fallback for it (`roundEventDate`).
- Shared with desktop (stage parser, Final / Third place split, bracket
  columns, opening camera never below 0.72x, game order in a match). Tests:
  `test/screens/tour_detail/bracket/turkish_championship_2026_test.dart`,
  `test/tour_detail_knockout_stage_order_test.dart`.

## Knockout round names

Contract: `../_hubs/chessever/contracts/knockout-round-names-contract.md`.
Parser: `lib/screens/tour_detail/bracket/utils/knockout_round_name.dart` (pure
Dart), read first by `resolveLogicalKnockoutStage`.

- Never English-only and never a per-event or per-language word list in
  callers. Names are folded (diacritics, case) and split at `|`, `:`, spaced
  or en/em dash, and a `.` before a word. Extend the vocabulary in the parser.
- A known stage before a pipe is the stage, whatever the leg after it is
  called.
- Never "Other pairings". An unknown prefix before a separator is its own
  stage, labelled as written. A bare leg ("Armageddon", "Tiebreak 1 | Game 2")
  joins the stage its players met in (bracket) or whose time window holds it
  (Games tab).
- Double elimination is one stage per lane; the Bracket tab shows a stage list
  (`KnockoutBracket.isStageList`), never a broken tree.
- Game order in a match (`[Round "A.B"]`): when A varies across the match's
  games, A is the game; only when A is constant is B the game.
- Corpus `test/fixtures/knockout_round_names_corpus.json` is byte-identical
  with the hub's `contracts/` copy only; change both at once.
  `test/knockout_round_names_corpus_test.dart` runs it. Desktop's corpus has
  another layout and chessever_web_frontend has none.
- Desktop's `knockout_round_name.dart`, `knockout_stage_parser.dart` and
  `library_game_event.dart` have drifted from the files of the same name
  here (desktop has no `reset` leg). Port a change by hand; copying a file
  either way breaks the other repo's build.

## Match-play knockouts

Speed Chess Championship style: every match of a stage in one round file,
game 1 of each match present from the start as a 0-move `*` shell. Copies:
here, chessever_web_frontend `src/broadcast/components/knockout.ts`,
desktop `lib/desktop/knockout/match_play.dart`, and notifications
(`docs/agents/edge-functions.md`).

- Home previews (Today, desktop For You) use `public.get_for_you_top_games`
  (this repo's migrations). It locks one category and round and ranks live
  games before board number; never take the first boards and sort in the
  client. Fixture: `supabase/tests/for_you_live_board_preview.sql`.
- The gate is per match: a round is match play when it belongs to a knockout
  and one unordered pair has 2+ games (`KnockoutMatchDetector.isMatchPlayRound`);
  a match gets match-play presentation when all its games sit in such rounds
  (`matchPlayMatchKeys`). Everything else renders exactly as before.
- Identity: unordered pair of FIDE ids, else an order-independent name key.
  Game position comes from the PGN `[Round]` tag (trusted only when all games
  share one stage S and none collide, because Lichess writes round.board in
  the same `5.3` shape), then `board_nr`, then game id.
  `board_nr` alone never identifies a game (the ingest renumbers it). Ignore
  `[Board]`.
- Side A is White of game 1 and stays left/top/bottom-of-board everywhere.
- Gate, side, score and order read the whole round, never a filtered or paged
  subset (`fullGamesByRound` in search mode).
- Live means a game with a move that is not finished; a match of shells is not
  started.
- Order: live matches in bracket order, then played by latest activity, then
  unstarted by kickoff (unknown last). Inside a match: game in play, finished
  newest first, shells last.
- Header dates are kickoffs from `tours.info.matchSchedule` or a round holding
  that match alone. Shared stage dates and last-move times never become
  kickoff labels.
- A completed stage row (24 hours after the round file's start) stays open
  only while a match-play match in it is unplayed or live
  (`namedPairingPolicyForKnockoutStage`).
- Time-control segments (clock changes between games):
  `lib/utils/match_time_control_segments.dart`, pure Dart, byte for byte with
  desktop. Active only with 2+ runs and no clock coming back. Tags come from
  inline PGN or one fetch per visible match
  (`games_tour/utils/match_time_controls.dart`). No Spoilers keeps clocks and
  drops scores.

### Confirmed match finals and projected brackets

`tours.info.matchPlayBracket` carries `seeds` (`roundId`, ordered `fideIds`
pairs) and `results` (`roundId`, `fideIds`, `scores`, `gameCount`,
`winnerFideId`, `sourceUrl`, `finishedAt`).

- A confirmed final must match the loaded match's identities, terminal game
  count and aggregate score. Duplicates, partial reads, new games or corrected
  results invalidate it. A pause is never a finalization signal. It is written
  only from a confirmed organizer result, never inferred from a score lead.
- A complete seed order reserves the whole future tree with TBD opponents.
  Published pairings fill their slots without shifting; conflicting pairings
  are never guessed into a slot. Third place sits below the final.
- Projected cards are view-only: no fake games, scores, live status or board
  navigation. Keep this and its SCC 12-8 fixture in all three apps.

## Combined categories

Combined shows every category of an event in one Games list. Copies: here
(`lib/screens/tour_detail/combined/combined_round_sections.dart`), desktop
(`lib/desktop/combined/combined_round_sections.dart`), `chessever_web_frontend`
(`src/broadcast/lib/combined-event.ts`).

- Combined never invents a round order. Each category uses its platform's
  single-category order (here `selectGamesTourDisplayRounds`).
- One round card is the same round name on the same UTC day across categories
  (`combinedRoundKey`), strongest category first.
- Categories sharing no round are separate blocks: in play, finished, not
  started. Blocks never interleave.
- No dialog asks to combine on entering an event. It was removed twice; do
  not bring it back.
- Test against Total Chess World Championship Tour Pilot 2026 (groups, a
  blitz tiebreak reusing round names, an organizer "Combined" mirror).

### Combined standings (phone only so far)

`combined/combined_standings.dart`. When desktop and web add it, these rules
apply there too.

- Tables are never summed across categories; each keeps its own ranked table
  under a pinned header, in the picker's order (`CombinedCategory.order`).
- Pages of one board-paginated tournament are one table. Mirror sections and
  empty categories are left out.
- A row from a non-selected category must name its own category: use the
  `category*` providers and wrap sections in `StandingsCategoryScope`, which
  `openPlayerScoreCard` and `TeamStandingRow` read. Anything new opened from a
  standings row goes through them.
- A team opened from another category is scoped by identity
  (`selectedTeamCategoryProvider`), never by team name (Open and Women both
  field "India").

## Consultation pairs

Each side of a board is a pair (e.g. a pro and a partner) given as one string
(`GM Nihal Sarin & Etan IIfeld`) with no FIDE data;
`tours.info.consultationPairs` names the members. Copies: here
`lib/utils/consultation_pairs.dart`, desktop
`lib/utils/consultation_pairs.dart` (byte-identical), web
`src/broadcast/lib/consultation-pairs.ts`. Fixture:
`test/fixtures/consultation_pairs_y4zMp0Kj.json`. The data hub preserves but
never writes the field.

- Additive only: pair behaviour applies only when the tour's map has a valid
  entry whose `side` equals the side name (trimmed, case-insensitive). Never
  split on " & " by itself, because team names like `BOSNIA & HERZEGOVINA1`
  exist.
- The side string stays the identity everywhere (standings, scorecards,
  favourites, search, pins). `PlayerCard.pair` is display data only; never put
  a member's FIDE id on the side's `PlayerCard`/`PlayerStandingModel`.
- Game lists build models in an isolate where `ConsultationPairRegistry` is
  empty, so widgets resolve pairs at render time (`watchConsultationPair`)
  and rebuild via `consultationPairsRevisionProvider`.
- A member name opens the pair's scorecard; profiles are per member by FIDE
  id. No profile action without a FIDE id.
- No by-name lookups for a pair side, gated on the side's own tour
  (`_scorecardConsultationPair`, `searchByName: false`).
  `ConsultationPairRegistry.isPairSide` is not tour-scoped and is never a gate
  on its own.
- Show the side's own rating; never invent a pair rating.
- Surname slots that know the game's tour use the pair short label
  ("Sarin & Ilfeld"): game chip and pin title, Discovery's Analysis tile,
  `feedResultDetail`, the Feed favourite/streak header and the streak pin.
- Known gaps: surfaces for a tour this app has not parsed yet, and player pins
  (`spaceSurname`, `SearchRecentTile`), still show only the last word of the
  side string.

## The performance card (phone only so far)

A player's card in one event (`lib/screens/standings/performance/`), opened
from the standings, a board or an opponent's name. `ScoreCardScreen` works out
the games and numbers as before; without an event it keeps its old layout.

- `performanceEventProvider` reads the event once for all of its players.
  `PerformanceEvent.withPlaces` works out everybody's place after each round:
  points, Buchholz cut 1, Buchholz, seed. The last place is the published one.
- **Places by round need the whole event.** Many opens relay their top boards
  only, and places worked out from those would be wrong. Below 72% of the
  points, or with fewer than 80% of the players adding up, the card has no
  Place tab and no place in its captions.
  Both are judged by the rounds that are over, not the one being played.
- Many events add their rounds day by day. When the format does not say how
  many there are, the last one listed is not the last: the event is finished
  only once its dates say so.
- A knockout has Stage instead of Place, a team event neither.
- A filter by time control changes Rating, Games and Performance. The
  headline, Stage and Place stay the whole event's.
- The rating change is always shown, for online events too.
- Decided by Vasif: one line per round and no dates, plain black and white
  circles for the pieces with the score inside, scores as 9.5 and a half only
  in a circle, titles before opponents, calm share pictures that look like the
  card (1080 by 1350, always dark).

## The About tab

`lib/screens/tour_detail/about/`. `eventPageProvider` picks what the selected
category shows; team events, archive events and Combined list the facts
(`EventFactsPage`).

- Nobody known yet: the event's picture and its days. Never empty people.
- Players known: a wall of faces, or the pairs of a knockout with at most 16
  matches.
- Round robin, or an open with an official table or every game: the race. It
  never shows other points than the Standings tab. Round by round is told only
  when the games add up to that table (`EventRace.byRound`); otherwise the
  table as it stands.
- Only some boards and no official table (`coversWholeEvent`): a wall of
  matches, and the Standings tab is called Players. So it is before the first
  result (`standingsAreOnlyPlayersProvider`).
- Knockout: `KnockoutStory`, built from the bracket, from the stage with 32
  players on. An event without a single tree shows its boards.
- Points of a playoff never count in a round robin or an open
  (`isPlayoffRound`); it decides the order of level players.
- The source of the games is named only when it is Lichess.
