import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int _mateCpSentinel = 100_000;

@visibleForTesting
double normalizePvToProgressValue(Pv? pv) {
  if (pv == null) return 0.5;

  // Card sources (local cache, Gamebase, settled Stockfish) all speak
  // White's perspective already. Per the live-eval contract, cards read
  // White's point of view always and never flip on whitePerspective:false.
  final eval = pv.cp.abs() == _mateCpSentinel
      ? (pv.cp > 0 ? 10.0 : -10.0)
      : (pv.cp / 100.0);

  return (eval.clamp(-5.0, 5.0) + 5.0) / 10.0;
}

class ChessProgressBar extends ConsumerStatefulWidget {
  const ChessProgressBar({
    required this.gamesTourModel,
    this.allowStockfishFallback = true,
    super.key,
  }) : isReversedMode = false;

  const ChessProgressBar.reversedMode({
    required this.gamesTourModel,
    this.allowStockfishFallback = true,
    super.key,
  }) : isReversedMode = true;

  final GamesTourModel gamesTourModel;
  final bool isReversedMode;
  final bool allowStockfishFallback;

  @override
  ConsumerState<ChessProgressBar> createState() => _ChessProgressBarState();
}

class _ChessProgressBarState extends ConsumerState<ChessProgressBar> {
  double oldEval = 0.5; // start at neutral midpoint

  @override
  Widget build(BuildContext context) {
    // Chess progress bar only needs 1 PV for evaluation.
    // Use the game-card cascade so card surfaces hit local/Gamebase first and
    // only fall back to low-priority Stockfish when allowed.
    final game = widget.gamesTourModel;
    final fen = game.fen ?? '';
    // The score the game's PGN records for this position comes first (the
    // analysis Worker writes `[%eval]` on every move of the games it
    // reports). A card whose PGN is still on its way waits for it before
    // starting the engine.
    final recorded = recordedEvalAt(pgn: game.pgn, fen: fen);
    final evalAsync = recorded != null
        ? AsyncValue.data(recorded)
        : widget.allowStockfishFallback && !waitsForCardPgn(game)
        ? ref.watch(gameCardEvalWithStockfishFallbackProvider(fen))
        : ref.watch(gameCardEvalCacheOnlyProvider(fen));

    final evaluation = evalAsync.when(
      loading: () => oldEval,
      error: (error, stack) => oldEval,
      data: (cloud) {
        final pv = cloud.pvs.firstOrNull;
        final normalized = normalizePvToProgressValue(pv);
        oldEval = normalized; // save for next frame
        return normalized;
      },
    );

    // Reversed mode mirrors the bar: white's share keeps its length and keeps
    // its colour, but grows from the right edge where the white player sits.
    // The anchor alone does the flip — inverting the value here as well
    // cancelled the mirror out and left the fill tracking the same side as
    // the unflipped card (team-event list cards, bug #1161).
    final displayEval = evaluation;

    // Foreground = white's share, background = black's share. Tokens live
    // on AppColors so light mode uses the broadcast mint-grey rail.
    final barBg = context.colors.evalBlack;
    final barFg = context.colors.evalWhite;

    return SizedBox(
      width: 48.w,
      height: 12.h,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Background
          Container(
            width: 48.w,
            height: 12.h,
            decoration: BoxDecoration(
              color: barBg,
              borderRadius: BorderRadius.circular(4.br),
            ),
          ),

          // Foreground progress (white advantage)
          Align(
            alignment: widget.isReversedMode
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              width: (48.w * displayEval).clamp(0.0, 48.w),
              height: 12.h,
              decoration: BoxDecoration(
                color: barFg,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(
                    widget.isReversedMode && displayEval < 0.99 ? 0 : 4.br,
                  ),
                  bottomLeft: Radius.circular(
                    widget.isReversedMode && displayEval < 0.99 ? 0 : 4.br,
                  ),
                  topRight: Radius.circular(
                    !widget.isReversedMode && displayEval < 0.99 ? 0 : 4.br,
                  ),
                  bottomRight: Radius.circular(
                    !widget.isReversedMode && displayEval < 0.99 ? 0 : 4.br,
                  ),
                ),
              ),
            ),
          ),
          // Black's share is near the dark card's own tone: an edge keeps the
          // bar whole.
          if (!context.isLightTheme)
            Container(
              width: 48.w,
              height: 12.h,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4.br),
                border: Border.all(
                  color: context.colors.textPrimary.withValues(alpha: 0.28),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
