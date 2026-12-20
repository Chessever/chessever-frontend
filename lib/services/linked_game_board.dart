import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/initial_fen_mainline.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The board family is keyed by game ID. A second link can reuse the
/// outgoing route's notifier, which only reads its initial position once.
/// Seek its existing mainline without resetting the board or its analysis.
/// Newly created boards receive the same target in their constructor.
Future<void> seekRetainedLinkedGame(
  ProviderContainer container,
  ChessBoardProviderParams target,
) async {
  final provider = chessBoardScreenProviderNew(target);
  if (!container.exists(provider)) return;
  final state = container.read(provider).valueOrNull;
  if (state == null || state.isLoadingMoves || state.isPvPreviewActive) return;
  final analysis = state.analysisState;
  final start = analysis.startingPosition;
  final fen = target.initialFen;
  final index = fen != null && start != null
      ? initialFenMoveIndexForMainline(
          startingPosition: start,
          moves: analysis.allMoves,
          candidates: [fen],
        )
      : target.initialMoveIndex?.clamp(-1, analysis.allMoves.length - 1);
  if (index == null) return;
  await container.read(provider.notifier).goToMove(index);
}
