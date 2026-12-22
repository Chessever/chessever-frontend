import 'dart:convert';

import 'package:chessever2/screens/feed/news/news_content.dart';
import 'package:chessever2/screens/feed/news/news_group_repository.dart';
import 'package:chessever2/screens/feed/news/news_models.dart';
import 'package:chessever2/screens/feed/news/news_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _row(int count) => {
  'id': 7,
  'title': 'Original story',
  'content': 'Original body',
  'published_at': '2026-11-11T12:00:00Z',
  'group_article_count': count,
};

class _Cache implements NewsCacheStore {
  @override
  Future<NewsCacheEntry?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
}

void main() {
  test('group counts normalize, cache, and participate in equality', () {
    final grouped = normalizeNewsRow(_row(17))!;
    final single = normalizeNewsRow(_row(1))!;
    expect(grouped.groupArticleCount, 17);
    expect(FeedNews.fromJson(grouped.toJson()), grouped);
    expect(grouped, isNot(single));
    final legacy = grouped.toJson()..remove('groupArticleCount');
    expect(FeedNews.fromJson(legacy)!.groupArticleCount, 1);
    expect(normalizeNewsRow(_row(0))!.groupArticleCount, 1);
  });

  test('parent event reference normalizes, caches, and defaults to null', () {
    final grouped = normalizeNewsRow(
      _row(3)..['group_broadcast_id'] = 'parent',
    )!;
    expect(grouped.groupBroadcastId, 'parent');
    expect(FeedNews.fromJson(grouped.toJson()), grouped);
    final withoutParent = normalizeNewsRow(_row(3))!;
    expect(withoutParent.groupBroadcastId, isNull);
    expect(grouped, isNot(withoutParent));
    final legacy = grouped.toJson()..remove('groupBroadcastId');
    expect(FeedNews.fromJson(legacy)!.groupBroadcastId, isNull);
  });

  test('parent-reference-only changes invalidate the refresh stamps', () async {
    String? parent;
    var reads = 0;
    Map<String, dynamic> row() => _row(3)..['group_broadcast_id'] = parent;
    final repo = FeedNewsRepository(
      cache: _Cache(),
      fetchRows: (_) async {
        reads++;
        return [row()];
      },
      fetchStamps: (_) async => [row()..remove('content')],
    );
    expect((await repo.refresh())!.items.single.groupBroadcastId, isNull);
    await repo.refresh();
    expect(reads, 1);
    parent = 'parent';
    expect((await repo.refresh())!.items.single.groupBroadcastId, 'parent');
    expect(reads, 2);
  });

  test('count-only changes refresh bodies and cached model', () async {
    var count = 2;
    var fullReads = 0;
    final repo = FeedNewsRepository(
      cache: _Cache(),
      fetchRows: (_) async {
        fullReads++;
        return [_row(count)];
      },
      fetchStamps: (_) async => [_row(count)..remove('content')],
    );
    expect((await repo.refresh())!.items.single.groupArticleCount, 2);
    await repo.refresh();
    expect(fullReads, 1);
    count = 3;
    expect((await repo.refresh())!.items.single.groupArticleCount, 3);
    expect(fullReads, 2);
  });

  for (final parentId in <String?>[null, 'parent']) {
    test(
      'member queries use server scope and pagination: ${parentId ?? 'tour fallback'}',
      () async {
        final groupKey = parentId == null ? 'tour:abc' : 'group:$parentId';
        final requests = <Uri>[];
        final client = SupabaseClient(
          'https://example.supabase.co',
          'public-test-key',
          httpClient: MockClient((request) async {
            requests.add(request.url);
            if (request.url.queryParameters['select'] ==
                'group_day,group_key,group_broadcast_id') {
              return http.Response(
                jsonEncode([
                  {
                    'group_day': '2026-11-11',
                    'group_key': groupKey,
                    'group_broadcast_id': parentId,
                  },
                ]),
                200,
                request: request,
              );
            }
            return http.Response(
              jsonEncode([
                for (var i = 0; i < 21; i++)
                  {
                    'id': 100 - i,
                    'group_broadcast_id': parentId,
                    'title': 'Story $i',
                    'feed_published_at': '2026-11-11T12:00:00Z',
                  },
              ]),
              200,
              request: request,
            );
          }),
        );
        addTearDown(client.dispose);
        final repo = NewsGroupRepository(client: client);
        final page = await repo.load(7);
        expect(page.items, hasLength(20));
        expect(page.hasMore, isTrue);
        expect(page.items.first.id, 100);
        expect(page.groupBroadcastId, parentId);
        expect(page.items.first.groupBroadcastId, parentId);
        expect(requests.first.path, '/rest/v1/news_group_articles');
        expect(requests.first.queryParameters['source'], 'eq.news');
        expect(requests.first.queryParameters['id'], 'eq.7');
        final query = requests[1].queryParameters;
        expect(query['source'], 'eq.news');
        expect(query['group_day'], 'eq.2026-11-11');
        expect(query['group_key'], 'eq.$groupKey');
        expect(query.containsKey('tour_id'), isFalse);
        expect(query.containsKey('group_broadcast_id'), isFalse);
        expect(query['id'], 'neq.7');
        expect(
          query['select'],
          'id,title,feed_published_at,group_broadcast_id',
        );
        expect(
          query['order'],
          'feed_published_at.desc.nullslast,created_at.desc.nullslast,id.desc.nullslast',
        );
        expect(query['limit'], '21');
        await repo.load(7, offset: 20);
        expect(requests.last.queryParameters['offset'], '20');
      },
    );
  }

  test(
    'missing anchors and singleton groups have no siblings; errors propagate',
    () async {
      var mode = 'missing';
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test-key',
        httpClient: MockClient((request) async {
          if (mode == 'error') {
            return http.Response(
              '{"message":"offline"}',
              503,
              request: request,
            );
          }
          final anchor =
              request.url.queryParameters['select'] ==
              'group_day,group_key,group_broadcast_id';
          return http.Response(
            jsonEncode(
              anchor && mode == 'singleton'
                  ? [
                      {'group_day': '2026-11-11', 'group_key': 'article:7'},
                    ]
                  : [],
            ),
            200,
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = NewsGroupRepository(client: client);
      expect((await repo.load(7)).items, isEmpty);
      mode = 'singleton';
      expect((await repo.load(7)).hasMore, isFalse);
      mode = 'error';
      await expectLater(repo.load(7), throwsA(isA<PostgrestException>()));
    },
  );
}
