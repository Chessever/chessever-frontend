import 'package:chessever2/screens/feed/news/news_repository.dart';
import 'package:flutter_test/flutter_test.dart';

// How often the Feed's news list goes to the network: only while the Feed can
// be seen, and without re-downloading every body when nothing changed.

Map<String, dynamic> _row({
  int id = 7,
  String title = 'Carlsen wins Norway Chess 2026',
  String content = 'Magnus Carlsen won again.',
  String updatedAt = '2026-09-17T08:00:00Z',
}) => {
  'id': id,
  'title': title,
  'summary': 'A clean sweep in Stavanger.',
  'content': content,
  'source_url': null,
  'image_url': null,
  'status': 'published',
  'published_at': '2026-09-16T12:00:00Z',
  'created_at': '2026-09-16T11:00:00Z',
  'updated_at': updatedAt,
};

class _Fetcher {
  _Fetcher(this.rows);

  List<Map<String, dynamic>> rows;
  int calls = 0;

  Future<List<Map<String, dynamic>>> call(int limit) async {
    calls++;
    return rows;
  }
}

class _MemoryCache implements NewsCacheStore {
  NewsCacheEntry? entry;
  int writes = 0;

  @override
  Future<NewsCacheEntry?> read(String key) async => entry;

  @override
  Future<void> write(String key, String value) async {
    writes++;
    entry = (value: value, storedAt: DateTime.now());
  }
}

void main() {
  group('FeedNewsRepository change check', () {
    test('an unchanged list costs a stamp read, not the bodies', () async {
      var clock = DateTime(2026, 9, 23, 12);
      final full = _Fetcher([_row(), _row(id: 8, title: 'Second')]);
      final stamps = _Fetcher(const []);
      void syncStamps() => stamps.rows = [
        for (final row in full.rows) Map.of(row)..remove('content'),
      ];
      syncStamps();
      final repo = FeedNewsRepository(
        fetchRows: full.call,
        fetchStamps: stamps.call,
        cache: _MemoryCache(),
        clock: () => clock,
      );

      final first = (await repo.refresh())!;
      expect(full.calls, 1);
      expect(stamps.calls, 0, reason: 'nothing to compare with yet');

      clock = clock.add(const Duration(minutes: 31));
      final same = (await repo.refresh())!;
      expect(stamps.calls, 1);
      expect(full.calls, 1);
      expect(identical(same.items, first.items), isTrue);
      expect(same.fetchedAt, clock, reason: 'checked, so fresh again');

      // An edit moves the stamps: the bodies are fetched.
      full.rows = [
        _row(content: 'Edited.', updatedAt: '2026-09-23T12:10:00Z'),
        _row(id: 8, title: 'Second'),
      ];
      syncStamps();
      clock = clock.add(const Duration(minutes: 31));
      final edited = (await repo.refresh())!;
      expect(full.calls, 2);
      expect(edited.items.first.content, 'Edited.');
      expect(identical(edited.items[1], first.items[1]), isTrue);

      // Stamps alone never vouch for a list past fullRefreshEvery.
      clock = clock.add(FeedNewsRepository.fullRefreshEvery);
      await repo.refresh();
      expect(full.calls, 3);
    });

    test(
      'a custom row fetcher without stamps always fetches in full',
      () async {
        final full = _Fetcher([_row()]);
        final repo = FeedNewsRepository(
          fetchRows: full.call,
          cache: _MemoryCache(),
        );
        await repo.refresh();
        await repo.refresh();
        expect(full.calls, 2);
      },
    );
  });
}
