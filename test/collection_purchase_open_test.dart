import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/screens/collections/collection_gate.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/stories/story_models.dart';
import 'package:chessever2/screens/stories/story_viewer.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A buyer opens the collection they paid for: its games are theirs whole.
/// The past-event gate and the single-game board stand in for Premium, so
/// a reader who bought a book of 1970s games without Premium must never
/// meet the Premium chooser after paying, nor a board cut down to one game.

CollectionGameCard _card(String id) => CollectionGameCard(
  id: id,
  white: CollectionPlayerSide(name: 'Fischer $id', key: 'name:f$id'),
  black: CollectionPlayerSide(name: 'Spassky $id', key: 'name:s$id'),
  event: 'World Championship 1972',
  playedOn: DateTime(1972, 7, 11),
);

final _cards = [_card('g1'), _card('g2'), _card('g3')];

Collection _paid({bool? locked, String? reason}) => Collection.fromJson({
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
});

/// The server after the purchase: the detail opens and the PGNs come.
class _Server implements CollectionsRepository {
  _Server(this.detail);

  Collection detail;
  int playableReads = 0;

  @override
  VoidCallback holdFreshAccess(String slug) => () {};

  @override
  Future<Collection> fetchCollection(String slug) async => detail;

  @override
  Future<List<CollectionGame>> fetchPlayableGames(String slug) async {
    playableReads++;
    return [for (final c in _cards) CollectionGame.fromPreviewCard(c)!];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<({List<(String, int)> boards, List<String> asked, _Server server})>
  open(
    WidgetTester tester, {
    required Collection detail,
    bool buys = false,
  }) async {
    final server = _Server(detail);
    final boards = <(String, int)>[];
    final asked = <String>[];
    final previews = [
      for (final c in _cards) CollectionGame.fromPreviewCard(c)!.game,
    ];
    final batch = StoryBatch(games: const [], ordered: previews);
    final story = StoryGame(
      game: previews[1],
      segments: const [],
      // A day pick: the board steps through the collection's own list.
      collectionSlug: 'fischer-72',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionsRepositoryProvider.overrideWithValue(server),
          currentUserProvider.overrideWith(
            (ref) => AppUser(
              id: 'buyer',
              email: 'buyer@example.com',
              createdAt: DateTime(2026, 1, 1),
            ),
          ),
          // A buyer without Premium.
          premiumAccessProvider.overrideWith((ref) => false),
          storyPremiumChooserProvider.overrideWithValue((
            context,
            collection,
          ) async {
            asked.add(
              collectionGateFor(collection) == CollectionGate.purchase
                  ? 'purchase'
                  : 'premium',
            );
            if (buys) server.detail = _paid(locked: false);
            return buys;
          }),
          storyBoardOpenerProvider.overrideWithValue((
            context,
            ref, {
            required games,
            required index,
            required moves,
            allowCopy,
            allowShare,
            allowSave,
            copyLevels,
          }) async {
            boards.add(([for (final g in games) g.gameId].join(','), index));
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
    return (boards: boards, asked: asked, server: server);
  }

  testWidgets('an owner opens an old game of a bought book on the whole book', (
    tester,
  ) async {
    final result = await open(tester, detail: _paid(locked: false));
    expect(result.asked, isEmpty);
    expect(result.boards, [('g1,g2,g3', 1)]);
  });

  testWidgets('just bought: the board opens, with no Premium ask after it', (
    tester,
  ) async {
    final result = await open(
      tester,
      detail: _paid(locked: true, reason: 'purchase_required'),
      buys: true,
    );
    expect(result.asked, ['purchase']);
    expect(result.server.playableReads, 1);
    expect(result.boards, [('g1,g2,g3', 1)]);
  });

  testWidgets('turned down, no board and no PGN read', (tester) async {
    final result = await open(
      tester,
      detail: _paid(locked: true, reason: 'purchase_required'),
    );
    expect(result.asked, ['purchase']);
    expect(result.server.playableReads, 0);
    expect(result.boards, isEmpty);
  });

  test('sold separately: by its offer, or by the server\'s verdict', () {
    expect(collectionSoldSeparately(_paid()), isTrue);
    final legacy = Collection.fromJson({
      'id': 'x',
      'slug': 'x',
      'kind': 'book',
      'title': 'X',
      'access': 'premium',
    });
    expect(collectionSoldSeparately(legacy), isFalse);
    expect(
      collectionSoldSeparately(
        legacy.withVerdict(
          contentLocked: true,
          lockReason: 'purchase_required',
        ),
      ),
      isTrue,
    );
  });
}
