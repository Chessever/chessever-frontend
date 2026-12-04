// On a broadcast game (live or finished) the only move verdicts anywhere are
// the server's: the `$240`–`$247` codes in its PGN, plus the reader's own NAGs.
//
// World Championship Game 7: a GM watching live saw `?!` on 13...Qd7 and saw
// it vanish. The server never stored `?!` on it and Lichess did not call it an
// inaccuracy. Verdicts this device computes itself (a Game Review on local
// Stockfish, Toby's own grade of a candidate move, a Feed eval swing) can each
// answer a move the server has not judged, and none of them may show there.
import 'dart:async';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart'
    show EnhancedCloudEval;
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/feed/logic/feed_moments.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/chessboard_surfaces_harness.dart';

GamesTourModel _board({String status = '*', GameSource? source}) {
  final board = GamesTourModel.fromGame(
    Games(
      id: 'wcc-7',
      roundId: 'round-7',
      roundSlug: 'round-7',
      tourId: 'wcc',
      tourSlug: 'wcc',
      status: status,
      players: [
        for (final (name, fideId) in [('Gukesh, D', 1), ('Sindarov, J', 2)])
          Player(
            name: name,
            title: 'GM',
            rating: 2780,
            fideId: fideId,
            fed: 'IND',
            clock: 5400,
            team: '',
          ),
      ],
    ),
  );
  return source == null ? board : board.copyWith(source: source);
}

/// A completed report of this device that calls every move of [game] an
/// inaccuracy: what a local Game Review could say.
GameAnalysisReport _localInaccuracies(ChessGame game) => GameAnalysisReport(
  fingerprint: gameReportFingerprint(game),
  positions: const [],
  moves: [
    for (final (i, move) in game.mainline.indexed)
      GameReportMove(
        ply: i + 1,
        san: move.san,
        uci: '',
        isWhite: i.isEven,
        classification: GameMoveClassification.inaccuracy,
        evaluation: const GameReportLine(moves: [], depth: 12),
      ),
  ],
  whiteAccuracy: 80,
  blackAccuracy: 80,
  generatedAt: DateTime(2026, 12, 2),
);

MobileGameReviewState _reviewOf(ChessGame game) {
  final report = _localInaccuracies(game);
  return MobileGameReviewState(
    fingerprint: report.fingerprint,
    isEligible: true,
    reportState: GameReportState(
      status: GameReportStatus.completed,
      progress: 1,
      report: report,
    ),
  );
}

/// The review controller of a board whose reader ran Game Review on this
/// device: every move it configures comes back an inaccuracy.
class _LocalReview extends MobileGameReviewController {
  _LocalReview()
    : super(
        reportController: GameAnalysisReportController(
          store: GameAnalysisReportStore.memory(),
        ),
      );

  @override
  void configure({
    required ChessGame game,
    required bool active,
    required bool finished,
    required int whiteRating,
    required int blackRating,
  }) {
    if (!mounted || state.fingerprint == gameReportFingerprint(game)) return;
    state = _reviewOf(game);
  }

  @override
  void setActive(bool active) {}
}

class _AnnotatedBoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(rawPgnMode: false);
}

bool _anyChipBadge(WidgetTester tester) => find
    .descendant(
      of: find.byType(NotationMoveChip),
      matching: find.byType(SvgPicture),
    )
    .evaluate()
    .isNotEmpty;

