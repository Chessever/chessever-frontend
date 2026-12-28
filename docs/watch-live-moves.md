# Live moves on the Apple Watch: plan for the next version

Written 27 December 2026, after iPhone 40.13.1 went to review.

Update, same day: the cause below is proven against our own project (old label 500, new
label joined), and steps 1 to 4 are built on this branch, checked in the simulator only.

## Today

The watch asks for the games again about every 10 seconds, because its live connection
fails. A move can therefore show up to 10 seconds late. A real watch does not allow the
phone's kind of live connection (WebSocket), so the watch uses "long polling": it asks,
and the server holds the answer back until a move arrives. Supabase supports this.

## Why the server answers 500

The mistake is most likely ours, and small. The first message, "tell me about these
games", is labelled `application/x-ndjson`. Under that label the service expects each
line to be either a list starting with `[` or base64. We send plain JSON starting with
`{`. The service tries to read it as base64 and crashes: error 500.

- Source: `Phoenix.Transports.LongPoll.publish` in Phoenix 1.8.18, the version in
  Supabase's current lock file. Read there, not yet proven against our project.
- Our test server accepted any label, so the tests could not catch it.

## The smallest fix

1. Send the message as `application/json`. One line. No server change, no migration.
2. Ask only for the columns the watch shows. Without that, every move carries the
   whole game text: about 5 KB at the end of a rapid game instead of about 0.5 KB.
3. Listen only to boards near the screen (about 12), not to 60.
4. Make the test server as strict as the real one, so this cannot come back.

The 10-second reading stays as the safety net. The release run already tests the real
connection and must then say "Live stream works".

## What it costs the database

Counted from the code, not measured on the live database.

| For each open watch | Now | After the fix |
|---|---|---|
| Reading games | about 6 times a minute, up to 60 rows each | once when a page opens |
| Followed players as well | about 12 more reads a minute | once |
| Failed connection attempts | about 6 a minute | none |
| Live subscription | none | one per open list |

- With 100 watches open during play: about 10 to 30 reads a second now, close to none
  after the fix.
- The price of the fix: for every move, the database checks once per listener whether
  they may see it. A phone with a tournament page open costs the same today, so a watch
  counts like one more phone.
- Supabase's own limits: 10,000 connections at once on the Pro plan, and it advises
  another method from about 3,000 listeners to the same changes.
- To check before the release, read only: how busy Realtime is during a big round.

## A stream of our own

Only if step 1 fails against the real server, or if thousands of watches listen at once.
Then the server would announce each move once to everybody (Supabase Broadcast), instead
of checking per listener. That needs a trigger on the `games` table, which is written to
constantly during play, so it needs its own plan and the owner's yes.

## Recommendation

Do steps 1 to 4 in the next iPhone version. Do not pull 40.13.1 out of review for it:
the watch works without it, only up to 10 seconds late.

## Also for the next Apple Watch version

Found while building the Android watch app, decided on 28 December 2026. No release for
them alone: they go out together with this branch.

- **After checkmate the evaluation bar is full for the winner.** Done in the shared rules
  and in Swift, on this branch.
- **A round that starts while its tournament is open does not appear.** `RoundBoards.run`
  reads the rounds once and stops when no board is in play, so the page must be left and
  opened again. To do in Swift, as `RoundBoards.kt` does it: read the rounds again about
  every five minutes, about each minute while a round is due and has no move, each watch
  with a few random seconds. Boards already read must be read again when the round has
  moved on, or their old "not started" row hides that they are live.

Found by the reviewer of the Android watch app, in code that the Apple app shares:

- **Moves missing after a quick swipe to the next board.** `WatchModel.catchUp` gives up when
  the same game is already being read, also when that read has just been called off. Let the
  second call wait for the first, and start only once the game has a position.
- **A game listed twice.** `Feed.all` reads page by page; pairings published in between push
  a row onto the next page as well. Keep each id once.
- **A stream that joins and breaks at once** clears the waiting time in `LiveGames.run`, which
  becomes a read about every two seconds. Clear it only after the stream held for a minute.

**Lost changes, done on this branch (28 December 2026).** Under load the live feed drops
changes for up to three minutes and says nothing. With live moves working, the watch would
show that as a clock at zero that jumps back. `LiveGames.findLost` reads the games on screen
when a clock reaches zero or the feed falls silent, by the same rule as the phone. It trusts the
watch's own time, which an Apple Watch keeps right; the phone and Wear OS check theirs. While live
moves do not work (40.13.1), the ten-second reading hides the fault.
