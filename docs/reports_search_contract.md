# Reports search contract (Trello #1535)

One server contract for Reports search and filters on the phone, desktop and
app.chessever.com. The apps call two RPCs on Supabase production
(`oelbsuggrzyqwzmvidju`) and show what comes back. They never filter the
result again (one exception: the Missed Chance time-scramble rule, see
"Client rules that stay").

- Migration: `supabase/migrations/20261221120000_report_search.sql` (this repo owns it)
- Backfill: `supabase/manual/20261221120200_report_search_backfill.sql`
- Scratch test: `supabase/tests/report_search.sql`

**Status (2026-12-21): designed and rehearsed on prod inside a rolled-back
transaction. Not applied.** Applying it needs Berkay's go.

Items marked **DEFAULT** are hub defaults pending Berkay's answer. Each one
is a single switch in the SQL.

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
**DEFAULT 1:** `½-½` counts as a draw. 441 reports stored as `½-½` were
invisible on every platform.

`report_search` holds one row per saved report, with nothing missing and
nothing extra:
- A trigger keeps it in step with `games` inside the same transaction.
- `report_search_drift()` proves the result against the ground truth.

---

## 2. The RPCs

```
search_report_games(
  p_query          text        default null,
  p_types          text[]      default null,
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
  p_date_from      date        default null,  -- inclusive UTC day
  p_date_to        date        default null,  -- inclusive UTC day
  p_after_time     timestamptz default null,  -- cursor: last row's last_move_time
  p_after_id       text        default null,  -- cursor: last row's id
  p_limit          integer     default 30     -- clamped to 1..100
) returns setof games

count_report_games(<the same filters, no cursor or limit>) returns bigint
```

**General rules**
- Both RPCs are `SECURITY INVOKER` and `STABLE`, and can be called by `anon`
  and `authenticated`.
- `null`, an empty array, and an array of blanks all mean the filter is off.
- Active filters combine with **AND**. The values inside one filter combine
  with **OR**.
- A page returns at most `p_limit` rows.

### Calling through PostgREST

```dart
client.rpc('search_report_games', params: {...})
      .select('<the usual games columns>, tours!games_tour_id_fkey(...)');
```

- **Send no `order=`.** On a function that returns `games`, PostgREST answers
  `42703 column games.last_move_time does not exist` (checked against
  `report_games_by_type` on prod, 2026-12-21).
- The function already returns rows in contract order, and PostgREST keeps
  that order. A client that re-sorts a page must use the same order: §4,
  with ids compared code unit by code unit.
- Embeds and `select=` work as they do on the `games` table, so
  `Games.fromJson` reads rows unchanged.
- `report_game_classification` is a `games` column. Select it whenever story
  plies are needed.
- Use POST (`rpc(..., params:)`), so arrays travel as JSON.

**Errors**
- `22023` (HTTP 400): a value the contract does not define. Clients should
  never send one. The messages:
  - `p_color needs p_fide_id`
  - `p_player_results needs p_fide_id`
  - `p_eco value … is not an ECO code, family, range or ?`
  - `p_eco range … runs backwards`
  - `p_date_from is after p_date_to`
  - `p_rating_min is above p_rating_max`
  - `p_rating_basis is average or max`
  - `p_query is longer than 200 characters`
  - `p_query has more than 16 words`
  - `p_types holds an invalid report type key`
  - `p_after_time needs p_after_id`
  - unknown words in `p_results`, `p_player_results` or `p_time_controls`
- `PGRST202` or `42883`: the RPC is missing or switched off. Treat it as
  "search unavailable": show the unfiltered list through the legacy table
  read. Never fall back to searching only the loaded pages.

---

## 3. Search and filter semantics

### 3.1 Search, `p_query`

**Fold.** `report_search_fold`, on the server only. Clients send raw text.
1. Lower-case it.
2. Decompose with NFD and drop the combining marks U+0300–036F. This removes
   every Latin diacritic: é è ê ë, ç, ş ș, ğ, ñ, å, ü, and so on.
3. Spell out the letters NFD does not decompose:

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

