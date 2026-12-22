import 'package:chessever2/repository/local_storage/for_you/for_you_feed_local_storage.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _Database implements AppDatabase {
  final entries = <String, CacheEntry>{};
  bool failWrites = false;
  Future<CacheEntry?>? readResult;

  @override
  Future<CacheEntry?> getCache({
    required String key,
    String? userId,
    Duration? maxAge,
  }) async => readResult ?? entries[key];

  @override
  Future<void> setCache({
    required String key,
    required String value,
    String? userId,
  }) async {
    if (failWrites) throw StateError('Cache write failed');
    entries[key] = CacheEntry(value: value, cachedAt: DateTime.now());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected database call: ${invocation.memberName}');
}

void main() {
  ForYouFeedCacheEntry cachedPage({String eventId = 'cached-event'}) =>
      ForYouFeedCacheEntry(
        filterKey: forYouFeedCacheFilterKey(defaultFilterPopupState),
        cachedAt: DateTime.now(),
        broadcasts: [
          GroupBroadcast(
            id: eventId,
            name: 'Cached event',
            createdAt: DateTime(2026),
            search: const [],
          ),
        ],
        gamesByEventId: const {},
        hasMore: false,
      );

  test('corrupt saved data is treated as a cache miss', () async {
    final database = _Database();
    final storage = ForYouFeedLocalStorage(database);
    await storage.write(cachedPage());
    final key = database.entries.keys.singleWhere(
      (key) => !key.contains('meta'),
    );
    database.entries[key] = CacheEntry(
      value: 'broken JSON',
      cachedAt: DateTime.now(),
    );
    expect(await storage.read(filterKey: cachedPage().filterKey), isNull);
  });

  test('saved Today data expires and cannot cross filters or midnight', () {
    final now = DateTime(2026, 10, 1, 12);
    final key = forYouFeedCacheFilterKey(defaultFilterPopupState);
    ForYouFeedCacheEntry entry(DateTime cachedAt) => ForYouFeedCacheEntry(
      filterKey: key,
      cachedAt: cachedAt,
      broadcasts: const [],
      gamesByEventId: const {},
      hasMore: false,
    );

    expect(entry(now).isFreshFor(key, now), isTrue);
    expect(entry(now).isFreshFor('another filter', now), isFalse);
    expect(
      entry(now.subtract(const Duration(minutes: 6))).isFreshFor(key, now),
      isFalse,
    );
    expect(
      entry(now.add(const Duration(seconds: 1))).isFreshFor(key, now),
      isFalse,
    );
    expect(
      entry(
        DateTime(2026, 9, 30, 23, 59),
      ).isFreshFor(key, DateTime(2026, 10, 1, 0, 1)),
      isFalse,
    );
  });
}
