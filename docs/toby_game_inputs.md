# Toby: players, day and running clock

Toby 2.3 can use who plays and the exact clocks. The phone sends them only
while the Remote Config parameter `toby_game_inputs_enabled` is `true`
(`lib/services/toby/toby_game_inputs_switch.dart`). Unpublished or `false`:
requests are the same as before these fields existed.

With it on, `POST /api/next-move` also carries:

- `game.whiteFideId`, `game.blackFideId` (digits) and `game.date`
  (`YYYY-MM-DD`), for broadcast games only. An unknown side is left out;
  without any id or a whole date, all three are.
- At the live position, the clocks the relay reports, counted down at the
  checkpoints in `tobyClockCheckpoint`. Off, the live position sends the last
  clocks in the PGN.

Every field is part of `TobyRequest.cacheKey`, so readings with and without
them never share an entry. The Toby release is not in the key: that cache is
in memory only, and an app left open can show a reading from before a release
switch until it restarts.

## Turning it on

The order agreed for all of Toby 2.3; each step waits for the one before:

1. The new Toby service, still on 2.0.
2. Gamebase, which then accepts the three `game` fields. An older one answers
   400 to them; the phone then asks once more without them, so every position
   costs a wasted request.
3. `TOBY_RELEASE=2.3` on the service, confirmed running. On 2.0 the player
   history does nothing, and the clock refreshes only cost extra requests.
4. The app releases, with the switch off.
5. The website and desktop switch.
6. Last, if all is well, the phone: Firebase project `chessever-53078` >
   Remote Config, create `toby_game_inputs_enabled` (Boolean), publish `true`.

Open apps follow within moments; others at their next start, at most an hour
after their last fetch.

Going back, the switches come first: publish `false` here and turn off the
website and desktop switch, and only then set `TOBY_RELEASE` back to 2.0 or
roll Gamebase back. An offline phone keeps its last value until it connects.