4. `İ` lower-cases to `i̇`, and step 2 turns that into `i`.
5. Every run of characters that is not a letter or digit, in any script,
   becomes one space.

Cyrillic, Greek, CJK and other scripts are kept, lower-cased where the script
has case. This is the Dart rule in
`lib/screens/standings/standings_search_text.dart`.

**German umlauts.** The stored text holds a second form with ä→ae, ö→oe and
ü→ue. So `muller`, `mueller` and `Müller` all find `Müller`.

**Words.** The folded query is split on spaces, and duplicate words are
dropped. Every word must be a **substring** of the game's searched text
(AND). Word order does not matter. A word can match any field.

**Searched text.** The folded form of:
- White's name and Black's name, as stored in `games.players`;
- `games.name`;
- the opening: `games.opening_name`, else the PGN `[Opening]` tag;
- the ECO: `games.eco`, else the PGN `[ECO]` tag;
- both players' team names;
- the event names `tours.name` and `group_broadcasts.name`.

**DEFAULT 2:** players, game name, event, opening and ECO, which is wider
than tournament search because this is a database. Title, federation, rating
and FIDE id are filters, not search words.

**Exact, not fuzzy.** Matching is substring containment after the fold.
- `carl` and `sen` both find "Carlsen". There is no typo tolerance and no
  similarity ranking.
- Every result can be checked exactly against the ground truth.

**What follows from the fold:**

| Query | Finds | Why |
|---|---|---|
| `magnus carlsen` | `Carlsen, Magnus` | word order does not matter |
| `carlsen caruana` | their game | each name is a separate word |
| `carlsen sicilian` | Carlsen's Sicilians | words can match different fields |
| `caro-kann` | Caro-Kann | hyphen folds to a space on both sides |
| `obrien` | not `O'Brien` | stored as "o brien" |
| `karlsen` | not `Карлсен` | no transliteration between scripts |

The FIDE-id filter covers a player's other spellings (250 FIDE ids appear
under more than one spelling).

**Blank query.** A query that folds to nothing (blank, punctuation only) is
no filter. One-letter words are allowed; the client decides any minimum
length and debounce.

### 3.2 Filters

| Param | Matches | Unknown / null data |
|---|---|---|
| `p_types` | The game carries one of the tags, **and** its classification still binds: `classification.result = status` and `classification.pgnHash = md5(pgn)`. This is today's `reportClassificationBinds`, stored by the trigger. Unknown keys simply match nothing. **DEFAULT 3:** multi-select. | No classification, or a stale one, matches no type. The game is still listed under All. |
| `p_fide_id` | Either side's `players[i].fideId`, compared as text (never cast). Covers every spelling of the player. | A side without a FIDE id never matches. |
| `p_color` | Requires `p_fide_id`. The player is on that side. | — |
| `p_player_results` | Requires `p_fide_id`. Win, draw or loss for the side the player is on, and that side only when `p_color` is set. | If the same id is on both sides (a data bug), either side can match. |
| `p_results` | Absolute result: `white` = 1-0, `black` = 0-1, `draw` = any draw spelling. `1-0`, `0-1`, `1/2-1/2` and `½-½` are accepted as aliases. | — |
| `p_time_controls` | The event's list, `group_broadcasts.time_control` through the tour, which is what `Games.timeControl` and the card's glyph show. `standard`/`classical` → standard, `rapid` → rapid, `blitz`/`bullet` → blitz. | A tour with no group broadcast, or a label outside those words, is `unknown`. It matches only when `unknown` is selected, and never vanishes silently. |
| `p_eco` | Effective ECO: `games.eco`, else the PGN `[ECO]` tag (what the card shows). Only a valid `A00`–`E99` code counts. Values: code `B90`; family `B9` = B90–B99; `B` = B00–B99; range `B20-B99` (a partial low end pads with 0, a partial high end with 9, so `B2-C` = B20–C99); `?` = no ECO. | No valid ECO matches only `?`. |
| `p_rating_min`, `p_rating_max` | Inclusive. **average** (default): `effectiveAverageGameRating`, where an unrated side counts as 1800 and the mean is `round(((w+b)::numeric)/2)`, half away from zero, the same as card order. **max**: the higher known rating. | Average: the 1800 fallback applies, so an unrated game is placed, not dropped. Max: a game with no rating fails any bound. Unrated means a rating missing, non-numeric, or ≤ 0, as in `Player.fromJson`. |
| `p_feds` | Either side's `fed`, upper-cased. | A side without one never matches. |
| `p_titles` | Either side's `title`, upper-cased (GM, IM, WGM…). | Untitled sides never match. |
| `p_date_from`, `p_date_to` | Inclusive UTC days on the day the card is listed under: `last_move_time` in UTC, else `game_day`, else `date_start`. The legacy `?date=` link means `from = to = date`. | The 128 reports with no `last_move_time` are found under their `game_day`. Today's filter, on `last_move_time` only, drops them. |

