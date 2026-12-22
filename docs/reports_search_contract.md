# Reports search contract (Trello #1535)

One server contract for Reports search and filters on the phone, desktop and
app.chessever.com. The three apps call the same two RPCs on Supabase
production (`oelbsuggrzyqwzmvidju`) and show the rows that come back. They
do not filter the result again, with one exception: the Missed Chance
time-scramble rule (§6).

- Migration: `supabase/migrations/20261221120000_report_search.sql` (this repo owns it)
- Backfill: `supabase/manual/20261221120200_report_search_backfill.sql`
- Scratch test: `supabase/tests/report_search.sql` (PostgreSQL 15+)

**Status (2026-12-21): applied to production (`oelbsuggrzyqwzmvidju`), backfilled
and verified.** 81,922 rows, drift check 0 missing / 0 extra / 0 stale; see
`docs/reports_search_migration_journal.md`. The desktop/web clients can call
the RPCs now. Berkay approved every default in §10 (hub relay, 2026-12-21);
the journal records the decisions.

Items marked **DEFAULT** were hub defaults; Berkay approved each one on
2026-12-21 and they are now the contract.

---

## 1. What counts as a saved report

A `games` row is a saved report when all of these hold:

```
status in ('1-0', '0-1', '1/2-1/2', '½-½', '1/2')
and not is_mirror
and pgn like '%[\%eval %'
and (pgn like '%$24%' or pgn ilike '%chessever_annotation%')
```

This is the predicate today's clients use, plus two legacy draw spellings.
**DEFAULT 1:** `½-½` counts as a draw. 441 reports stored as `½-½` have
never appeared on any platform.

`public.report_search` holds one row per saved report: none missing, none
extra.
- Triggers on `games` keep it in step in the same transaction as each write.
- An event rename, regrouping or time-control change (`tours`,
  `group_broadcasts`) is queued. pg_cron applies it within about a minute.
- `report_search_drift()` proves it against the ground truth.

---

## 2. The RPCs

```
search_report_games(
  p_query          text        default null,
  p_types          text[]      default null,  -- the 10 report type keys
  p_fide_id        bigint      default null,
  p_color          text        default null,  -- 'white' | 'black'
  p_results        text[]      default null,  -- 'white' | 'black' | 'draw'
  p_player_results text[]      default null,  -- 'win' | 'draw' | 'loss'
  p_time_controls  text[]      default null,  -- 'standard' | 'rapid' | 'blitz' | 'unknown'
  p_eco            text[]      default null,  -- 'B90', 'B9', 'B', 'B20-B99', '?'
  p_rating_min     integer     default null,
  p_rating_max     integer     default null,
  p_rating_basis   text        default null,  -- 'average' (default) | 'max'
  p_feds           text[]      default null,
  p_titles         text[]      default null,
  p_tour_ids       text[]      default null,  -- events (tour ids)
  p_date_from      date        default null,  -- inclusive UTC day
  p_date_to        date        default null,  -- inclusive UTC day
  p_after_time     timestamptz default null,  -- cursor: last row's last_move_time
  p_after_id       text        default null,  -- cursor: last row's id
  p_limit          integer     default 30     -- 1..100, else 22023
) returns setof games

count_report_games(<the same filters, no cursor or limit>) returns bigint
```

Both functions are `SECURITY INVOKER` and `STABLE`, and `anon` and
`authenticated` may call them.

**Parameter rules**
- `null`, an empty array, and an array holding only blanks all mean the
  filter is off.
- Active filters combine with **AND**. The values inside one filter combine
  with **OR**.
- A page holds at most `p_limit` rows. Every row is a report card.

### 2.1 Which path a client uses

**Every Reports list goes through `search_report_games`**: All, a type, a
day link, and any search or filter. The legacy table read is only the
fallback for a backend that does not have the RPC.

- The RPC is the only path that shows the 441 `½-½` reports.
- It also gives every list full pages and the §3 semantics. That includes
  the 128 undated reports under their day.

**Fallback.** The RPC answers `PGRST202`, or `42883` naming
`search_report_games`, when it is missing or switched off. Then:
- Clients go back to today's legacy read, with today's semantics: All, one
  type, one UTC day.
