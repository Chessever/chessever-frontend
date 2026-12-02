import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Whether the only move-quality verdicts [game] may show are the server's:
/// the ChessEver `$240`–`$247` codes in its PGN (carried forward between live
/// writes by the navigator's merge) and the reader's own NAGs.
///
/// That is every broadcast game ([GameSource.supabase]), live or finished.
/// The board badge, the notation chips, the classified-move sound and landing,
/// Toby's candidate grades, Game Review (server only: see `remoteOnly` on
/// `GameAnalysisReportController`), the PGN a share exports and a Feed clip
/// all follow it, so none of them shows a verdict computed anywhere else:
/// Lichess's analysis, a Game Review run on this device's Stockfish, Toby's
/// own WDL grades, an eval swing, or a bare `$1`–`$6` in the broadcast PGN.
/// Each of those could answer a move the server had not judged yet and then
/// vanish when the server's verdict landed.
///
/// A notation cut is the reader's private analysis and keeps every source.
/// [board] decides alone while the navigator has no [game] yet.
bool isServerVerdictGame(ChessGame? game, {GamesTourModel? board}) {
  if (board == null || (game?.hasLocalNotationCut ?? false)) return false;
  return isServerVerdictSource(board.source);
}

/// [isServerVerdictGame] for a Feed or story built from a games row alone,
/// with no board navigator: every broadcast game.
bool isServerVerdictSource(GameSource source) => source == GameSource.supabase;