Every app always filters `is_mirror = false` and finished status (§1).

---

## 4. Order, cursor and paging

**Order:** `last_move_time desc nulls last`, then `id` ascending in byte
order (`collate "C"`, which for these ASCII ids is the same as Dart's
`String.compareTo`). The order is total, because id is the primary key and
real ties exist: one timestamp has 150 games.

**Cursor:** the last row of the page.
- Pass `p_after_time = last.last_move_time`, exactly as returned (keep the
  microseconds; pass the string through), and `p_after_id = last.id`.
- If the last row has a null `last_move_time`, pass `p_after_time = null` and
  `p_after_id = last.id`. The next page continues among undated games by id.
- `p_after_time` without `p_after_id` is an error.

**End of the list:** a page with fewer than `p_limit` rows. A page with
exactly `p_limit` rows at the very end costs one more, empty request.

**Guarantees**
- **Full pages.** Every row returned is a report that matches every filter.
  There are no client-side drops (§6 has the one exception).
- **No duplicates and no skips**, across every page of one traversal, for
  rows whose `last_move_time` and membership do not change during it. The
  keyset is strict and total.
- **New reports while paging:**
  - Rows newer than the first page appear on refresh.
  - Rows that land behind the cursor appear on refresh. A report written late
    for an older game (prewarm writes up to 24 h after the last move) belongs
    here.
  - Neither kind can cause a skip or a duplicate among the rows already
    walked.
- **A row whose `last_move_time` changes mid-walk** (very rare; the writers
  keep it) can appear twice or not at all in that traversal. Clients keep
  deduplicating by id, as they do today.

**Count:** `count_report_games(...)` takes the same filters. It is a separate
call; the page call never counts.

---

## 5. Examples

```
-- First page, everything
search_report_games()

-- Next page
search_report_games(p_after_time => '2026-12-19T15:50:48.646574+00:00', p_after_id => 'hvrCmh7R')

-- "carlsen", blitz, a missed chance or a comeback, October
search_report_games(p_query => 'carlsen', p_time_controls => '{blitz}',
  p_types => '{missed_chance,comeback}', p_date_from => '2026-10-01', p_date_to => '2026-10-31')

-- Carlsen with Black, games he did not lose, Sicilian (B20-B99)
search_report_games(p_fide_id => 1503014, p_color => 'black',
  p_player_results => '{win,draw}', p_eco => '{B2-B9}')

-- Games with no ECO, or an English (A10-A39)
search_report_games(p_eco => '{?,A1-A3}')

-- Both players 2600+ on average, Indian federation, draws
search_report_games(p_rating_min => 2600, p_feds => '{IND}', p_results => '{draw}')

-- How many reports mention "olympiad"
count_report_games(p_query => 'olympiad')
```

---

## 6. Client rules that stay

**`hasSavedGameReport`.** Keep it as an assertion: skip a row that fails it,
and do not stop paging. On prod it rejects nothing the server predicate
accepts:
- 0 of 81,334 rows lack a `$240`–`$247` NAG;
- 0 rely only on the legacy marker;
- 0 hold more than one game.

The mainline-only and same-move-eval parts are re-measured in the
verification matrix.

**Missed Chance time scramble (`missedChanceTopicSelection`).**
- This is Dart that parses PGN clocks through the secondary-period
  correction. It has no SQL copy.