- They hide or disable every other control and say "Search isn't available
  right now".
- They never fall back to searching only the pages already loaded.

### 2.2 Calling it through PostgREST

```dart
client.rpc('search_report_games', params: {...})   // POST, arrays as JSON
      .select('<the usual games columns>, tours!games_tour_id_fkey(...)');
```

- **Never send `order=`.**
  - The function already returns rows in contract order (§4), and PostgREST
    passes that order through unchanged. This was checked with embeds on
    prod, 2026-12-21.
  - A PostgREST `order=` would sort ids in the database collation
    (`en_US.UTF-8`), which is a different order. 2,941 report ids sort
    differently there, so a cursor taken after that re-sort repeats rows.
  - Ordering on a column missing from `select=` also fails with `42703`.
- **Embeds and `select=`** work exactly as on the `games` table, so
  `Games.fromJson` reads the rows unchanged.
  `report_game_classification` is a `games` column. Select it whenever you
  need story plies.

### 2.3 Errors

**`22023` (HTTP 400): the request breaks the contract.** Clients never send
these, and a test pins every case.

| Message | Cause |
|---|---|
| `p_color needs p_fide_id` | colour without a player |
| `p_color must be white or black` | any other colour value |
| `p_player_results needs p_fide_id` | player result without a player |
| `p_player_results values are win, draw or loss` | any other value |
| `p_fide_id must be a positive FIDE id` | a FIDE id ≤ 0 |
| `p_results values are white, black or draw …` | any other value |
| `p_time_controls values are standard, rapid, blitz or unknown` | any other value |
| `p_types holds a key that is not a report type` | anything outside the 10 keys, including the retired `deadlock` |
| `p_eco value … is not an ECO code, family, range or ?` | a malformed ECO |
| `p_eco range … runs backwards` | an ECO range whose low end is above its high end |
| `p_rating_basis is average or max` | any other basis |
| `p_rating_min is above p_rating_max` | min > max |
| `p_date_from is after p_date_to` | from > to |
| `p_query is longer than 200 characters` | query too long |
| `p_query has more than 16 words` | too many words |
| `p_after_time needs p_after_id` | a cursor time with no id |
| `a list parameter holds more than 100 values` | any array over 100 values |
| `p_limit must be between 1 and 100` | a limit outside 1..100 |

**Other failures**

| Code | Meaning | What the client does |
|---|---|---|
| `PGRST202`, or `42883` naming the function | RPC missing or switched off | The fallback in §2.1 |
| `57014` | Statement timeout: `anon` 3 s, `authenticated` 8 s | Show the list's error state with Retry. Never retry automatically in a loop. |

**Superseded requests.** When typing changes the query, cancel the earlier
HTTP request, not just its result. The phone does this with
`retry(requestTimeout:)`; desktop and web need an abort.

---

## 3. Search and filter semantics

### 3.1 Search, `p_query`

**What the client sends.** The text as typed, trimmed, once typing has
paused for 300 ms (Enter sends at once). Rules:
- Send any query that is not blank.
- No minimum length, and no client-side rewriting.
- A 4–10 digit number needs no special case: FIDE ids are searchable words.
- A client may also offer a player picker. Picking a player sets
  `p_fide_id`, which is a filter, not part of the query.
- Over the limits (§2.3), cut the text instead of sending it: at 200 runes
  (then trim again), and before the 17th distinct word. Count words as the
  fold below does: runs of `[\p{L}\p{N}\p{M}]` (Unicode), lower-cased and
  deduplicated, so punctuation splits. A pasted move list
  `1.e4 e5 2.Nf3 … 6.Re1 b5` is 12 words on whitespace but 18 here, and was
  rejected with `22023`. The shared codec (§11) implements the cut.

**Fold.** Done by `report_search_fold`, on the server only:
1. Lower-case the text. On prod, `İ` lower-cases to `i`.
2. Decompose with NFD and drop the combining marks U+0300–036F. This
   removes every Latin diacritic: é è ê ë ç ş ș ğ ñ å ü ǣ, and so on.
