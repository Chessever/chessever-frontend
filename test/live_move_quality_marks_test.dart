// On a live broadcast game the only move-quality marks are our PGN report's
// (as the live merge carries it from write to write) and the reader's own.
//
// Users watching the World Championship saw a `?!` appear on a move and then
// disappear. Neither our stored PGN nor the broadcast ever had `$6`/`$244` for
// it. The board merges our PGN report OVER Lichess's analysis, so on the one
// move the report has not reached yet (the newest, between the ingester's raw
// write and our annotated one) Lichess's verdict showed through, and the
// annotated write then covered it.
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/chessboard/notation/notation_cache.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/lichess_move_annotations_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

ChessGame _game(String movetext, {bool live = true}) {
  final parsed = ChessGame.fromPgn('wcc-7', '''
[Event "World Championship 2026"]
[Result "*"]

$movetext *
''');
  return live
      ? parsed.copyWith(
          metadata: {...parsed.metadata, ChessGame.metadataIsLiveKey: true},
        )
      : parsed;
}

GamesTourModel _board({String status = '*', String id = 'wcc-7'}) =>
    GamesTourModel.fromGame(
      Games(
        id: id,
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

const _lichessInaccuracy = LichessMoveAnnotation(
  type: LichessMoveAnnotationType.inaccuracy,
  comment: 'Inaccuracy. Nf3 was best.',
);

MoveClass? _classAt(
  ChessGame game,
  int ply, {
  GamesTourModel? board,
  Map<int, LichessMoveAnnotation> lichess = const {},
  Map<String, List<int>> userMoveNags = const {},
  bool showReport = true,
}) {
  final serverOnly = isServerVerdictGame(game, board: board ?? _board());
  return resolveBoardMoveBadge(
    analysisGame: game,
    movePointer: [ply],
    isPvPreviewActive: false,
    userMoveNags: userMoveNags,
    showReportAnnotations: showReport,
    showSourceAnnotations: true,
    showLocalAnnotations: true,
    serverVerdictsOnly: serverOnly,
    lichessAnnotationsFor: (_) => lichess,
    reviewStateFor: () {
      if (serverOnly) fail('a broadcast game read the review report');
      return null;
    },
  ).moveClass;
}

void main() {
  group('isLiveAnnotationGame', () {
    test('a broadcast game still being played', () {
      expect(isLiveAnnotationGame(_game('1. e4'), board: _board()), isTrue);
    });

    test("the board row decides when the navigator game lost its flag", () {
      // A navigator seeded from saved analysis carries no live flag.
      final unflagged = _game('1. e4', live: false);
      expect(isLiveAnnotationGame(unflagged, board: _board()), isTrue);
      expect(
        isLiveAnnotationGame(unflagged, board: _board(status: '1-0')),
        isFalse,
      );
    });

    test('a finished game is not live, whatever its flag says', () {
      expect(
        isLiveAnnotationGame(_game('1. e4'), board: _board(status: '1-0')),
        isFalse,
      );
    });

    test('a `*` game from another source is a document, not a live game', () {
      final collection = _board().copyWith(source: GameSource.gamebase);
      expect(isLiveAnnotationGame(_game('1. e4'), board: collection), isFalse);
    });

    test('a notation cut is the reader\'s own analysis', () {
      final cut = _game('1. e4 e5').copyWith(
        metadata: {
          ..._game('1. e4 e5').metadata,
          ChessGame.metadataNotationCutKey: true,
        },
      );
      expect(isLiveAnnotationGame(cut, board: _board()), isFalse);
    });
  });

  group('a live game shows', () {
    // Moves 1–3 carry our report; 2...Nc6 is the move just played, raw.
    final live = _game(r'1. e4 $242 e5 $247 2. Nf3 $242 Nc6');

    test("no Lichess verdict on the move our report hasn't reached", () {
      expect(_classAt(live, 3, lichess: {3: _lichessInaccuracy}), isNull);
      // ...nor on the moves it has.
      expect(
        _classAt(live, 2, lichess: {2: _lichessInaccuracy}),
        MoveClass.best,
      );
    });

    test("our report's verdict once it lands", () {
      final reported = _game(r'1. e4 $242 e5 $247 2. Nf3 $242 Nc6 $244 $6');
      expect(
        _classAt(reported, 3, lichess: {3: _lichessInaccuracy}),
        MoveClass.inaccuracy,
      );
    });

    test('no bare `?!` the broadcast PGN carries without our report', () {
      expect(_classAt(_game(r'1. e4 $242 e5 $6'), 1), isNull);
      expect(
        _classAt(_game(r'1. e4 $242 e5 $6'), 1, showReport: false),
        isNull,
      );
    });

    test("the reader's own `?!`", () {
      expect(
        _classAt(
          live,
          3,
          userMoveNags: const {
            '3': [6],
          },
        ),
        MoveClass.inaccuracy,
      );
    });
  });

  test('a finished broadcast game takes no Lichess verdict either', () {
    final finished = _game(r'1. e4 $242 e5 $247 2. Nf3 $242 Nc6', live: false);
    expect(
      _classAt(
        finished,
        3,
        board: _board(status: '1-0'),
        lichess: {3: _lichessInaccuracy},
      ),
      isNull,
    );
  });

  test('a finished game from another source still takes Lichess where our '
      'report is silent', () {
    final finished = _game(r'1. e4 $242 e5 $247 2. Nf3 $242 Nc6', live: false);
    expect(
      _classAt(
        finished,
        3,
        board: _board(status: '1-0').copyWith(source: GameSource.twic),
        lichess: {3: _lichessInaccuracy},
      ),
      MoveClass.inaccuracy,
    );
  });

  test("the notation tree follows the report onto moves it already showed", () {
    // Same moves, so the same moves-only signature: the tree must still be
    // rebuilt for the game that carries the report.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final raw = _game('1. e4 e5');
    final reported = _game(r'1. e4 $242 e5 $247');
    final signature = notationGameSignature(raw);
    expect(notationGameSignature(reported), signature);

    NotationTree tree(ChessGame game) => container.read(
      notationTreeProvider(
        NotationTreeParams(game: game, signature: signature),
      ),
    );
    expect(tree(raw).mainline.first.move.nags, isNull);
    expect(tree(reported).mainline.first.move.nags, [242]);
    expect(tree(reported).mainline.last.move.nags, [247]);
  });
}