- When `missed_chance` is the **only** selected type, clients keep dropping a
  game whose every miss happened in a mutual time scramble. That list alone
  can have short pages; the cursor still comes from the last row the server
  returned.
- When `missed_chance` is selected together with other types, the rule does
  not drop a game.
- Story plies: the first selected type in display order
  (`kReportGameTypeOrder`) that has evidence.
- Open question 3 proposes a stored flag.

**Story plies.** Read from `report_game_classification.evidence` as today.

---

## 7. The full filter × search matrix

There are 13 dimensions:
- Q (search)
- T (types)
- P (player), with its two sub-dimensions C (colour) and PR (player result),
  which are only valid with P
- R (result)
- TC (time control)
- E (ECO)
- RA (rating), with its basis
- F (federation)
- TI (title)
- D (dates)
- the cursor (pages)

Every combination is defined: it is the AND of the rows in §3.2, each value
set ORed inside. Combinations the contract forbids:
- C without P;
- PR without P;
- min > max;
- from > to.

Each of these is an explicit `22023`, never an empty result.

**Verification.** Each case below is compared with independent ground-truth
SQL on prod (read-only) in Phase 2. The comparison takes the RPC's full,
concatenated result at `p_limit` 30 and at 7, plus `count_report_games`, and
requires identical ordered id lists: zero missing, zero extra, zero
duplicates.

1. **Singles:** every dimension alone, with each meaningful value:
   - Q: one word, two words, reversed name order, diacritics, Cyrillic, an
     event word, an opening word, an ECO, a one-letter word, a no-match word;
   - T: each of the 10 types and combinations;
   - P: a FIDE id with variant spellings;
   - C: white, black;
   - PR: each subset;
   - R: each subset, including `½-½` rows;
   - TC: each list and `unknown`;
   - E: a code, a family, a letter, a range, `?`, and a range plus `?`;
   - RA: min, max, both, each basis, and rows with unrated sides;
   - F, TI: single and multiple values;
   - D: one day, a range, and a day holding null-`last_move_time` rows.
2. **Pairs:** every pair of dimensions, without Q and with Q (one common
   word and one rare word).
3. **Higher orders:** a seeded sample of triples to sextuples, with and
   without Q, including:
   - name + type + date;
   - player + colour + result + ECO;
   - rating + federation + title + time control.
4. **Edge cases:**
   - the 150-game timestamp tie across a page boundary (limit 7);
   - null-`last_move_time` rows at the end of the list;
   - `is_mirror` copies, which must never appear;
   - a stale classification, `pgnHash` ≠ `md5(pgn)` (16.5k rows): in All, in
     no type;
   - result ≠ status (55 rows);
   - "Lastname, Firstname" vs "Firstname Lastname";
   - Keßler, Hellebø, Bård, Türkiye, İ, ı, ș;
   - Cyrillic names.

### Ground truth (independent of `report_search`)

```sql
with g as (
  select g.*,
         case when g.status = '1-0' then 'white' when g.status = '0-1' then 'black' else 'draw' end as res,
         coalesce((g.last_move_time at time zone 'UTC')::date, g.game_day, g.date_start) as day,
         t.name as tour_name, gb.name as event_name, gb.time_control as event_tc
  from public.games g
  join public.tours t on t.id = g.tour_id
  left join public.group_broadcasts gb on gb.id = t.group_broadcast_id
  where g.status in ('1-0','0-1','1/2-1/2','½-½','1/2') and not g.is_mirror
    and g.pgn like '%[\%eval %'
    and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
)
select id from g
where <each active filter written directly against games / players jsonb / PGN tags>
order by last_move_time desc nulls last, id collate "C";
```

The matrix writes each filter from §3.2 by hand against the `games` columns:
- `players->0/1`;
- `md5(pgn)` for types;
- the PGN-tag fallbacks;
- the event join.

It never reads `report_search`, so a fault in the trigger or the row builder
shows up as a difference.

---

## 8. Performance (prod rehearsal, 2026-12-21)

**How it was measured**
- Temporary copy of the table, rolled back; 81,376 rows; ~30 MB heap.
- Every query below ran twice; warm times are shown.
- The temp copy read from local buffers, so the real table can only be
  faster.
