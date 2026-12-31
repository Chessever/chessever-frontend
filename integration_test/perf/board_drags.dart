import 'dart:math' as math;

import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/board_eval_restart_policy.dart';
import 'package:chessever2/screens/chessboard/utils/engine_pv_palette.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_spans.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'opening.dart';

GameData _game(Position pos, [Move? last]) => GameData(
  fen: pos.fen,
  playerSide: PlayerSide.both,
  sideToMove: pos.turn,
  lastMove: last,
  validMoves: pos.legalMoves.map(
    (from, dest) => MapEntry(from, dest.squares.toSet()),
  ),
);

// Component benchmark, not a substitute for the full analysis route.
class DragSession {
  final controller = ChessboardController(game: _game(Chess.initial));
  final lines = ValueNotifier<List<Pv>>([]);
  Position _pos = Chess.initial;
  int drops = 0;
  ValueChanged<String>? onPosition;

  void _advance(Move move, {required bool drag}) {
    _pos = _pos.play(move);
    if (drag) drops++;
    controller.updatePosition(_game(_pos, move), animate: !drag);
    lines.value = [];
    onPosition?.call(_pos.fen);
  }

  List<EnginePvItem> _items(BuildContext context, List<Pv> pvs) {
    final parsed = buildBoardAnalysisLinesFromUci(
      fen: _pos.fen,
      pvMoveStrings: pvs.map((p) => p.moves).toList(),
    );
    return [
      for (var i = 0; i < parsed.length; i++)
        () {
          // Label, colour and winning flags as the board builds its rows.
          final pv = pvs[i];
          final line = parsed[i].copyWith(
            evaluation: pv.isMate ? null : pv.cp / 100,
            mate: pv.isMate ? pv.mate : null,
          );
          final value = line.isMate
              ? (line.mate ?? 0).toDouble()
              : (line.evaluation ?? 0);
          return EnginePvItem(
            evalText: enginePvEvalLabel(line),
            isPrimary: i == 0,
            accentColor: enginePvVariantColor(i, isSelected: true),
            isWhiteWinning: value > 0,
            isBlackWinning: value < 0,
            moveSpans: buildEnginePvMoveSpans(
              context,
              tokens: enginePvTokens(
                formatEnginePvNotation(
                  line.sanMoves,
                  _pos.fullmoves,
                  _pos.turn == Side.white,
                ),
              ),
              pieceAssets: PieceSet.cburnett.assets,
            ),
          );
        }(),
    ];
  }

  Widget view() => MaterialApp(
    theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
    home: Builder(
      builder: (context) {
        ResponsiveHelper.init(context);
        return Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final size = math.min(box.maxWidth - 20, box.maxHeight - 130);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ValueListenableBuilder(
                          valueListenable: lines,
                          builder: (context, pvs, _) => EvaluationBarWidget(
                            width: 20,
                            height: size,
                            isFlipped: false,
                            isEvaluating: pvs.isEmpty,
                            isWhiteToMove: _pos.turn == Side.white,
                            evaluation: pvs.isEmpty ? null : pvs.first.cp / 100,
                            mate: pvs.firstOrNull?.mate,
                            positionKey: _pos.fen,
                          ),
                        ),
                        Chessboard(
                          size: size,
                          controller: controller,
                          orientation: Side.white,
                          settings: ChessboardSettings(
                            pieceAssets: PieceSet.cburnett.assets,
                          ),
                          onMove: (move, {viaDragAndDrop}) =>
                              _advance(move, drag: viaDragAndDrop == true),
                        ),
                      ],
                    ),
                    ValueListenableBuilder(
                      valueListenable: lines,
                      builder: (context, pvs, _) => EnginePvListView(
                        items: _items(context, pvs),
                        rowExtent: 36,
                        isEvaluating: true,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    ),
  );

  Future<void> play(WidgetTester tester) async {
    final rect = tester.getRect(find.byType(Chessboard));
    Offset center(Square sq) =>
        rect.topLeft + Offset(sq.file + .5, 7.5 - sq.rank) * (rect.width / 8);
    for (final (index, move) in opening.indexed) {
      if (index.isEven) {
        final start = center(move.from);
        final end = center(move.to);
        final gesture = await tester.startGesture(start);
        for (var n = 1; n <= 20; n++) {
          await gesture.moveTo(Offset.lerp(start, end, n / 20)!);
          await tester.pump(const Duration(milliseconds: 12));
        }
        await gesture.up();
        expect(controller.lastMove, move);
      } else {
        _advance(move, drag: false);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(drops, (opening.length + 1) ~/ 2);
  }

  void dispose() {
    controller.dispose();
    lines.dispose();
  }
}
