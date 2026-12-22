import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// Copy and save rules (Trello #1457, contract section 8): a collection's
/// detail says whether this reader may copy its games (Copy PGN) and save
/// them (Save to Library, like). A board opened from the collection offers
/// exactly that; a server that does not say keeps both off, as before.

CollectionGameCard _card(String id, [CollectionCopyLevel? copy]) =>
    CollectionGameCard(
      id: id,
      copy: copy,
      white: CollectionPlayerSide(name: 'Fischer $id', key: 'name:f$id'),
      black: CollectionPlayerSide(name: 'Spassky $id', key: 'name:s$id'),
      event: 'World Championship 1972',
      playedOn: DateTime(1972, 7, 11),
    );

/// Section 10: one game kept back, one moves only, one with no level of its
/// own (it follows the collection's `analysis`).
final _cards = [
  _card('g1', CollectionCopyLevel.none),
  _card('g2', CollectionCopyLevel.moves),
  _card('g3'),
];

Map<String, dynamic> _detailJson({
  bool? locked,
  String? reason,
  Object? canCopy,
  Object? canSave,
  Object? copyRules,
}) => {
  'id': 'c1',
  'slug': 'fischer-72',
  'kind': 'book',
  'title': 'Reykjavik 1972',
  'access': 'premium',
  'offer': {
    'mode': 'paid',
    'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
  },
  'contentLocked': ?locked,
  'lockReason': ?reason,
  'canCopy': ?canCopy,
  'canSave': ?canSave,
  'copyRules': ?copyRules,
};

Collection _detail({
  bool? locked,
  String? reason,
  Object? canCopy,
  Object? canSave,
  Object? copyRules,
}) => Collection.fromJson(
  _detailJson(
    locked: locked,
    reason: reason,
    canCopy: canCopy,
    canSave: canSave,
    copyRules: copyRules,
  ),
);

const _movesBook = {
  'access': 'open',
  'copy': {'free': true, 'premium': true, 'buyers': true},
  'save': {'free': true, 'premium': true, 'buyers': true},
  'analysis': 'moves',
};

