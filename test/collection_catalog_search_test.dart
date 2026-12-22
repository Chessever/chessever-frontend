import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'every tab carries the full combined query and its own offset',
    () async {
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              requests.add(r);
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: 200,
                  data: {
                    'status': 'success',
                    'data': {
                      'items': [],
                      'total': 0,
                      'limit': 40,
                      'offset': 40,
                    },
                  },
                ),
              );
            },
          ),
        );
      final repo = CollectionsRepository(
        GamebaseRepository(dio, apiKey: 'test'),
        accessToken: () => 'session',
      );
      const query = CollectionSearchQuery(
        text: '[White "Carlsen"]',
        eco: 'B20',
        minYear: 2023,
        maxYear: 2024,
        author: 'Judit Polgar',
        annotated: true,
        result: '1-0',
        sort: 'oldest',
      );
      expect(
        const CollectionSearchQuery(year: 2024).parameters,
        containsPair('year', 2024),
      );
      expect(query.withText('Tal').parameters['author'], 'Judit Polgar');
      expect(query.withText('Tal').parameters['minYear'], 2023);
      await repo.searchBooks(query, 40);
      await repo.searchOpenings(query, 40);
      await repo.searchAuthors(query, 40);
      await repo.fetchPublishedGames(search: query, offset: 40);
      for (final r in requests) {
        expect(r.queryParameters, containsPair('q', '[White "Carlsen"]'));
        for (final entry in query.parameters.entries) {
          expect(r.queryParameters, containsPair(entry.key, entry.value));
        }
        expect(r.queryParameters['offset'], 40);
      }
      expect(requests.last.headers['Authorization'], 'Bearer session');
      expect(
        requests.take(3).every((r) => !r.headers.containsKey('Authorization')),
        isTrue,
      );
      dio.close();
    },
  );
}
