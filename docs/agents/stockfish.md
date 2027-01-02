# Stockfish, board eval and card evals

## Debug builds

Local Stockfish is off in debug on purpose: its FFI isolates used to hang hot restart, and the owner keeps the default off.

- `kEnableStockfishInDebug` (`stockfish_singleton.dart`) reads the `CHESSEVER_STOCKFISH_IN_DEBUG` dart-define, which nobody sets by default; empty board lines in debug are expected.
- Board analysis, the eval bar and MultiPV never pass `allowInDebug: true`; only explicit flows like Game Review opt in.
- Do not add a bypass, flip the default or rewire restart policy; to test the real engine use profile/release or set the dart-define locally.

## Engine and net

The phone runs lichess.org's `multistockfish` Stockfish 19, which calls `std::exit(1)` (closing the app) on a `position` or `go` it refuses or when searching without its net. The guards are the only defence:

- `stockfishEngineFen` is the only gate to `position fen`, and `stockfishGoCommand` writes only integers in range.
- `StockfishNet` passes the net path only after checking the file; a new engine version needs a new net file and new pinned constants.
- One engine per flavor may be live: a new one starts only after the old one's `dispose()` completes, and is ready only after the `readyok` following the net load.
- An engine change is native, so it ships as a store release, not a Shorebird patch.
- This package and its guards are phone-only: desktop runs its own bundled Stockfish 19 binary, the browser a Stockfish 19 Wasm worker, and the watch no engine. Phone builds 39.13.1 to 40.3.1 pinned the `devberkay/Stockfish` fork by commit, so never force-push its `sf19` branch.

## Engine output

- Apply lines one complete burst (ranks 1..N) at a time (`StockfishLineAssembler`); never keep a slot per rank across bursts, because the engine re-sorts ranks.
- The report adopts only one exact burst at one depth, never the trailing burst of a search cut off by its limit.
- Engine changes never bump `gameAnalysisReportSchemaVersion` or `LocalEvalCache`'s version, because older apps must read what this one writes; skip a bad entry where it is read. Report schema 11 is taken, so an unavoidable bump goes to 12.
- The engine has no automated tests any more, and it is off in debug: check a change on a real phone with a release build. Recorded engine output (`test/fixtures/stockfish_transcripts`) and its tests are in git history before January 2, 2027.

## The board's engine never waits on the network

Fast stepping through moves must not queue searches for positions already left: a request that is no longer the board's never starts the engine, and the Gamebase lookup gets at most 150 ms (`_boardCascadeEngineGrace`) before the engine runs.

## Card evals: the PGN first, the engine last

A card's eval reads, in order, the PGN `[%eval]` written by the analysis Worker (`chessever_cloudflare/apps/analysis`), the local cache, Gamebase, then local Stockfish. Keep the engine as the last resort; to cut engine work, extend the Worker's coverage. Desktop and chessever.com follow the same order.

Cards reach the engine only through `CardEvalQueue` (`card_eval_queue.dart`), one search at a time and never while the open board needs it. The engine still drops card searches freely (`isCancelled`); the queue retries them while the card is on screen, so never store a cancelled result as a card's eval.
