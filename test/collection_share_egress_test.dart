import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/utils/moves_only_export.dart';
import 'package:chessever2/screens/collections/collection_explore.dart';
import 'package:chessever2/screens/feed/providers/feed_provider.dart';
import 'package:chessever2/screens/feed/widgets/feed_action_row.dart';
import 'package:chessever2/screens/feed/widgets/feed_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/pgn_export_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Contract sections 8 and 10: a collection game's PGN leaves only where
/// the reader may copy it, and at copy level `moves` only as its main line.
/// Share, the Feed post Watch opens, the published games list and a
/// moves-only Library row all follow it.

const _annotated = r'''[Event "Reykjavik 1972"]
[White "Fischer, Robert James"]
[Black "Spassky, Boris V"]
[Result "1-0"]
[ChessEverReport "v1:abc"]

{ A famous game. } 1. c4 { [%clk 1:59:00] English! } e6 $6
2. Nf3 d5 (2... Nf6 3. g3 (3. Nc3 { also good } Bb4) 3... d5) 3. d4!? Nf6
4. Nc3 $1 Be7 { Solid } 5. Bg5 O-O 1-0''';

GamesTourModel _game({String? pgn}) {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: '',
    title: '',
    rating: 0,
    countryCode: '',
    team: null,
  );
  return GamesTourModel(
    gameId: 'c1',
    source: GameSource.localAnalysis,
    isCollectionGame: true,
    whitePlayer: player('Fischer'),
    blackPlayer: player('Spassky'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: '',
    tourId: '',
    pgn: pgn,
  );
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MediaQuery(
      data: const MediaQueryData(size: Size(393, 852)),
      child: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Center(child: SizedBox(width: 361, child: child)),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('board share follows copy unless a caller says otherwise', () {
    test('a collection board shares only where it may copy', () {
      final board = ChessBoardScreenNew(
        currentIndex: 0,
        viewSource: ChessboardView.tour,
        games: [_game()],
        allowGameExport: false,
        allowGameCopy: true,
        gameCopyLevels: const {'c1': CollectionCopyLevel.none},
      );
      expect(board.allowShareFor('c1'), isFalse);
      final refused = ChessBoardScreenNew(
        currentIndex: 0,
        viewSource: ChessboardView.tour,
        games: [_game()],
        allowGameExport: false,
        allowGameCopy: false,
      );
      expect(refused.allowShareFor('c1'), isFalse);
    });

    test('a broadcast story keeps Share with Copy PGN off', () {
      final board = ChessBoardScreenNew(
        currentIndex: 0,
        viewSource: ChessboardView.tour,
        games: [_game()],
        allowGameExport: false,
        allowGameShare: true,
      );
      expect(board.allowCopyFor('c1'), isFalse);
      expect(board.allowShareFor('c1'), isTrue);
    });

    test('a restricted collection shares, copies, saves and likes '
        'nothing, even with a full card level and canCopy true (§12)', () {
      final restricted = Collection.fromJson({
        'id': 'c1',
        'slug': 'x',
        'kind': 'book',
        'title': 'X',
        'access': 'premium',
        'canCopy': true,
        'canSave': true,
        'copyRules': {
          'copy': {'free': true, 'premium': true, 'buyers': true},
          'save': {'free': true, 'premium': true, 'buyers': true},
          'analysis': 'full',
        },
      });
      final card = CollectionGameCard.fromJson({'id': 'c1', 'copy': 'full'});
      final levels = collectionGameCopyLevels([card], restricted);
      expect(levels, {'c1': CollectionCopyLevel.none});
      final board = ChessBoardScreenNew(
        currentIndex: 0,
        viewSource: ChessboardView.tour,
        games: [_game()],
        allowGameExport: false,
        allowGameCopy: restricted.effectiveCanCopy,
        allowGameSave: restricted.effectiveCanSave,
        gameCopyLevels: levels,
      );
      expect(board.allowShareFor('c1'), isFalse);
      expect(board.allowCopyFor('c1'), isFalse);
      expect(board.allowSaveFor('c1'), isFalse);
      expect(board.allowLikeFor('c1'), isFalse);
    });

    test('every other board shares as before', () {
      final board = ChessBoardScreenNew(
        currentIndex: 0,
        viewSource: ChessboardView.tour,
        games: [_game()],
      );
      expect(board.allowShareFor('c1'), isTrue);
    });
  });

  group('Watch: the Feed post follows the board', () {
    test('every existing caller keeps Share', () {
      final item = feedWatchItem(_game(), movesOnlyPgn(_annotated))!;
      expect(item.shareable, isTrue);
      expect(item.copyWith(reason: 'x').shareable, isTrue);
    });

    test('a board with no Share makes a post with no Share', () {
      final item = feedWatchItem(
        _game(),
        movesOnlyPgn(_annotated),
        shareable: false,
      )!;
      expect(item.shareable, isFalse);
      // A copy keeps it.
      expect(item.copyWith(reason: 'x').shareable, isFalse);
    });

    test('at copy level moves, a Like saves the moves-only board model', () {
      final full = feedWatchItem(_game(pgn: _annotated), _annotated)!;
      expect(full.boardGame?.pgn, _annotated);

      final moves = feedWatchItem(
        _game(pgn: _annotated),
        movesOnlyPgn(_annotated),
        movesOnly: true,
      )!;
      final liked = moves.boardGame!.pgn!;
      expect(liked, movesOnlyPgn(_annotated));
      expect(liked, isNot(contains('{')));
      expect(liked, isNot(contains('(')));
      expect(liked, isNot(contains('ChessEverReport')));
      expect(moves.boardGame!.gameId, 'c1');
    });
  });

  group('Feed rail', () {
    Widget rail({VoidCallback? onShare}) => SizedBox(
      width: FeedLayout.railWidth,
      height: 4 * FeedLayout.railCellMin + FeedLayout.railInsets,
      child: FeedActionRail(
        cellHeight: FeedLayout.railCellMin,
        liked: false,
        likeIconKey: GlobalKey(),
        onLike: () {},
        onShare: onShare,
        onSave: () {},
        onAnalyze: () {},
      ),
    );

    testWidgets('drops the Share cell when the post may not be shared', (
      tester,
    ) async {
      await _pump(tester, rail(onShare: () {}));
      expect(find.byKey(const ValueKey('feed_share_button')), findsOneWidget);
      expect(find.byType(FeedRailMark), findsNWidgets(4));

      await _pump(tester, rail());
      expect(find.byKey(const ValueKey('feed_share_button')), findsNothing);
      expect(find.byType(FeedRailMark), findsNWidgets(3));
      // The rest keep their places: Like is still the last.
      expect(find.byKey(const ValueKey('feed_like_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('feed_analyze_button')), findsOneWidget);
    });
  });

  group('published games list', () {
    test('offers Open only: no Share, nothing that hands out the PGN', () {
      var opened = 0;
      final actions = publishedCollectionGameActions(() => opened++);
      expect(actions.map((a) => a.label), ['Open game']);
      actions.single.onSelected();
      expect(opened, 1);
    });
  });

  group('a moves-only Library row stays moves-only', () {
    final full = ChessGame.fromPgn('c1', _annotated);
    final comments = {'0-1': 'mine'};
    final nags = {
      '0-1': [1],
    };

    test('auto-save and Update write the moves-only copy', () {
      final write = savedAnalysisWrite(
        game: full,
        variationComments: comments,
        moveNags: nags,
        movePointer: const [4],
        currentMoveIndex: 4,
        movesOnly: true,
      );
      for (final move in write.chessGame.mainline) {
        expect(move.comments ?? const [], isEmpty);
        expect(move.nags ?? const [], isEmpty);
        expect(move.variations ?? const [], isEmpty);
        expect(move.clockTime, isNull);
      }
      expect(write.chessGame.rootComments, isEmpty);
      expect(write.chessGame.metadata.containsKey('ChessEverReport'), isFalse);
      expect(write.chessGame.mainline.length, full.mainline.length);
      expect(write.variationComments, isEmpty);
      expect(write.moveNags, isEmpty);
      expect(write.movePointer, const [4]);
      expect(write.lastViewedPosition, 4);
    });

    test('a position inside a variation falls back to the main line', () {
      final write = savedAnalysisWrite(
        game: full,
        variationComments: comments,
        moveNags: nags,
        movePointer: const [3, 0, 1],
        currentMoveIndex: 5,
        movesOnly: true,
      );
      expect(write.movePointer, isEmpty);
      expect(write.lastViewedPosition, -1);
    });

    test('a full row is written as the board holds it', () {
      final write = savedAnalysisWrite(
        game: full,
        variationComments: comments,
        moveNags: nags,
        movePointer: const [3, 0, 1],
        currentMoveIndex: 5,
        movesOnly: false,
      );
      expect(identical(write.chessGame, full), isTrue);
      expect(write.variationComments, comments);
      expect(write.moveNags, nags);
      expect(write.movePointer, const [3, 0, 1]);
      expect(write.lastViewedPosition, 5);
    });
  });
}