3. Spell out the letters that do not decompose:

   | Letters | Become |
   |---|---|
   | ß ẞ | ss |
   | æ | ae |
   | œ | oe |
   | þ | th |
   | ø | o |
   | đ ð | d |
   | ł ŀ | l |
   | ı | i |
   | ħ | h |
   | ŧ | t |

4. Turn every run of characters that is not a letter or digit, in any
   script, into one space.

Other scripts keep their letters, lower-cased where the script has case.
NFD also drops their combining marks, the same way on both sides: Cyrillic
й→и, ё→е, Greek tonos. This extends the Dart rule in
`lib/screens/standings/standings_search_text.dart`.

**German umlauts.** They match in both directions, as in standings search:
- each query word is also folded with ä→ae, ö→oe, ü→ue;
- the stored text holds both forms.

So `Müller`, `muller` and `mueller` all find both "Müller" and "Mueller".

**Words.** The folded query is split on spaces, and duplicate words are
dropped. Every word must be a **substring** of the game's searched text, in
either umlaut form. The words combine with AND, word order does not matter,
and different words may match different fields.

**Searched text.** The folded form of each of these:
- both players' names, as stored in `games.players`;
- `games.name`;
- the opening: `games.opening_name`, else the PGN `[Opening]` tag;
- the ECO: `games.eco`, else the PGN `[ECO]` tag;
- both players' teams, titles, federations and FIDE ids;
- the event's names: `tours.name` and `group_broadcasts.name`.

This is **DEFAULT 2**, with titles, federations and FIDE ids added for
parity with tournament search.

**Exact, not fuzzy.** Matching is substring containment after the fold.
`carl` and `sen` both find "Carlsen". There is no typo tolerance and no
ranking, so every result can be checked exactly.

| Query | Finds |
|---|---|
| `magnus carlsen` | "Carlsen, Magnus" |
| `carlsen caruana` | their game |
| `carlsen sicilian` | Carlsen's Sicilians |
| `gm carlsen` | Carlsen's games (titles are words) |
| `1503014` | Carlsen's games (FIDE ids are words) |
| `ind` | Indian players, and every name containing "ind" |
| `caro-kann` | Caro-Kann (the hyphen folds to a space on both sides) |
| `obrien` | **not** "O'Brien", which is stored as "o brien" |
| `karlsen` | **not** "Карлсен": there is no transliteration between scripts |

The FIDE-id filter covers a player's other spellings: 250 FIDE ids appear
under more than one spelling.

A query that folds to nothing (blank or punctuation) is no filter.

### 3.2 Filters

**`p_types`**
- Matches a game carrying one of the tags whose classification still binds:
  `result = status` and `pgnHash = md5(pgn)`. This is today's
  `reportClassificationBinds`, now stored by the trigger.
- Only the 10 keys are accepted: `missed_chance`, `brilliant`,
  `upside_down`, `comeback`, `one_blunder`, `great_escape`, `domination`,
  `squeeze`, `miniature`, `marathon`.
- Clients map retired link keys (`deadlock`) to All before calling.
- **DEFAULT 3:** multi-select.
- A game with no classification, or a stale one, matches no type. It is
  still listed under All.

**`p_fide_id`**
- Matches either side's `players[i].fideId`, compared as an integer string.
  A stored `1503014.0` counts as `1503014`.
- Covers every spelling of that player.
- A side without a FIDE id never matches.

**`p_color`**
- Requires `p_fide_id`. The player must be on that side.

**`p_player_results`**
- Requires `p_fide_id`. Win, draw or loss for the side the player is on, or
  only the `p_color` side when that is set.
- If the same id is on both sides (a data bug), either side can match.
- It is ANDed with `p_results` if both are sent.

**`p_results`**
- The absolute result: `white` (1-0), `black` (0-1), `draw` (every draw
  spelling).
- `1-0`, `0-1`, `1/2-1/2` and `½-½` are accepted as aliases.

**`p_time_controls`**
- Matches the event's list, `group_broadcasts.time_control` through the
  tour. That is what `Games.timeControl` and the card's glyph show (see
  AGENTS.md).