void main() {
  group('Collection copy rules parsing', () {
    test('a legacy detail with none of the fields can neither copy nor '
        'save', () {
      final legacy = Collection.fromJson({
        'id': 'x',
        'slug': 'x',
        'kind': 'book',
        'title': 'X',
        'access': 'premium',
      });
      expect(legacy.copyRules, isNull);
      expect(legacy.canCopy, isFalse);
      expect(legacy.canSave, isFalse);
    });

    test('null (the check was unavailable) reads as false', () {
      final unknown = _detail(canCopy: null, canSave: null);
      expect(unknown.canCopy, isFalse);
      expect(unknown.canSave, isFalse);
      final json = _detailJson()
        ..['canCopy'] = null
        ..['canSave'] = null;
      final explicitNull = Collection.fromJson(json);
      expect(explicitNull.canCopy, isFalse);
      expect(explicitNull.canSave, isFalse);
    });

    test('only a real true opens an action', () {
      expect(_detail(canCopy: true, canSave: false).canCopy, isTrue);
      expect(_detail(canCopy: true, canSave: false).canSave, isFalse);
      expect(_detail(canCopy: false, canSave: true).canSave, isTrue);
      expect(_detail(canCopy: 'true', canSave: 1).canCopy, isFalse);
      expect(_detail(canCopy: 'true', canSave: 1).canSave, isFalse);
    });

    test('copyRules parse whole, and a missing group keeps the default', () {
      final rules = Collection.fromJson(
        _detailJson(
          copyRules: {
            'copy': {'free': true, 'premium': true, 'buyers': true},
            'save': {'free': false, 'premium': true, 'buyers': false},
          },
        ),
      ).copyRules!;
      expect(
        rules.copy,
        const CollectionGroupRule(free: true, premium: true, buyers: true),
      );
      expect(
        rules.save,
        const CollectionGroupRule(free: false, premium: true, buyers: false),
      );

      final partial = CollectionCopyRules.fromJson({
        'copy': {'premium': true},
      })!;
      // §12: a field the server leaves out defaults to nobody, buyers
      // included — never to buyers-only.
      expect(
        partial.copy,
        const CollectionGroupRule(free: false, premium: true, buyers: false),
      );
      expect(partial.save, CollectionGroupRule.none);
      expect(const CollectionCopyRules().copy, CollectionGroupRule.none);
      expect(const CollectionCopyRules().save, CollectionGroupRule.none);
      expect(CollectionCopyRules.fromJson('nonsense'), isNull);
      expect(
        CollectionGroupRule.fromJson({'free': 'yes', 'buyers': null}),
        CollectionGroupRule.none,
      );
    });

    test('copyRules.analysis reads full or moves, anything else is full', () {
      CollectionCopyLevel analysis(Object? raw) =>
          CollectionCopyRules.fromJson({'analysis': raw})!.analysis;
      expect(analysis('moves'), CollectionCopyLevel.moves);
      expect(analysis(' Moves '), CollectionCopyLevel.moves);
      expect(analysis('full'), CollectionCopyLevel.full);
      // `none` is not a collection level: the section 8 groups say that.
      expect(analysis('none'), CollectionCopyLevel.full);
      expect(analysis('everything'), CollectionCopyLevel.full);
      expect(analysis(null), CollectionCopyLevel.full);
      expect(
        CollectionCopyRules.fromJson({})!.analysis,
        CollectionCopyLevel.full,
      );
      expect(
        CollectionCopyRules.fromJson({'analysis': 'moves'}),
        isNot(CollectionCopyRules.fromJson({'analysis': 'full'})),
      );
    });

    test('a card reads its copy level; missing or unknown is null', () {
      CollectionCopyLevel? copy(Object? raw) =>
          CollectionGameCard.fromJson({'id': 'g', 'copy': raw}).copy;
      expect(copy('full'), CollectionCopyLevel.full);
      expect(copy('moves'), CollectionCopyLevel.moves);
      expect(copy('none'), CollectionCopyLevel.none);
      expect(copy('NONE'), CollectionCopyLevel.none);
      expect(copy('partial'), isNull);
      expect(copy(1), isNull);
      expect(CollectionGameCard.fromJson({'id': 'g'}).copy, isNull);
      // A browse copy keeps the level.
      expect(
        CollectionGameCard.fromJson({
          'id': 'g',
          'copy': 'none',
        }).withoutPgn().copy,
        CollectionCopyLevel.none,
      );
    });

    test('a game\'s level: its card, else the collection\'s, else none '
        'without rules (§12)', () {
      final moves = _detail(copyRules: _movesBook);
      final full = _detail(copyRules: {..._movesBook, 'analysis': 'full'});
      final legacy = _detail();
      expect(
        collectionGameCopyLevel(_card('a', CollectionCopyLevel.full), moves),
        CollectionCopyLevel.full,
      );
      expect(
        collectionGameCopyLevel(_card('a', CollectionCopyLevel.none), full),
        CollectionCopyLevel.none,
      );
      expect(
        collectionGameCopyLevel(_card('a'), moves),
        CollectionCopyLevel.moves,
      );
      expect(
        collectionGameCopyLevel(_card('a'), full),
        CollectionCopyLevel.full,
      );
      // No rules sent (a legacy detail, or no collection at all): no
      // verdict, so the game fails closed (§12).
      expect(
        collectionGameCopyLevel(_card('a'), legacy),
        CollectionCopyLevel.none,
      );
      expect(collectionGameCopyLevel(_card('a')), CollectionCopyLevel.none);
      expect(collectionGameCopyLevels(_cards, moves), {
        'g1': CollectionCopyLevel.none,
        'g2': CollectionCopyLevel.moves,
        'g3': CollectionCopyLevel.moves,
      });
      // No collection at all: a card's own level is its verdict and
      // stands; a card with none fails closed (§12).
      expect(collectionGameCopyLevels(_cards), {
        'g1': CollectionCopyLevel.none,
        'g2': CollectionCopyLevel.moves,
        'g3': CollectionCopyLevel.none,
      });
    });

    test('missing, null or unknown access is restricted; only open opens '
        '(CONTRACT §12)', () {
      CollectionCopyRules rules(Object? raw) =>
          CollectionCopyRules.fromJson({'access': raw})!;
      expect(rules(null).access, CollectionPgnAccess.restricted);
      expect(rules('open').access, CollectionPgnAccess.open);
      expect(rules(' Open ').access, CollectionPgnAccess.open);
      expect(rules('restricted').access, CollectionPgnAccess.restricted);
      expect(rules('yes').access, CollectionPgnAccess.restricted);
      expect(rules(true).access, CollectionPgnAccess.restricted);
      expect(
        CollectionCopyRules.fromJson({
          'copy': {'free': true},
        })!.access,
        CollectionPgnAccess.restricted,
      );
      expect(rules(null).isOpen, isFalse);
      expect(CollectionPgnAccess.open.apiValue, 'open');
      expect(CollectionPgnAccess.restricted.apiValue, 'restricted');
    });

    test('scope: perGame in any case, collection otherwise; the wire '
        'value is camelCase perGame', () {
      CollectionCopyScope scope(Object? raw) =>
          CollectionCopyRules.fromJson({'scope': raw})!.scope;
      expect(scope('perGame'), CollectionCopyScope.perGame);
      expect(scope('pergame'), CollectionCopyScope.perGame);
      expect(scope('PERGAME'), CollectionCopyScope.perGame);
      expect(scope('collection'), CollectionCopyScope.collection);
      expect(scope('everything'), CollectionCopyScope.collection);
      expect(scope(null), CollectionCopyScope.collection);
      expect(CollectionCopyScope.perGame.apiValue, 'perGame');
      expect(CollectionCopyScope.collection.apiValue, 'collection');
      final perGame = CollectionCopyRules.fromJson({
        'access': 'open',
        'scope': 'perGame',
      })!;
      expect(perGame.isPerGame, isTrue);
      // Scope alone never opens a restricted book.
      final closed = CollectionCopyRules.fromJson({'scope': 'perGame'})!;
      expect(closed.isPerGame, isFalse);
      expect(
        CollectionGameAccess.tryParse('buyers'),
        CollectionGameAccess.buyers,
      );
      expect(
        CollectionGameAccess.tryParse('Everyone'),
        CollectionGameAccess.everyone,
      );
      expect(CollectionGameAccess.tryParse('members'), isNull);
      expect(CollectionGameAccess.buyers.apiValue, 'buyers');
    });

    test('a restricted collection\'s games are all none, even when an '
        'older server sends a card level and canCopy true', () {
      final restricted = _detail(
        canCopy: true,
        canSave: true,
        // No access field at all: an older server's rules.
        copyRules: {
          'copy': {'free': true, 'premium': true, 'buyers': true},
          'save': {'free': true, 'premium': true, 'buyers': true},
          'analysis': 'full',
        },
      );
      expect(restricted.pgnRestricted, isTrue);
      expect(restricted.effectiveCanCopy, isFalse);
      expect(restricted.effectiveCanSave, isFalse);
      expect(restricted.canSaveGames, isFalse);
      expect(
        collectionGameCopyLevel(
          _card('a', CollectionCopyLevel.full),
          restricted,
        ),
        CollectionCopyLevel.none,
      );
      expect(collectionGameCopyLevels(_cards, restricted), {
        'g1': CollectionCopyLevel.none,
        'g2': CollectionCopyLevel.none,
        'g3': CollectionCopyLevel.none,
      });
    });

    test('an open collection: the effective gate mirrors the server, and '
        'save never exceeds copy', () {
      final open = _detail(
        canCopy: true,
        canSave: true,
        copyRules: {..._movesBook, 'access': 'open'},
      );
      expect(open.pgnRestricted, isFalse);
      expect(open.effectiveCanCopy, isTrue);
      expect(open.effectiveCanSave, isTrue);
      expect(open.canSaveGames, isTrue);
      final noCopy = _detail(
        canCopy: false,
        canSave: true,
        copyRules: {..._movesBook, 'access': 'open'},
      );
      expect(noCopy.effectiveCanCopy, isFalse);
      expect(noCopy.effectiveCanSave, isFalse);
      expect(noCopy.canSaveGames, isFalse);
      // No rules at all (a list row, a very old server): no verdict, so
      // restricted — a stray canCopy true cannot open copy (§12).
      final legacy = _detail(canCopy: true, canSave: true);
      expect(legacy.pgnRestricted, isTrue);
      expect(legacy.effectiveCanCopy, isFalse);
      expect(legacy.effectiveCanSave, isFalse);
    });

    test('per-game scope: a card copy of none blocks, a card with no '
        'level of its own fails closed', () {
      final perGame = _detail(
        canCopy: true,
        canSave: true,
        copyRules: {
          'access': 'open',
          'scope': 'perGame',
          'copy': {'free': true, 'premium': true, 'buyers': true},
          'save': {'free': true, 'premium': true, 'buyers': true},
          'analysis': 'full',
        },
      );
      expect(perGame.copyRules!.isPerGame, isTrue);
      expect(perGame.effectiveCanCopy, isTrue);
      expect(
        collectionGameCopyLevel(_card('a', CollectionCopyLevel.none), perGame),
        CollectionCopyLevel.none,
      );
      expect(
        collectionGameCopyLevel(_card('a', CollectionCopyLevel.full), perGame),
        CollectionCopyLevel.full,
      );
      expect(
        collectionGameCopyLevel(_card('a'), perGame),
        CollectionCopyLevel.none,
      );
      final board = ChessBoardScreenNew(
        currentIndex: 0,
        games: const [],
        viewSource: ChessboardView.tour,
        allowGameExport: false,
        allowGameCopy: perGame.effectiveCanCopy,
        allowGameSave: perGame.effectiveCanSave,
        gameCopyLevels: collectionGameCopyLevels(_cards, perGame),
      );
      // g1 is none on its card: nothing leaves for it.
      expect(board.allowCopyFor('g1'), isFalse);
      expect(board.allowShareFor('g1'), isFalse);
      expect(board.allowSaveFor('g1'), isFalse);
      expect(board.allowLikeFor('g1'), isFalse);
      // g2 (moves on its card) still copies, moves only.
      expect(board.allowCopyFor('g2'), isTrue);
      expect(board.movesOnlyExportFor('g2'), isTrue);
      // g3 has no card level of its own under a per-game scope: closed.
      expect(board.allowCopyFor('g3'), isFalse);
    });

    test('withVerdict keeps the answers, and replaces them when given', () {
      final open = _detail(canCopy: true, canSave: true);
      final locked = open.withVerdict(
        contentLocked: true,
        lockReason: kCollectionLockPurchaseRequired,
      );
      expect(locked.canCopy, isTrue);
      expect(locked.canSave, isTrue);
      final closed = open.withVerdict(canCopy: false);
      expect(closed.canCopy, isFalse);
      expect(closed.canSave, isTrue);
    });
  });

  group('ChessBoardScreenNew copy and save flags', () {
    ChessBoardScreenNew board({bool? export, bool? copy, bool? save}) =>
        export == null
        ? ChessBoardScreenNew(
            currentIndex: 0,
            games: const [],
            viewSource: ChessboardView.tour,
            allowGameCopy: copy,
            allowGameSave: save,
          )
        : ChessBoardScreenNew(
            currentIndex: 0,
            games: const [],
            viewSource: ChessboardView.tour,
            allowGameExport: export,
            allowGameCopy: copy,
            allowGameSave: save,
          );

    test('an existing caller that passes nothing copies and saves', () {
      final b = board();
      expect(b.allowGameExport, isTrue);
      expect(b.allowGameCopy, isTrue);
      expect(b.allowGameSave, isTrue);
    });

    test('allowGameExport: false alone still closes both', () {
      final b = board(export: false);
      expect(b.allowGameCopy, isFalse);
      expect(b.allowGameSave, isFalse);
    });

    test('a like follows save only when save is passed', () {
      // Likes were never tied to allowGameExport: a board that only turns
      // export off (a broadcast story) keeps them.
      expect(board().allowGameLike, isTrue);
      expect(board(export: false).allowGameLike, isTrue);
      expect(board(export: false, save: false).allowGameLike, isFalse);
      expect(board(export: false, save: true).allowGameLike, isTrue);
      expect(board(save: false).allowGameLike, isFalse);
    });

    test('with no levels every game copies and saves as the flags say', () {
      final b = board();
      expect(b.gameCopyLevels, isNull);
      expect(b.copyLevelFor('g1'), CollectionCopyLevel.full);
      expect(b.allowCopyFor('g1'), isTrue);
      expect(b.allowSaveFor('g1'), isTrue);
      expect(b.allowLikeFor('g1'), isTrue);
      expect(b.movesOnlyExportFor('g1'), isFalse);
      final closed = board(export: false, save: false);
      expect(closed.allowCopyFor('g1'), isFalse);
      expect(closed.allowSaveFor('g1'), isFalse);
      expect(closed.allowLikeFor('g1'), isFalse);
    });

    test('each game resolves its own level', () {
      final b = ChessBoardScreenNew(
        currentIndex: 0,
        games: const [],
        viewSource: ChessboardView.tour,
        allowGameExport: false,
        allowGameCopy: true,
        allowGameSave: true,
        gameCopyLevels: const {
          'g1': CollectionCopyLevel.none,
          'g2': CollectionCopyLevel.moves,
          'g3': CollectionCopyLevel.full,
        },
      );
      // none: nothing leaves the board, whatever the reader's rights.
      expect(b.allowCopyFor('g1'), isFalse);
      expect(b.allowSaveFor('g1'), isFalse);
      expect(b.allowLikeFor('g1'), isFalse);
      // moves: offered, and what leaves is the moves-only PGN.
      expect(b.allowCopyFor('g2'), isTrue);
      expect(b.allowSaveFor('g2'), isTrue);
      expect(b.allowLikeFor('g2'), isTrue);
      expect(b.movesOnlyExportFor('g2'), isTrue);
      // full: as published.
      expect(b.allowCopyFor('g3'), isTrue);
      expect(b.allowSaveFor('g3'), isTrue);
      expect(b.movesOnlyExportFor('g3'), isFalse);
      // A game with no entry on a board given a map (a collection board)
      // fails closed (§12): the map is the verdict, and it did not name
      // this game. A board given no map at all keeps full (above).
      expect(b.copyLevelFor('unlisted'), CollectionCopyLevel.none);
      expect(b.allowCopyFor('unlisted'), isFalse);
      expect(b.allowSaveFor('unlisted'), isFalse);
      expect(b.movesOnlyExportFor('unlisted'), isFalse);
    });

    test('a level never widens the reader\'s rights', () {
      final b = ChessBoardScreenNew(
        currentIndex: 0,
        games: const [],
        viewSource: ChessboardView.tour,
        allowGameExport: false,
        allowGameCopy: false,
        allowGameSave: false,
        gameCopyLevels: const {'g3': CollectionCopyLevel.full},
      );
      expect(b.allowCopyFor('g3'), isFalse);
      expect(b.allowSaveFor('g3'), isFalse);
      expect(b.allowLikeFor('g3'), isFalse);
    });

    test('each flag overrides the default on its own', () {
      final copyOnly = board(export: false, copy: true);
      expect(copyOnly.allowGameCopy, isTrue);
      expect(copyOnly.allowGameSave, isFalse);
      final saveOnly = board(export: false, save: true);
      expect(saveOnly.allowGameCopy, isFalse);
      expect(saveOnly.allowGameSave, isTrue);
      final closed = board(copy: false, save: false);
      expect(closed.allowGameCopy, isFalse);
      expect(closed.allowGameSave, isFalse);
    });
  });
}
