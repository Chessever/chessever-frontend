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

1. The live Gamebase accepts the three `game` fields. An older one answers 400
   to them; the phone then asks once more without them, so every position
   costs a wasted request.
2. Firebase project `chessever-53078` > Remote Config: create
   `toby_game_inputs_enabled` (Boolean), publish `true`.

Open apps follow within moments; others at their next start, at most an hour
after their last fetch. Publish `false` to go back, and do that before rolling
Gamebase back: an offline phone keeps its last value until it connects.