- Mapping: `standard` and `classical` → standard; `rapid` → rapid; `blitz`
  and `bullet` → blitz.
- A tour with no group broadcast, or any other label, is `unknown`. On prod
  that is 54 reports.
- **UI rule:** the UI offers three chips. All three selected means "off", so
  send null, as the Events filter and the URL codec do. `unknown` exists for
  completeness and is not shown in the UI.
- An unknown time control matches only `unknown`.

**`p_eco`**
- The effective ECO is what the card shows: `games.eco`, else the PGN
  `[ECO]` tag. Only `A00`–`E99` counts.
- `B90` is a code.
- `B9` is B90–B99, and `B` is B00–B99.
- `B20-B99` is a range. A partial low end pads with 0 and a partial high end
  with 9, so `B2-C` is B20–C99.
- `?` means no ECO. A game without a valid ECO matches only `?`.

**`p_rating_min`, `p_rating_max`** (both inclusive)
- **Average** (the default) is `effectiveAverageGameRating`:
  - an unrated side counts as 1800;
  - the result is `round(((w+b)::numeric)/2)`, rounding half away from zero;
  - this is the same value as card order.
- **Max** is the higher known rating.
- Unrated means missing, non-numeric or ≤ 0, as `Player.fromJson` reads it.
- Average: the 1800 fallback places an unrated game in the range rather than
  dropping it.
- Max: a game with no rating fails any bound.

**`p_feds`**
- Matches either side's `fed`, upper-cased.
- A side without a federation never matches.

**`p_titles`**
- Matches either side's `title`, upper-cased: GM, IM, WGM and so on.
- An untitled side never matches.

**`p_tour_ids`**
- Matches a game in one of these tours.
- An event's categories are its tours, so a client picks an event by
  sending all of them.

**`p_date_from`, `p_date_to`** (inclusive UTC days)
- The day is the one the card is listed under: `last_move_time` in UTC, else
  `game_day`, else `date_start`. A game with none of the three, or with an
  infinite time, falls back as far as 1970-01-01 (prod has none).
- The legacy `?date=` link means `from = to = date`.
- The 128 reports with no `last_move_time` are found under their
  `game_day`.

All lists always exclude mirror copies and unfinished games (§1).

**Not offered, and why:**
- **Live, Finish:** every report is finished.
- **Online/OTB:** `lichess_id` marks 94.7% of reports as online, OTB Lichess
  broadcasts included, so nothing reliable backs this filter.
- **Year:** replaced by dates.
- **Sort:** there is one order (§4).
- **Per-day counts:** call `count_report_games` with `from = to = day`.

---

## 4. Order, cursor and paging

**Order**
- `last_move_time desc nulls last`, then `id` ascending in byte order
  (`collate "C"`). Every report id is ASCII, so this is Dart's
  `String.compareTo` order.
- `infinity` sorts first and `-infinity` after every finite time. Prod has
  neither.
- The order is total. Real ties exist: one timestamp has 150 games.

**Cursor: always the last row of the page, exactly as returned.**
- `p_after_time` is that row's `last_move_time` JSON string, passed through
  untouched. Never parse it, and never use `GamesTourModel.lastMoveTime`.
  - A web `DateTime` keeps only milliseconds. 34,937 reports have
    sub-millisecond times, and a millisecond cursor skips rows.
  - `GamesTourModel.lastMoveTime` falls back to `game_day`.
- `p_after_id` is that row's `id`.
- If the last row's `last_move_time` is null, send `p_after_time = null`
  together with `p_after_id`. The walk continues among undated games by id.

**End of the list:** a page with fewer than `p_limit` rows, counted as
returned, before any client-side skip. A full last page costs one extra,
empty request.

**What the client may still do**
- Regroup and re-sort the loaded cards for display. Today that is UTC day,
  then average rating, then id, as all apps do.
- Whatever it shows, the cursor comes from the last row **as returned**.

**Guarantees**
- **Full pages.** Every row is a report that matches every filter. A row
  whose game is gone (only while maintenance is off) is read past, so it
  never ends the list early.
