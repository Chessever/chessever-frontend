// A live game's notation takes each write in place.
//
// The broadcast writes a move, and 1–3 s later our analysis service writes the
// same moves again with its report on them ($240–$247 plus [%eval]). Neither
// write may remount the move chips, change their size, or move one of them:
// the reader is reading that list while it updates.
import 'dart:async';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/chessboard/provider/lichess_move_annotations_provider.dart';
import 'package:chessever2/services/lichess_move_annotations_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/chessboard_surfaces_harness.dart';

const _sans = [
  'e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7', //
  'Re1', 'b5', 'Bb3', 'd6', 'c3', 'O-O', 'h3', 'Nb8', 'd4', 'Nbd7', //
  'Nbd2', 'Bb7',
];

/// The game after [plies] moves: its PGN as the ingester writes it ([raw]) or
/// as our analysis service rewrites it, with the move verdict [nag] (and a
/// `$245 $2` mistake on ply 7) and an eval on every move.
({String pgn, String fen, String lastMove}) _game(
  int plies, {
  bool report = false,
}) {
  Position position = Chess.initial;
  final movetext = StringBuffer();
  var lastMove = '';
  for (var i = 0; i < plies; i++) {
    final move = position.parseSan(_sans[i])!;
    lastMove = move.uci;
    position = position.play(move);
    if (i.isEven) movetext.write('${i ~/ 2 + 1}. ');
    movetext.write(_sans[i]);
    if (report) movetext.write(i == 6 ? r' $245 $2' : r' $242');
    final eval = report ? '[%eval 0.${(i % 9) + 1}] ' : '';
    movetext.write(
      ' {$eval[%clk 1:${(59 - i).toString().padLeft(2, '0')}:00]} ',
    );
  }
  return (
    pgn:
        '''
[Event "World Championship 2026"]
[White "Gukesh, D"]
[Black "Sindarov, Javokhir"]
[Result "*"]
${report ? '[ChessEverReport "v1 test"]\n' : ''}
$movetext*
''',
    fen: position.fen,
    lastMove: lastMove,
  );
}

Map<String, dynamic> _row(({String pgn, String fen, String lastMove}) game) => {
  'pgn': game.pgn,
  'fen': game.fen,
  'last_move': game.lastMove,
  'last_move_time': null,
  'last_clock_white': 5400,
  'last_clock_black': 5400,
  'status': '*',
};

/// Every mainline chip on screen, by pointer id: its element, size and place.
Map<String, ({Element element, Size size, Offset at})> _chips(
  WidgetTester tester,
) {
  final out = <String, ({Element element, Size size, Offset at})>{};
  for (final element in find.byType(NotationMoveChip).evaluate()) {
    final chip = element.widget as NotationMoveChip;
    final id = chip.token.pointerId;
    if (id == null || chip.token.node?.isMainline != true) continue;
    final box = element.renderObject! as RenderBox;
    out[id] = (
      element: element,
      size: box.size,
      at: box.localToGlobal(Offset.zero),
    );
  }
  return out;
}

/// The reader's settings as a new account has them: annotations on.
class _AnnotatedBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(rawPgnMode: false);
}

/// Lets a stream row reach the board and every frame it schedules run.
Future<void> _land(WidgetTester tester, SurfacesBoard b) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await b.settle();
}

