import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/collections/collection_gate.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/open_collection_game.dart';
import 'package:chessever2/screens/stories/story_models.dart';
import 'package:chessever2/screens/stories/story_viewer.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Copy and save rules (Trello #1457, contract section 8): a collection's
/// detail says whether this reader may copy its games (Copy PGN) and save
/// them (Save to Library, like). A board opened from the collection offers
/// exactly that; a server that does not say keeps both off, as before.

CollectionGameCard _card(String id) => CollectionGameCard(
  id: id,
  white: CollectionPlayerSide(name: 'Fischer $id', key: 'name:f$id'),
  black: CollectionPlayerSide(name: 'Spassky $id', key: 'name:s$id'),
  event: 'World Championship 1972',
  playedOn: DateTime(1972, 7, 11),
);

final _cards = [_card('g1'), _card('g2'), _card('g3')];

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
}) => Collection.fromJson(
  _detailJson(
    locked: locked,
    reason: reason,
    canCopy: canCopy,
    canSave: canSave,
  ),
);

class _Server implements CollectionsRepository {
  _Server(this.detail);

  Collection detail;
  int detailReads = 0;

  @override
  VoidCallback holdFreshAccess(String slug) => () {};

  @override
  Future<Collection> fetchCollection(String slug) async {
    detailReads++;
    return detail;
  }

  @override
  Future<List<CollectionGame>> fetchPlayableGames(String slug) async => [
    for (final c in _cards) CollectionGame.fromPreviewCard(c)!,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Pages extends NavigatorObserver {
  MaterialPageRoute<void>? last;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute<void>) last = route;
  }
}

final _buyer = AppUser(
  id: 'buyer',
  email: 'buyer@example.com',
  createdAt: DateTime(2026, 1, 1),
);

List<GamesTourModel> get _previews => [
  for (final c in _cards) CollectionGame.fromPreviewCard(c)!.game,
];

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
      expect(
        partial.copy,
        const CollectionGroupRule(free: false, premium: true, buyers: true),
      );
      expect(partial.save, CollectionGroupRule.buyersOnly);
      expect(CollectionCopyRules.fromJson('nonsense'), isNull);
      expect(
        CollectionGroupRule.fromJson({'free': 'yes', 'buyers': null}),
        CollectionGroupRule.buyersOnly,
      );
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

  group('a board opened from a collection', () {
    Future<(ChessBoardScreenNew?, _Server)> openBook(
      WidgetTester tester,
      Collection detail,
    ) async {
      final server = _Server(detail);
      final pages = _Pages();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionsRepositoryProvider.overrideWithValue(server),
            currentUserProvider.overrideWith((ref) => _buyer),
            premiumAccessProvider.overrideWith((ref) => false),
          ],
          child: MaterialApp(
            navigatorObservers: [pages],
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => openCollectionGame(
                  context,
                  ref,
                  slug: 'fischer-72',
                  previews: _previews,
                  index: 1,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      // Let the reads land and the route be pushed, without mounting the
      // live board.
      await tester.idle();
      final route = pages.last;
      final board = route == null
          ? null
          : route.builder(tester.element(find.text('open')))
                as ChessBoardScreenNew;
      await tester.pumpWidget(const SizedBox.shrink());
      return (board, server);
    }

    for (final (copy, save) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      testWidgets('passes canCopy=$copy and canSave=$save', (tester) async {
        final (board, _) = await openBook(
          tester,
          _detail(locked: false, canCopy: copy, canSave: save),
        );
        expect(board, isNotNull);
        expect(board!.allowGameExport, isFalse);
        expect(board.allowGameCopy, copy);
        expect(board.allowGameSave, save);
        expect(board.games.map((g) => g.gameId), ['g1', 'g2', 'g3']);
      });
    }

    testWidgets('a server that does not say keeps both off', (tester) async {
      final (board, server) = await openBook(tester, _detail(locked: false));
      expect(board!.allowGameCopy, isFalse);
      expect(board.allowGameSave, isFalse);
      // No access was asked for, so the first detail is the answer.
      expect(server.detailReads, 1);
    });
  });

  group('a story opened from a collection', () {
    Future<(List<(bool?, bool?)>, _Server)> openStory(
      WidgetTester tester, {
      required Collection detail,
      Collection? afterPurchase,
      StoryBoardSource? source,
    }) async {
      final server = _Server(detail);
      final rights = <(bool?, bool?)>[];
      final previews = _previews;
      final batch = StoryBatch(games: const [], ordered: previews);
      final story = StoryGame(
        game: previews[1],
        segments: const [],
        collectionSlug: 'fischer-72',
        source: source,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionsRepositoryProvider.overrideWithValue(server),
            currentUserProvider.overrideWith((ref) => _buyer),
            premiumAccessProvider.overrideWith((ref) => false),
            storyPremiumChooserProvider.overrideWithValue((
              context,
              collection,
            ) async {
              expect(collectionGateFor(collection), CollectionGate.purchase);
              if (afterPurchase == null) return false;
              server.detail = afterPurchase;
              return true;
            }),
            storyBoardOpenerProvider.overrideWithValue((
              context,
              ref, {
              required games,
              required index,
              required moves,
              allowCopy,
              allowSave,
            }) async {
              rights.add((allowCopy, allowSave));
            }),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => openStoryGame(
                  context,
                  ref,
                  collection: detail,
                  batch: batch,
                  story: story,
                  moveIndex: 0,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return (rights, server);
    }

    testWidgets('an owner gets the detail\'s answers', (tester) async {
      final (rights, _) = await openStory(
        tester,
        detail: _detail(locked: false, canCopy: true, canSave: false),
      );
      expect(rights, [(true, false)]);
    });

    testWidgets('a legacy detail opens with neither', (tester) async {
      final (rights, _) = await openStory(
        tester,
        detail: _detail(locked: false),
      );
      expect(rights, [(false, false)]);
    });

    testWidgets('just bought: the answers come from the detail read after '
        'the purchase', (tester) async {
      final (rights, server) = await openStory(
        tester,
        detail: _detail(
          locked: true,
          reason: kCollectionLockPurchaseRequired,
          canCopy: false,
          canSave: false,
        ),
        afterPurchase: _detail(locked: false, canCopy: true, canSave: true),
      );
      expect(rights, [(true, true)]);
      expect(server.detailReads, 2);
    });

    testWidgets('a PGN story passes no rules, so the board keeps its '
        'defaults', (tester) async {
      final (rights, server) = await openStory(
        tester,
        detail: _detail(locked: false, canCopy: true, canSave: true),
        source: StoryBoardSource.pgn,
      );
      expect(rights, [(null, null)]);
      expect(server.detailReads, 0);
    });

    testWidgets('turned down: no board', (tester) async {
      final (rights, _) = await openStory(
        tester,
        detail: _detail(
          locked: true,
          reason: kCollectionLockPurchaseRequired,
          canCopy: true,
          canSave: true,
        ),
      );
      expect(rights, isEmpty);
    });
  });
}