- **No duplicates and no skips** across one traversal, for rows whose
  `last_move_time` and membership do not change during it. The keyset is
  strict and total. A full walk of prod's 81,388 reports, 11,627 pages at
  limit 7, was checked against a single sort. It covered every tie group
  and the null segment.
- **New reports while paging.**
  - A report newer than the first page, or one that lands behind the cursor
    (prewarm writes reports up to 24 h after the last move), appears on
    refresh.
  - It never causes a skip or a repeat among the rows already walked.
- **A row whose `last_move_time` changes mid-walk** (very rare) can appear
  twice or not at all in that traversal. Clients keep deduplicating by id.

**Count.** `count_report_games(...)` takes the same filters. It is a
separate call; the page call never counts.

---

## 5. Examples

```
-- First page, everything
search_report_games()

-- Next page (cursor = last row, exactly as returned)
search_report_games(p_after_time => '2026-12-19T15:50:48.646574+00:00', p_after_id => 'hvrCmh7R')

-- "carlsen", blitz, Missed Chance or Comeback, October
search_report_games(p_query => 'carlsen', p_time_controls => '{blitz}',
  p_types => '{missed_chance,comeback}', p_date_from => '2026-10-01', p_date_to => '2026-10-31')

-- Carlsen with Black, games he did not lose, Sicilian (B20-B99)
search_report_games(p_fide_id => 1503014, p_color => 'black',
  p_player_results => '{win,draw}', p_eco => '{B2-B9}')

-- No ECO, or an English (A10-A39)
search_report_games(p_eco => '{?,A1-A3}')

-- Average rating 2600+, an Indian player, draws
search_report_games(p_rating_min => 2600, p_feds => '{IND}', p_results => '{draw}')

-- How many reports mention "olympiad"
count_report_games(p_query => 'olympiad')
```

---

## 6. What the clients change

**Remove these.** The server does them now:
- the status-set gate (`_kFinalStatuses` / `kReportFinalStatuses`). It would
  drop every `½-½` row. `GameStatus` already reads `½-½` and `1/2` as draws.
- `reportClassificationBinds`.
- the loop that keeps loading pages while a search has no hits, along with
  its "Looking through older reports" state.

**Keep `hasSavedGameReport` as an assertion.** A row that fails it is
skipped, and paging goes on. On prod it rejects nothing the server
predicate accepts:
- 0 of 81,334 rows lack a `$240`–`$247` NAG;
- 0 rely only on the legacy marker;
- 0 hold more than one game.

The mainline-only and same-move-eval parts are re-measured in the
verification matrix.

**Missed Chance time scramble (`missedChanceTopicSelection`).** This Dart
code parses PGN clocks through the secondary-period correction and has no
SQL copy. It applies **per tag**:
- A game is dropped only when **every** selected type it carries (from the
  bound tags) is `missed_chance` and the scramble rule excludes it.
- If the game also carries another selected type, it stays, and its story
  opens on that type.
- Only lists that include `missed_chance` can have short pages, and their
  `count_report_games` can count a few more games than the list shows. The
  cursor still comes from the last returned row.
- Open question 3 would remove this rule from the clients.

**Story plies.** Use the first selected type the game carries that survives
the rule above, in this order:

```
missed_chance, brilliant, upside_down, comeback, one_blunder,
great_escape, domination, squeeze, miniature, marathon
```

Read the ply from `report_game_classification.evidence`, as today.

**Parse `game_day` as a UTC date.** `DateTime.parse('YYYY-MM-DD')` is local
midnight, so east of UTC an undated card would be listed under the day
before.

---

## 7. The full filter × search matrix

There are 14 dimensions:
- Q, search;
- T, types;
- P, player, with its sub-dimensions C (colour) and PR (player result),
  which are valid only with P;
- R, result;
- TC, time control;
- E, ECO;
- RA, rating, with its basis;
- F, federation;
- TI, title;
- EV, events;
- D, dates;
- the cursor, i.e. pages.

Every combination is defined: it is the AND of the rows in §3.2, with each
row's values ORed. Five combinations are forbidden, and each is an explicit
`22023`, never an empty list:
- C without P;
- PR without P;
- rating min above max;
- date from after to;
- a cursor time without an id.