bool _hasBadge(WidgetTester tester, String pointerId) {
  final chip = find.byWidgetPredicate(
    (w) => w is NotationMoveChip && w.token.pointerId == pointerId,
  );
  return find
      .descendant(of: chip, matching: find.byType(SvgPicture))
      .evaluate()
      .isNotEmpty;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'swipable_walkthrough_dont_show': true,
      'explorer_panel_walkthrough_dont_show': true,
      'like_walkthrough_dont_show': true,
      'board_pinch_coachmark_dont_show': true,
    });
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
    GameAnalysisReportStore.debugSetInstance(GameAnalysisReportStore.memory());
  });

  tearDownAll(GameAnalysisReportStore.debugResetInstance);

  testWidgets('a chip that reserves its badge slot is one size with a badge '
      'or without', (tester) async {
    final tree = NotationTreeBuilder.build(
      ChessGame.fromPgn('chip', '[Result "*"]\n\n1. Nf3 *'),
    );
    final token = buildNotationTokens(
      tree.mainline,
      depth: 0,
      startingPly: tree.startingPly,
      pointerMap: {},
      forcedOpenIds: const {},
      variationComments: const {},
      lichessAnnotations: const {},
      collapsedVariationIds: const {},
      expandedVariationIds: const {},
    ).firstWhere((t) => t.type == NotationTokenType.move);
    const best = LichessMoveAnnotation(
      type: LichessMoveAnnotationType.bestMove,
      comment: '',
      useClassificationIcon: true,
    );

    Future<Size> sizeOf({
      required bool reserve,
      LichessMoveAnnotation? badge,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Center(
                child: NotationMoveChip(
                  token: token,
                  lichessAnnotation: badge,
                  reserveBadgeSlot: reserve,
                ),
              );
            },
          ),
        ),
      );
      return tester.getSize(find.byType(NotationMoveChip));
    }

    final empty = await sizeOf(reserve: true);
    final badged = await sizeOf(reserve: true, badge: best);
    expect(badged, empty);
    // Without the slot the badge is what widens the chip, the shift a live
    // game's notation had each time its report landed.
    expect(await sizeOf(reserve: false), isNot(badged));
  });

  testWidgets('a live game takes the move and its report without moving a '
      'chip', (tester) async {
    final updates = StreamController<Map<String, dynamic>?>.broadcast();
    addTearDown(updates.close);
    final start = _game(20);
    final b = await pumpSurfacesBoard(
      tester,
      firstGame: (
        pgn: start.pgn,
        fen: start.fen,
        lastMove: start.lastMove,
        status: '*',
      ),
      firstGameUpdates: updates.stream,
      extraOverrides: [
        boardSettingsProviderNew.overrideWith(_AnnotatedBoardSettings.new),
      ],
    );

    final before = _chips(tester);
    expect(before.length, 20);
    expect(_hasBadge(tester, '0'), isFalse);

    // The report lands on the 20 moves already on the board.
    updates.add(_row(_game(20, report: true)));
    await _land(tester, b);

    final reported = _chips(tester);
    expect(reported.keys, before.keys);
    for (final id in before.keys) {
      expect(
        identical(reported[id]!.element, before[id]!.element),
        isTrue,
        reason: 'move $id was remounted by the report',
      );
      expect(reported[id]!.size, before[id]!.size, reason: 'move $id resized');
      expect(reported[id]!.at, before[id]!.at, reason: 'move $id moved');
    }
    expect(_hasBadge(tester, '0'), isTrue);
    expect(_hasBadge(tester, '6'), isTrue);

    // The next move, raw: the report's badges stay, nothing is rebuilt from
    // scratch, and the moves already there keep their place.
    updates.add(_row(_game(21)));
    await _land(tester, b);

    final moved = _chips(tester);
    expect(moved.length, 21);
    // Ply 20 was the current move and loses the current move's heavier
    // weight to the new one; that is the only chip allowed to change.
    for (final id in before.keys.where((id) => id != '19')) {
      expect(
        identical(moved[id]!.element, before[id]!.element),
        isTrue,
        reason: 'move $id was remounted by the next move',
      );
      expect(moved[id]!.size, before[id]!.size, reason: 'move $id resized');
      expect(moved[id]!.at, before[id]!.at, reason: 'move $id moved');
    }
    expect(identical(moved['19']!.element, before['19']!.element), isTrue);
    expect(_hasBadge(tester, '0'), isTrue);
    expect(_hasBadge(tester, '20'), isFalse);
    final unreported = moved['20']!;

    // Its report: the badge fills the box the chip already held open.
    updates.add(_row(_game(21, report: true)));
    await _land(tester, b);
    final last = _chips(tester)['20']!;
    expect(_hasBadge(tester, '20'), isTrue);
    expect(identical(last.element, unreported.element), isTrue);
    expect(last.size, unreported.size);
    expect(last.at, unreported.at);

    await b.dispose();
  });

  testWidgets('a reader on an earlier move stays on it, and the list stays '
      'still, while the game moves on', (tester) async {
    final updates = StreamController<Map<String, dynamic>?>.broadcast();
    addTearDown(updates.close);
    final start = _game(20, report: true);
    final b = await pumpSurfacesBoard(
      tester,
      firstGame: (
        pgn: start.pgn,
        fen: start.fen,
        lastMove: start.lastMove,
        status: '*',
      ),
      firstGameUpdates: updates.stream,
      extraOverrides: [
        boardSettingsProviderNew.overrideWith(_AnnotatedBoardSettings.new),
      ],
    );

    Finder chip(String id) => find.byWidgetPredicate(
      (w) => w is NotationMoveChip && w.token.pointerId == id,
    );
    await tester.tap(chip('9'));
    await _land(tester, b);
    expect(tester.widget<NotationMoveChip>(chip('9')).isCurrent, isTrue);
    final before = _chips(tester);

    for (final row in [_row(_game(21)), _row(_game(21, report: true))]) {
      updates.add(row);
      await _land(tester, b);
      expect(tester.widget<NotationMoveChip>(chip('9')).isCurrent, isTrue);
      final after = _chips(tester);
      for (final id in before.keys) {
        expect(identical(after[id]!.element, before[id]!.element), isTrue);
        expect(after[id]!.size, before[id]!.size, reason: 'move $id resized');
        expect(after[id]!.at, before[id]!.at, reason: 'move $id moved');
      }
    }

    await b.dispose();
  });

  testWidgets('a live game shows no Lichess verdict, before or after our '
      'report reaches the move', (tester) async {
    final updates = StreamController<Map<String, dynamic>?>.broadcast();
    addTearDown(updates.close);
    final start = _game(20, report: true);
    final b = await pumpSurfacesBoard(
      tester,
      firstGame: (
        pgn: start.pgn,
        fen: start.fen,
        lastMove: start.lastMove,
        status: '*',
      ),
      firstGameUpdates: updates.stream,
      // Lichess's analysis calls the newest move an inaccuracy, as it can for
      // a move our report has not reached yet.
      extraOverrides: [
        boardSettingsProviderNew.overrideWith(_AnnotatedBoardSettings.new),
        lichessMoveAnnotationsProvider.overrideWith(
          (ref, params) async => {
            for (var i = 0; i < params.moveSans.length; i++)
              i: const LichessMoveAnnotation(
                type: LichessMoveAnnotationType.inaccuracy,
                comment: 'Inaccuracy. Nbd2 was best.',
              ),
          },
        ),
      ],
    );

    Finder dubious() => find.textContaining('?!', findRichText: true);
    expect(dubious(), findsNothing);

    updates.add(_row(_game(21)));
    await _land(tester, b);
    expect(dubious(), findsNothing, reason: 'the raw write of the next move');

    updates.add(_row(_game(21, report: true)));
    await _land(tester, b);
    expect(dubious(), findsNothing, reason: 'its report');

    await b.dispose();
  });
}
