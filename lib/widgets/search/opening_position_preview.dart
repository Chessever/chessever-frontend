import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoveryType, discoveryType;
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart'
    show formatOpeningMovePath;
import 'package:chessever2/screens/my_space/navigation/space_shortcut_navigator.dart'
    show resolveSpaceLine;
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

/// Where a line ends: the position after [moves] (or [fen] itself, when the
/// moves do not reach it) and the move that got there, for the board to
/// mark as a game card marks its last move.
({String? fen, Move? lastMove}) openingLineEnd({
  required List<String> moves,
  String? fen,
}) {
  final line = resolveSpaceLine(fen: fen, moves: moves);
  if (line == null) return (fen: fen, lastMove: null);
  return (
    fen: line.fen,
    lastMove: line.ucis.isEmpty ? null : NormalMove.fromUci(line.ucis.last),
  );
}

/// "After 3.Bb5" / "After 3...a6": where a line of SAN [moves] ends, for a
/// card's caption. Null for an empty line.
String? openingAfterLine(List<String> moves) {
  if (moves.isEmpty) return null;
  final index = moves.length - 1;
  final number = index ~/ 2 + 1;
  return index.isEven
      ? 'After $number.${moves[index]}'
      : 'After $number...${moves[index]}';
}

/// A read-only board for the catalog line, not a position search control:
/// the line's position with its last move marked, as on a game card.
class OpeningPositionPreview extends StatelessWidget {
  const OpeningPositionPreview({
    super.key,
    required this.title,
    required this.moves,
    this.code,
    this.fen,
    this.size = 80,
  });

  final String title;
  final List<String> moves;
  final String? code;
  final String? fen;
  final double size;

  @override
  Widget build(BuildContext context) {
    final end = openingLineEnd(moves: moves, fen: fen);
    final boardFen = end.fen;
    final meta = [
      if (code != null) code!,
      if (moves.isNotEmpty) formatOpeningMovePath(moves),
    ].join(' · ');
    return Row(
      key: const ValueKey('opening-position-preview'),
      children: [
        if (boardFen != null) ...[
          Semantics(
            label: fen != null
                ? 'Saved board position'
                : 'Position after the displayed opening moves',
            image: true,
            child: GameCardChessboard(
              fen: boardFen,
              lastMove: end.lastMove,
              boardSize: size.sp,
              orientation: Side.white,
              showCoordinates: false,
              animateEnding: false,
            ),
          ),
          SizedBox(width: 12.w),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: discoveryType(context, DiscoveryType.body),
              ),
              if (meta.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: 2.h),
                  child: Text(
                    meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: discoveryType(context, DiscoveryType.meta),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