**Verification (Phase 2, read-only on prod).** For each case below, the
RPC's full concatenated result at `p_limit` 30 and at 7, plus
`count_report_games`, must equal the ground truth as an ordered id list:
zero missing, zero extra, zero duplicates.

1. **Singles.** Each dimension alone, with each meaningful value:
   - Q:
     - one word, two words, and reversed name order;
     - diacritics, both umlaut directions, and Cyrillic;
     - an event word, an opening, an ECO, a title, and a FIDE id;
     - a one-letter word and a no-match word.
   - T: each of the 10 types, and combinations of them.
   - P: a FIDE id with several spellings.
   - C: white and black.
   - PR: each subset.
   - R: each subset, including the `½-½` rows.
   - TC: each list, and `unknown`.
   - E: a code, a family, a letter, a range, `?`, and a range plus `?`.
   - RA: min, max, and both; each basis; unrated sides.
   - F, TI, EV: one value and several values.
   - D: one day, a range, and a day holding undated rows.
2. **Pairs.** Every pair of dimensions, without Q, with a common word and
   with a rare word.
3. **Higher orders.** A seeded sample of three to six dimensions, with and
   without Q. It always includes:
   - name + type + date;
   - player + colour + result + ECO;
   - rating + federation + title + time control.
4. **Edge cases:**
   - the 150-game timestamp tie across a page boundary (limit 7);
   - the undated rows at the end;
   - `is_mirror` copies, which must never appear;
   - stale classifications, where `pgnHash` ≠ `md5(pgn)` (16.5k rows): in
     All, in no type;
   - classification result ≠ status (55 rows);
   - "Lastname, Firstname" versus "Firstname Lastname";
   - Keßler, Hellebø, Bård, Türkiye, Müller/Mueller, İ, ı, ș;
   - Cyrillic names.

**Ground truth, independent of `report_search`.**
- Build the report id set **once** per run, in two parts:
  - the three indexed statuses, through `games_saved_reports_page_idx`;
  - the legacy-draw rows (`½-½`, `1/2`), from one sequential read that is
    saved for the run.

  No index covers the legacy draws, so a single query over all five
  statuses times out.
- Each filter in §3.2 is then written by hand against `games`:
  - `players->0` and `players->1`;
  - `md5(pgn)` for types;
  - the PGN tag fallbacks;
  - the joins to `tours` and `group_broadcasts`.
- The ground truth never reads `report_search` or the row builder, so a
  fault in either shows up as a difference.
- **The fold is checked on its own.** One fixture,
  `test/fixtures/report_search_fold.json` (input → folded), is run through
  both `report_search_fold` and the Dart standings fold. Like
  `repertoire_position_keys_fixture_test`, this catches a fold bug that
  would otherwise hit both sides of the comparison the same way.
- The matrix script is `scripts/reports_search_matrix.py` (read-only on
  prod; builds its own ground-truth temp table from `games`, `tours` and
  `group_broadcasts`; batches in `REPEATABLE READ` with a 100 s statement
  timeout).

---

## 8. Performance (prod rehearsal, 2026-12-21)

The rehearsal ran on a temporary copy, rolled back afterwards: 81,376 rows,
about 33 MB of heap. Every query ran twice and the warm time is shown. The
temp copy read from local buffers, so the real table can only be faster.
Planning takes under 1 ms; the old `games` read planned for 13–25 ms.

| Case | Page | Count |
|---|---|---|
| First page; a deep page (cursor) | 1.7 ms | — |
| `carlsen`, `magnus carlsen`, `Müller`, `kessler`, `türkiye`, `sicilian`, `gm carlsen`, `1503014` | 1.7–5 ms | 1–32 ms |
| No-match word | 1.3 ms | 0.9 ms |
| `olympiad` (event word, older games) | 86 ms | 8 ms |
| One letter `b`; two letters `li` | 1.8 ms; 1.8 ms | 84 ms; 56 ms |
| Three words | 4 ms | 2.7 ms |
| Each filter alone: type, player, colour, player result, result, time control, ECO, rating, federation, title, day | 1.6–7 ms | 1–74 ms |
| October range | 23 ms | 7.4 ms |
| Combinations | 1.3–63 ms | 1–31 ms |