void main() {
  group('isServerVerdictGame', () {
    final game = ChessGame.fromPgn('wcc-7', '[Result "*"]\n\n1. e4 *');

    test('every broadcast game, live or finished', () {
      expect(isServerVerdictGame(game, board: _board()), isTrue);
      expect(isServerVerdictGame(game, board: _board(status: '1-0')), isTrue);
      // The board decides while the navigator has no game yet.
      expect(isServerVerdictGame(null, board: _board()), isTrue);
    });

    test('no other source, and not the reader\'s notation cut', () {
      for (final source in [
        GameSource.twic,
        GameSource.gamebase,
        GameSource.savedAnalysis,
      ]) {
        expect(
          isServerVerdictGame(game, board: _board(source: source)),
          isFalse,
        );
      }
      final cut = game.copyWith(
        metadata: {...game.metadata, ChessGame.metadataNotationCutKey: true},
      );
      expect(isServerVerdictGame(cut, board: _board()), isFalse);
      expect(isServerVerdictGame(game), isFalse);
    });
  });

  group('the board badge never shows a local Game Review verdict', () {
    // 8...Qd7 as the newest move: the server has judged 8.Nc3 and not yet
    // Qd7, so Qd7 is bare in the PGN.
    final game = ChessGame.fromPgn('wcc-7', r'''
[Result "*"]

1. e4 $247 e5 $247 2. Nf3 $247 d6 $247 3. d4 $242 Bg4 $244 4. dxe5 $242
Bxf3 $242 5. Qxf3 $242 dxe5 $242 6. Bc4 $242 Nf6 $245 7. Qb3 $242 Qe7 $242
8. Nc3 $241 Qd7 *
''');
    final qd7 = game.mainline.length - 1;

    MoveClass? classAt(GamesTourModel board, {int? ply}) {
      final serverOnly = isServerVerdictGame(game, board: board);
      return resolveBoardMoveBadge(
        analysisGame: game,
        movePointer: [ply ?? qd7],
        isPvPreviewActive: false,
        userMoveNags: const {},
        showReportAnnotations: true,
        showSourceAnnotations: true,
        showLocalAnnotations: true,
        serverVerdictsOnly: serverOnly,
        lichessAnnotationsFor: (_) => const {},
        reviewStateFor: () {
          if (serverOnly) fail('a broadcast game read the local review');
          return _reviewOf(game);
        },
      ).moveClass;
    }

    test('on a live broadcast game: Qd7 stays bare until the server judges '
        'it', () {
      expect(classAt(_board()), isNull);
      // The moves the server has judged keep its verdict, not the review's.
      expect(classAt(_board(), ply: qd7 - 1), MoveClass.great);
    });

    test('on a finished broadcast game', () {
      expect(classAt(_board(status: '1-0')), isNull);
    });

    test('a finished game from another source keeps its review', () {
      expect(
        classAt(_board(status: '1-0', source: GameSource.twic)),
        MoveClass.inaccuracy,
      );
    });
  });

  group('Game Review on a broadcast game is the server\'s or nothing', () {
    final game = ChessGame.fromPgn(
      'wcc-7',
      '[Result "*"]\n\n1. e4 e5 2. Nf3 *',
    );
    var localSearches = 0;
    Future<EnhancedCloudEval> localStockfish(
      String fen, {
      required int depth,
      required int multiPv,
      required String ownerId,
      void Function(int reachedDepth, int knodes)? onProgress,
    }) async {
      localSearches++;
      throw StateError('local Stockfish ran on a broadcast game');
    }

    Future<GameAnalysisReport> unreachableServer(
      ChessGame game, {
      int? whiteRating,
      int? blackRating,
      required void Function(double progress, String message) onProgress,
      required bool Function() isCancelled,
    }) async => throw StateError('offline');

    setUp(() => localSearches = 0);
    tearDown(GameAnalysisReportController.clearSessionCacheForTest);

    test('a server that does not answer is a failed review, never a local '
        'one', () async {
      final controller = GameAnalysisReportController(
        evaluator: localStockfish,
        remoteRunner: unreachableServer,
        remoteOnly: true,
      );
      addTearDown(controller.dispose);
      await controller.analyze(game);
      expect(localSearches, 0);
      expect(controller.state.status, GameReportStatus.failed);
      expect(
        controller.state.message,
        GameAnalysisReportController.serverOnlyUnavailableMessage,
      );

      // The same build with no server at all (a build without the service).
      final noServer = GameAnalysisReportController(
        evaluator: localStockfish,
        remoteOnly: true,
      );
      addTearDown(noServer.dispose);
      await noServer.analyze(game);
      expect(localSearches, 0);
      expect(noServer.state.status, GameReportStatus.failed);
    });

    test('a stored report of the same moves is not adopted', () async {
      final store = GameAnalysisReportStore.memory();
      final fingerprint = gameReportFingerprint(game);
      await store.save(_localInaccuracies(game));

      final broadcast = GameAnalysisReportController(
        evaluator: localStockfish,
        store: store,
        remoteOnly: true,
      );
      addTearDown(broadcast.dispose);
      expect(await broadcast.loadPersistedReport(fingerprint), isFalse);
      expect(broadcast.loadCachedReport(fingerprint), isFalse);

      final other = GameAnalysisReportController(
        evaluator: localStockfish,
        store: store,
      );
      addTearDown(other.dispose);
      expect(await other.loadPersistedReport(fingerprint), isTrue);
    });
  });

  test('Toby grades no candidate on a broadcast game', () {
    TobyWdl score(double white) =>
        TobyWdl(white: white, draw: 0, black: 1 - white);
    final candidates = [
      TobyCandidate(uci: 'a7a6', san: 'a6', probability: .6, wdl: score(.65)),
      TobyCandidate(uci: 'e7e5', san: 'e5', probability: .3, wdl: score(.40)),
    ];
    Map<String, GameMoveClassification> grade({required bool serverOnly}) =>
        gradeTobyMoves(
          request: TobyRequest(moves: ['e2e4']),
          position: Chess.initial.play(Move.parse('e2e4')!),
          visibleUcis: candidates.map((candidate) => candidate.uci),
          serverVerdictsOnly: serverOnly,
          reading: TobyReading(
            isFinal: true,
            sideToMove: Side.black,
            candidates: candidates,
            otherProbability: 0,
            otherMoveCount: 0,
            positionWdl: score(.40),
            allOutcomes: [
              for (final candidate in candidates)
                (uci: candidate.uci, wdl: candidate.wdl!),
            ],
          ),
        );
    expect(grade(serverOnly: false), isNotEmpty);
    expect(grade(serverOnly: true), isEmpty);
  });

  group('a Feed clip of a broadcast game', () {
    // No report codes yet; 2...Ke7 carries a bare `?!` and its eval swing is
    // one lichess would call a mistake.
    const pgn = '''
[Event "World Championship 2026"]
[Result "*"]

1. e4 { [%eval 0.2] } e5 { [%eval 0.2] } 2. Nf3 { [%eval 0.2] } Ke7 \$6 { [%eval 2.5] } *
''';

    test('judges nothing on its own', () {
      final clip = feedClipFromPgn(pgn, serverVerdictsOnly: true)!;
      final ke7 = clip.plies[4];
      expect(ke7.moveClass, isNull);
      expect(ke7.moment?.type, isNot(FeedMomentType.inaccuracy));
      expect(ke7.moment?.type, isNot(FeedMomentType.mistake));
    });

    test('elsewhere still reads the glyph', () {
      final clip = feedClipFromPgn(pgn)!;
      expect(clip.plies[4].moveClass, MoveClass.inaccuracy);
    });
  });

  group('on the board', () {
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
      GameAnalysisReportStore.debugSetInstance(
        GameAnalysisReportStore.memory(),
      );
    });

    tearDownAll(GameAnalysisReportStore.debugResetInstance);

    Future<SurfacesBoard> pump(
      WidgetTester tester, {
      GameSource source = GameSource.supabase,
      bool live = false,
    }) {
      Position position = Chess.initial;
      final movetext = StringBuffer();
      const sans = ['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'Bb4', 'Qc2', 'O-O'];
      var lastMove = '';
      for (final (i, san) in sans.indexed) {
        final move = position.parseSan(san)!;
        lastMove = move.uci;
        position = position.play(move);
        movetext.write(i.isEven ? '${i ~/ 2 + 1}. $san ' : '$san ');
      }
      return pumpSurfacesBoard(
        tester,
        gameSource: source,
        firstGame: live
            ? (
                pgn: '[Result "*"]\n\n$movetext*\n',
                fen: position.fen,
                lastMove: lastMove,
                status: '*',
              )
            : null,
        firstGameUpdates: live
            ? const Stream<Map<String, dynamic>?>.empty()
            : null,
        extraOverrides: [
          boardSettingsProviderNew.overrideWith(_AnnotatedBoardSettings.new),
          mobileGameReviewProvider.overrideWith(
            (ref, params) => _LocalReview(),
          ),
        ],
      );
    }

    Finder dubious() => find.textContaining('?!', findRichText: true);

    testWidgets('a live broadcast game shows none of a local review\'s '
        'verdicts', (tester) async {
      final b = await pump(tester, live: true);
      await b.settle();
      expect(find.byType(NotationMoveChip), findsWidgets);
      expect(_anyChipBadge(tester), isFalse);
      expect(dubious(), findsNothing);
      await b.dispose();
    });

    testWidgets('nor does a finished broadcast game', (tester) async {
      final b = await pump(tester);
      await b.settle();
      expect(find.byType(NotationMoveChip), findsWidgets);
      expect(_anyChipBadge(tester), isFalse);
      await b.dispose();
    });

    testWidgets('a finished game from another source still shows its review', (
      tester,
    ) async {
      final b = await pump(tester, source: GameSource.twic);
      await b.settle();
      expect(_anyChipBadge(tester), isTrue);
      await b.dispose();
    });
  });
}
