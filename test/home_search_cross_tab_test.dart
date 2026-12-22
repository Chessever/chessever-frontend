import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart'
    show CollectionsPage;
import 'package:chessever2/screens/collections/collections_data.dart'
    show
        Collection,
        CollectionKind,
        CollectionsRepository,
        collectionsRepositoryProvider;
import 'package:chessever2/screens/search/search_feeds.dart';
import 'package:chessever2/screens/search/search_landing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The app-wide search lives on the Search tab; the Events lists (opened
/// from Profile) keep a search field of their own. Both drive the same
/// app-wide search providers, so neither may show the other's query.
///
/// The tab's page draws nothing of its own: every event, player, opening and
/// smart event is the card the app draws it in elsewhere, with that card's
/// own tap and long-press.
void main() {
  // Layout is measured in the app's own face, not the square test font,
  // whose figures run several times wider than any real line.
  setUpAll(() async {
    final fonts = FontLoader('InterDisplay');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(
        File(
          'assets/fonts/Inter-$weight.otf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await fonts.load();
  });

  group('the sections\' sources', () {
    test('Collections reads the catalog a page at a time, never the whole '
        'of it', () async {
      final repository = _PagedCollections(total: 90);
      final container = ProviderContainer(
        overrides: [
          collectionsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      container.listen(searchCollectionsFeedProvider, (_, __) {});
      expect(container.read(searchCollectionsFeedProvider).ready, isFalse);
      await pumpEventQueue();
      var feed = container.read(searchCollectionsFeedProvider);
      expect(feed.items, hasLength(40));
      expect(feed.hasMore, isTrue);
      await container.read(searchCollectionsFeedProvider.notifier).loadMore();
      await container.read(searchCollectionsFeedProvider.notifier).loadMore();
      feed = container.read(searchCollectionsFeedProvider);
      expect(repository.offsets, [0, 40, 80]);
      expect(feed.items, hasLength(90));
      expect(feed.hasMore, isFalse);
    });

    test('Coming up keeps every card it has listed when the upcoming view '
        'is read again, and reads on from where it stopped', () async {
      final read = [
        for (var i = 0; i < searchUpcomingReadLimit; i++) _upcomingNumbered(i),
      ];
      final broadcasts = _Broadcasts();
      final container = ProviderContainer(
        overrides: [
          searchUpcomingProvider.overrideWith((ref) async => List.of(read)),
          searchLiveIdsKeyProvider.overrideWith((ref) => ''),
          groupBroadcastRepositoryProvider.overrideWith((ref) => broadcasts),
        ],
      );
      addTearDown(container.dispose);
      container.listen(searchUpcomingProvider, (_, __) {});
      container.listen(searchComingUpFeedProvider, (_, __) {});
      await pumpEventQueue();
      final notifier = container.read(searchComingUpFeedProvider.notifier);
      expect(
        container.read(searchComingUpFeedProvider).items,
        hasLength(searchLandingUpcomingLimit),
      );
      await notifier.loadMore();
      final listed = [
        for (final event in container.read(searchComingUpFeedProvider).items)
          event.id,
      ];
      expect(listed, hasLength(searchUpcomingReadLimit));

      // Read again (one of them started, or the read grew old): the same
      // events, a new read.
      container.invalidate(searchUpcomingProvider);
      await pumpEventQueue();
      final feed = container.read(searchComingUpFeedProvider);
      expect([for (final event in feed.items) event.id], listed);
      expect(feed.hasMore, isTrue);
      await container.read(searchComingUpFeedProvider.notifier).loadMore();
      expect(broadcasts.upcomingOffsets, [searchUpcomingReadLimit]);
    });

    test('a page that lands after the source was read again is dropped, and '
        'moves no cursor', () async {
      final repository = _PagedCollections(total: 200)..hold = Completer();
      final container = ProviderContainer(
        overrides: [
          collectionsRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      container.listen(searchCollectionsFeedProvider, (_, __) {});
      await pumpEventQueue();
      // The first read is held; the source is read again meanwhile.
      container.invalidate(searchCollectionsFeedProvider);
      container.read(searchCollectionsFeedProvider);
      repository.hold!.complete();
      repository.hold = null;
      await pumpEventQueue();
      await container.read(searchCollectionsFeedProvider.notifier).loadMore();
      expect(repository.offsets, [0, 0, 40]);
      final ids = container
          .read(searchCollectionsFeedProvider)
          .items
          .map((c) => c.id);
      expect(ids, hasLength(80));
      expect(ids.toSet(), hasLength(80));
    });
  });
}

/// Group broadcast reads: a by-id lookup recorded (and never answered),
/// and the tours behind any event card's long-press, answered at once.
class _Broadcasts implements GroupBroadcastRepository {
  final calls = <List<String>>[];

  @override
  Future<List<GroupBroadcast>> getGroupBroadcastsByIdsOrNames(
    List<String> identifiers,
  ) {
    calls.add(List.of(identifiers));
    return Completer<List<GroupBroadcast>>().future;
  }

  @override
  Future<List<String>> getTourIdsForGroupBroadcast(String id) async => [
    '$id-tour',
  ];

  /// The upcoming view past Coming up's first read: [upcomingPages] in turn.
  final upcomingOffsets = <int?>[];
  List<List<GroupBroadcast>> upcomingPages = const [];

  @override
  Future<List<GroupBroadcast>> getUpcomingGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
  }) async {
    upcomingOffsets.add(offset);
    final page = upcomingOffsets.length - 1;
    return page < upcomingPages.length ? upcomingPages[page] : const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An event coming up, strongest first by [i], starting [i] days apart.
GroupEventCardModel _upcomingNumbered(int i) => GroupEventCardModel(
  id: 'up-n$i',
  title: 'Upcoming Open $i',
  dates: '',
  maxAvgElo: 2700 - i,
  timeUntilStart: '',
  tourEventCategory: TourEventCategory.upcoming,
  timeControl: 'Classical',
  startDate: DateTime.utc(2027, 3, 1 + i),
  endDate: DateTime.utc(2027, 3, 10 + i),
);

/// The collections catalog, [total] books in pages of 40; each read's
/// offset recorded, and held while [hold] is set. The whole catalog is
/// never read.
class _PagedCollections implements CollectionsRepository {
  _PagedCollections({required this.total});

  final int total;
  final offsets = <int>[];
  Completer<void>? hold;

  @override
  Future<CollectionsPage> searchBooks(
    CollectionSearchQuery query,
    int offset,
  ) async {
    offsets.add(offset);
    final wait = hold;
    if (wait != null) await wait.future;
    final end = math.min(offset + 40, total);
    return CollectionsPage(
      items: [
        for (var i = offset; i < end; i++)
          Collection(
            id: 'book-$i',
            slug: 'book-$i',
            kind: CollectionKind.book,
            title: 'Book $i',
            gameCount: 10,
          ),
      ],
      total: total,
      limit: 40,
      offset: offset,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