**Before, for comparison:**
- A search with no match downloads about 81k reports, 30 rows per request.
- The old table read costs 300–800 ms for one walk that matches nothing.

**Write path:**
- A write to a finished game that changes a column the row reads costs
  about 0.35–0.45 ms (the real row builder over 2,000 reports). Live moves
  never fire the trigger.
- An event rename, regrouping or time-control change costs the writer one
  small upsert into `report_search_dirty_tours`. It never fans out inside the
  data hub's request.
- pg_cron rewrites the event's reports in the background: about 3 s for the
  Olympiad (3,403 reports), the largest event (prod rehearsal).

---

## 9. Backwards compatibility and operations

- **Old app builds keep working unchanged.** Their direct `games` read,
  `games_saved_reports_page_idx`, `report_games_by_type` and the
  classification writer are all untouched.
- **No existing column, index, constraint or row changes** in `games`,
  `tours` or `group_broadcasts`. The only additions are the AFTER triggers
  described in the migration header, which write only `report_search`.
- **Concurrency.**
  - A games write updates its own row in its own transaction. Two writes to
    one game are serialised by the games row lock.
  - An event change only queues the event's tours. pg_cron
    (`call report_search_process_dirty()`, every minute) rewrites them through
    `report_search_refresh`, 200 rows per transaction, so it never holds
    games rows for more than about 100 ms.
  - From `20261222140000_report_search_queue_races.sql` on (check
    `supabase_migrations.schema_migrations` for whether it is applied): the
    refresh never waits for a busy games row (`FOR SHARE NOWAIT`). The tour
    stays queued and is tried again the next minute. A tour leaves the queue
    only after a pass that started over two minutes after it was queued, so a
    games write that read the old event name is corrected even when its
    report is new.
  - Nothing takes an advisory lock, and no trigger path waits on another
    table's writers, so the triggers cannot deadlock with ingest.
  - Four races were reproduced in two sessions. Each ended with zero drift.
  - The migration takes `tours`, `group_broadcasts` and `games` at once,
    in writers' order, before creating the triggers. It gives up after 3 s
    rather than queue writers behind it.
  - Event names and time controls reach search within about a minute.
    Everything else is exact at commit.
- **Off switch.**
  1. Switch the RPCs off first: replace both bodies with ones that raise
     `42883`. Never REVOKE.
  2. Then, if needed, stop maintenance:

     ```
     alter table public.games disable trigger report_search_sync_ins;
     alter table public.games disable trigger report_search_sync_upd;
     alter table public.games disable trigger report_search_sync_del;
     alter table public.tours disable trigger report_search_sync_tour;
     alter table public.group_broadcasts disable trigger report_search_sync_event;
     select cron.unschedule('report-search-dirty-tours');
     ```

  3. After re-enabling, run the backfill again.
- **Deploy order:**
  1. The migration.
  2. The backfill.
  3. `report_search_drift(true)` must return zero rows. The backfill file
     refreshes anything a first pass reports, then checks again.
  4. The clients.
- **Backstop.** Run `report_search_drift(true)` on a schedule, and repair what
  it finds with `report_search_refresh(ids)`. These paths bypass the triggers
  and need the backfill again afterwards:
  - `TRUNCATE`;
  - `session_replication_role = replica`;
  - disabling a trigger.
- **Future schema changes.** The games trigger's `WHEN` names 13 `games`
  columns, so `ALTER COLUMN … TYPE` on any of them needs the trigger dropped
  and recreated.

---

## 10. Open questions for Berkay

1. **Triggers on `games`, `tours` and `group_broadcasts`.**
   - They make the search exact and fast (§8), and they write only
     `report_search`.
   - Without them, the only option is partial indexes on `games`. The
     planner then misestimates the subset as 1 row, every filtered walk reads
     about one 8 KB heap page per report, and a search that matches nothing
     stays at 300–800 ms.
