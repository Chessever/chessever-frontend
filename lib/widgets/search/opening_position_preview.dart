import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart'
    show formatOpeningMovePath;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart'
    show spaceFenAfter;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

/// A read-only board for the catalog line, not a position search control.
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
    final boardFen = fen ?? spaceFenAfter(moves);
    return Row(
      key: const ValueKey('opening-position-preview'),
      children: [
        if (boardFen != null) ...[
          Semantics(
            label: fen != null
                ? 'Saved board position'
                : 'Position after the displayed opening moves',
            image: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: GameCardChessboard(
                fen: boardFen,
                lastMove: null,
                boardSize: size,
                orientation: Side.white,
                showCoordinates: false,
                animateEnding: false,
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (code != null)
                Text(
                  code!,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.colors.titleAccent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              if (moves.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    formatOpeningMovePath(moves),
                    maxLines: fen == null ? null : 2,
                    overflow: fen == null ? null : TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
