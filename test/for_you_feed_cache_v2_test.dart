import 'package:chessever2/repository/local_storage/for_you/for_you_feed_local_storage.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _Database implements AppDatabase {
  final entries = <String, CacheEntry>{};
  final reads = <String>[];
  final removed = <String>[];

  @override
  Future<CacheEntry?> getCache({
    required String key,
    String? userId,
    Duration? maxAge,
  }) async {
    reads.add(key);
    return entries[key];
  }

  @override
  Future<void> setCache({
    required String key,
    required String value,
    String? userId,
  }) async {
    entries[key] = CacheEntry(value: value, cachedAt: DateTime.now());
  }

  @override
  Future<void> removeCache({required String key, String? userId}) async {
    removed.add(key);
    entries.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected database call: ${invocation.memberName}');
}

ForYouFeedCacheEntry _page({
  required DateTime cachedAt,
  int events = 1,
  String name = 'Event',
}) => ForYouFeedCacheEntry(
  filterKey: forYouFeedCacheFilterKey(defaultFilterPopupState),
  cachedAt: cachedAt,
  broadcasts: [
    for (var i = 0; i < events; i++)
      GroupBroadcast(
        id: 'event-$i',
        name: '$name $i ${'x' * 1200}',
        createdAt: DateTime(2026),
        search: const [],
      ),
  ],
  gamesByEventId: const {},
  hasMore: true,
);

void main() {
  final filterKey = forYouFeedCacheFilterKey(defaultFilterPopupState);

  test('a fresh page round-trips through the meta and page keys', () async {
    final database = _Database();
    final storage = ForYouFeedLocalStorage(database);
    await storage.write(_page(cachedAt: DateTime.now()));
    expect(database.entries.keys, hasLength(2));

    final read = await storage.read(filterKey: filterKey);
    expect(read?.broadcasts.single.id, 'event-0');
    expect(read?.hasMore, isTrue);
  });

  test('a stale page is turned down without reading or decoding it', () async {
    final database = _Database();
    final storage = ForYouFeedLocalStorage(database);
    await storage.write(
      _page(cachedAt: DateTime.now().subtract(const Duration(minutes: 30))),
    );
    database.reads.clear();

    expect(await storage.read(filterKey: filterKey), isNull);
    expect(database.reads, hasLength(1), reason: 'only the small meta key');

    // As a fallback (the server failed) it is still good.
    final fallback = await storage.read(filterKey: filterKey, fallback: true);
    expect(fallback?.broadcasts.single.id, 'event-0');
  });

  test('another filter never reads the page', () async {
    final database = _Database();
    final storage = ForYouFeedLocalStorage(database);
    await storage.write(_page(cachedAt: DateTime.now()));
    database.reads.clear();
    expect(await storage.read(filterKey: 'other'), isNull);
    expect(database.reads, hasLength(1));
  });

  test('a large page decodes and encodes off the UI isolate', () async {
    final page = _page(cachedAt: DateTime.now(), events: 60);
    final encoded = await encodeForYouFeedCache(page);
    expect(
      encoded.length,
      greaterThan(ForYouFeedLocalStorage.isolateThreshold),
    );
    final decoded = await decodeForYouFeedCache(encoded);
    expect(decoded.broadcasts, hasLength(60));
    expect(decoded.broadcasts.last.id, 'event-59');
  });

  test('a corrupt large page is a miss, not a crash', () async {
    final database = _Database();
    final storage = ForYouFeedLocalStorage(database);
    await storage.write(_page(cachedAt: DateTime.now(), events: 60));
    final pageKey = database.entries.keys.singleWhere(
      (key) => !key.contains('meta'),
    );
    database.entries[pageKey] = CacheEntry(
      value: '{${'x' * 60000}',
      cachedAt: DateTime.now(),
    );
    expect(await storage.read(filterKey: filterKey), isNull);
  });
}