- Planning time is under 1 ms (the old games read plans for 13–25 ms).

| Case | Page | Count |
|---|---|---|
| First page, deep page (cursor) | 1.3 ms | — |
| `carlsen`, `magnus carlsen`, `kessler`, `türkiye`, `sicilian` | 1.5–3 ms | 1–27 ms |
| No-match word (`zzqqxx`) | 1.0 ms | 0.8 ms |
| `olympiad` (event word, old games) | 80 ms | 5 ms |
| One letter `b` / two letters `li` | 1.6 / 3.5 ms | 44 / 57 ms |
| Three words (`open 2026 kumar`) | 3.2 ms | 2.6 ms |
| Types, player, colour, player result, results, TC, ECO, rating, federation, title, day | 1.2–6 ms | 1–55 ms |
| October range | 18 ms | 7.5 ms |
| Combos (carlsen + one_blunder + blitz; 2600+ draw B; olympiad IND white; no-match + rapid) | 1–6 ms | 1–35 ms |

Today, a search that matches nothing downloads all ~81k reports in 30-row
pages. The old table read costs 300–800 ms for a single no-match walk.

**Write path**
- About 0.5 ms per write to a finished game that changes a column the row
  reads (rehearsed with the real row builder over 2,000 reports).
- Live moves never fire the trigger.
- An event rename rewrites that event's report rows: about 2.3k rows for the
  largest, about 1 s, once.

---

## 9. Backwards compatibility

- Old app builds keep their direct `games` read, `games_saved_reports_page_idx`,
  `report_games_by_type` and the classification writer. Nothing they read
  changes.
- No column, index, constraint or row of `games`, `tours` or
  `group_broadcasts` changes. The only additions are the triggers described
  in the migration header.
- **Off switch:**
  - Replace the two RPC bodies with ones that raise `42883`. Clients fall
    back to the legacy unfiltered read.
  - `alter table public.games disable trigger report_search_sync_ins, ...`
    stops maintenance.
  - Never REVOKE.
- **Deploy order:**
  1. The migration.
  2. The backfill.
  3. `report_search_drift(true)` must return zero rows.
  4. The clients.

  Clients call the RPC only for a non-default query. Probing for `PGRST202`
  or `42883` keeps builds working against a backend without it.

---

## 10. Open questions for Berkay

1. **Triggers on `games`, `tours` and `group_broadcasts`.**
   - They are what make the search exact and fast (§8).
   - They write only `report_search`.
   - Alternative without triggers: partial indexes on `games` alone. The
     planner misestimates the subset as 1 row, every filtered walk reads
     about one 8 KB heap page per report, and no-match searches stay at
     300–800 ms.
2. **Time-control basis.**
   - The default is the event label, which is what the card shows and what
     AGENTS.md says filters use.
   - Desktop asked for the per-game pool (`ratingPoolForGame`). It differs on
     about 7.2k reports.
   - That would be a fourth copy of the pool rule, in SQL. Decide before the
     clients ship, because changing the basis later changes results.
3. **Missed Chance scramble flag.**
   - Have the analysis Worker add `missedChanceTopic: {include, ply}` to the
     stored classification. This is an additive key; version stays 1.
   - The trigger can then store it, and Missed Chance pages become full too.
4. **`½-½` reports get no type.** The classification writer accepts only
   `1-0`, `0-1` and `1/2-1/2`, so these 441 games appear under All only.
   Widening the writer is a separate change.
5. **Date filter on the listed day.** Dates use `game_day` when
   `last_move_time` is null. That adds 128 reports to day links that miss
   them today. Confirm.
6. **Rating basis.** Average with the 1800 fallback is the default, as card
   order and desktop ask. Web tournament filters use the higher rating
   (`p_rating_basis = 'max'`).
7. **DEFAULTS 1–5** from the hub:
   1. `½-½` counts as a draw.
   2. Search covers players, game name, event and opening/ECO.
   3. Report types are multi-select.
   4. Filters are not persisted; the web URL holds them.
   5. Filtering is free.
