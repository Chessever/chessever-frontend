import 'dart:math' as math;

import 'package:chessever2/screens/feed/news/feed_news.dart';
import 'package:chessever2/screens/feed/news/news_content.dart';
import 'package:chessever2/screens/feed/news/news_repository.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(
  int id, {
  int? hour,
  bool partner = false,
  String? imageUrl,
  String? content,
}) => {
  'id': id,
  'title': '${partner ? 'Partner' : 'ChessEver'} story $id',
  'summary': 'The players and results from round $id.',
  'content':
      content ??
      'Round $id included a **decisive** game.\n\n'
          '## The final round\n\nThe championship continues.',
  'image_url': imageUrl,
  'status': 'published',
  'published_at': DateTime.utc(
    2026,
    10,
    1,
  ).add(Duration(hours: hour ?? 100 - id)).toIso8601String(),
  'created_at': DateTime.utc(2026, 10, 1).toIso8601String(),
  if (partner) ...{
    'source_id': 'rookreview',
    'url': 'https://rookreview.com/news/story-$id',
  },
};

class _Rows {
  _Rows(this.rows);
  List<Map<String, dynamic>> rows;
  final List<int> offsets = [];
  bool fail = false;

  Future<List<Map<String, dynamic>>> fetch(int offset, int limit) async {
    offsets.add(offset);
    if (fail) throw StateError('offline');
    return rows.sublist(
      math.min(offset, rows.length),
      math.min(offset + limit, rows.length),
    );
  }
}

NewsCatalogRepository _catalog(
  _Rows own,
  _Rows partners, {
  int pageSize = 12,
}) => NewsCatalogRepository(
  fetchOwn: own.fetch,
  fetchPartners: partners.fetch,
  pageSize: pageSize,
);

void main() {
  group('news catalog', () {
    test(
      'pages merge both publishers globally, including equal dates and ids',
      () async {
        final own = _Rows([for (var i = 1; i <= 9; i++) _row(i)]);
        final partners = _Rows([
          for (var i = 1; i <= 7; i++) _row(i, hour: 94 - i, partner: true),
        ]);
        final catalog = _catalog(own, partners, pageSize: 3);
        final all = <FeedNews>[];
        for (var i = 0; i < 10; i++) {
          final page = await catalog.loadNext();
          all.addAll(page.items);
          if (!page.hasMore) break;
        }
        final expected = mergeFeedNews(
          own.rows.map((row) => normalizeNewsRow(row)!).toList(),
          partners.rows.map((row) => normalizePartnerNewsRow(row)!).toList(),
        );
        expect(all.map((item) => item.key), expected.map((item) => item.key));
        expect(all.map((item) => item.key).toSet(), hasLength(16));
        expect((await catalog.loadNext()).items, isEmpty);
        expect((await catalog.loadNext()).hasMore, isFalse);
      },
    );

    test(
      'failed pages retry from the same cursor without losing buffered articles',
      () async {
        final own = _Rows([for (var i = 1; i <= 5; i++) _row(i)]);
        final partners = _Rows([_row(1, hour: 10, partner: true)]);
        final catalog = _catalog(own, partners, pageSize: 2);
        expect((await catalog.loadNext()).items.map((item) => item.key), [
          '1',
          '2',
        ]);
        own.fail = true;
        await expectLater(catalog.loadNext(), throwsStateError);
        own.fail = false;
        expect((await catalog.loadNext()).items.map((item) => item.key), [
          '3',
          '4',
        ]);
        expect((await catalog.loadNext()).items.map((item) => item.key), [
          '5',
          'rookreview:1',
        ]);
        expect(own.offsets.take(3), [0, 2, 2]);
        expect(partners.offsets, [0]);
      },
    );

    test(
      'invalid rows and a repeated row do not truncate browsing or duplicate cards',
      () async {
        final own = _Rows([
          {..._row(1), 'content': ''},
          {..._row(2), 'content': ''},
          _row(3),
          _row(3),
          _row(4),
        ]);
        final catalog = _catalog(own, _Rows([]), pageSize: 2);
        expect((await catalog.loadNext()).items.map((item) => item.id), [3, 4]);
        expect((await catalog.loadNext()).hasMore, isFalse);
      },
    );

    test('concurrent page requests share one read', () async {
      final own = _Rows([_row(1)]);
      final catalog = _catalog(own, _Rows([]));
      final first = catalog.loadNext();
      final second = catalog.loadNext();
      expect(identical(first, second), isTrue);
      await Future.wait([first, second]);
      expect(own.offsets, [0]);
    });
  });
}