2. **Time-control basis.**
   - The default is the event label: what the card shows, and what
     AGENTS.md says filters use.
   - Desktop asked for the per-game pool (`ratingPoolForGame`). It differs
     on about 7.2k reports and would be a fourth copy of that rule, in SQL.
   - Decide before the clients ship: changing it later changes results.
3. **Missed Chance scramble flag.** Have the analysis Worker add
   `missedChanceTopic: {include, ply}` to the stored classification. The key
   is additive, and the version stays 1. The trigger stores it, so Missed
   Chance pages become full and the client rule goes away.
4. **`½-½` reports have no type.** The classification writer accepts only
   `1-0`, `0-1` and `1/2-1/2`, so these 441 games appear only under All.
   Widening the writer is a separate change.
5. **Date filter on the listed day.** This adds 128 undated reports to day
   links that miss them today. Confirm.
6. **Rating basis.**
   - The default is the average with an 1800 fallback, matching card order
     and the desktop ask.
   - The web tournament filters use the higher rating; that is
     `p_rating_basis = 'max'`.
7. **The hub's DEFAULTS 1–5:**
   1. `½-½` counts as a draw.
   2. Search covers players, game name, event and opening/ECO. This contract
      also adds titles, federations and FIDE ids.
   3. Report types are multi-select.
   4. Filters do not persist; the web URL holds them.
   5. Filtering is free.

---

## 11. Links

A Reports link carries the whole query, so a shared or pasted link opens the
same list on the phone, desktop and app.chessever.com.

- **Codec.** `lib/screens/for_you/discovery/models/reports_address_codec.dart`
  is a byte-for-byte copy of desktop's canonical
  `lib/desktop/reports/reports_query.dart` (`chessever_frontend_desktop`).
  It is pure Dart with no imports. Change it on desktop first, then copy it
  here unchanged. The phone maps it to its own `ReportsQuery` in
  `models/reports_link.dart`; `app_destination.dart` (open) and
  `reports_share.dart` (share) both go through it.
- **Path.** `/app/reports[/<type|all>]`. The type is read case-insensitively.
  An unknown or retired type (`deadlock`) opens All. The codec writes the
  bare `/app/reports` for the default list, `/app/reports/<type>` for one
  type, and `/app/reports/all` for anything else.
- **Keys.** Each key is validated on its own: an invalid value is dropped and
  the other keys are kept. Defaults are omitted. A key the table does not
  list makes the phone leave the link to the website, like every catalog
  route.

| Key | Value | RPC parameter |
|---|---|---|
| `q` | search text, cut as in §3.1 | `p_query` |
| `types` | comma-separated type keys, when more than one is selected | `p_types` |
| `player` | positive FIDE id | `p_fide_id` |
| `color` | `white` or `black`; needs `player` | `p_color` |
| `result` | absolute `white,black,draw` | `p_results` |
| `presult` | player-relative `win,draw,loss`; needs `player` | `p_player_results` |
| `tc` | `standard,rapid,blitz`; `classical` reads as `standard`; all three selected is omitted | `p_time_controls` |
| `eco` | codes, families, ranges or `?`, comma-separated (`B90,B20-B99,?`) | `p_eco` |
| `elo` | inclusive `lo-hi`, either end open (`2500-`, `-2700`) | `p_rating_min`, `p_rating_max` |
| `basis` | `max`, only with an `elo` bound (average is the default) | `p_rating_basis` |
| `date` | one UTC day `YYYY-MM-DD` (the legacy form, still written for one day) | `p_date_from` = `p_date_to` |
| `from`, `to` | inclusive UTC days, when the range is not one day | `p_date_from`, `p_date_to` |
| `fed` | comma-separated three-letter federation codes | `p_feds` |
| `title` | comma-separated titles | `p_titles` |
| `event` | comma-separated tour ids (an event's categories) | `p_tour_ids` |

- **Old links.** `/app/reports/<type>`, `/app/reports/all` and their
  `?date=` forms open the same list as before. One difference: a bad date
  or type no longer sends the link to the website; that key is dropped.
- **Example.**
  `https://chessever.com/app/reports/all?q=carlsen&types=brilliant,comeback&tc=blitz&elo=2600-&date=2026-12-20`

