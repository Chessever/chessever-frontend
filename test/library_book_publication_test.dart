import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever2/repository/library/library_book_publication.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryFolder _folder({
  bool subscribed = false,
  bool liked = false,
  String? parentId,
}) => LibraryFolder(
  id: 'folder-id',
  userId: 'owner',
  name: 'Sicilian studies',
  color: '#000000',
  icon: 'folder',
  orderIndex: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isSubscribed: subscribed,
  isLikedGames: liked,
  parentId: parentId,
);

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int responseStatus = 200;
  String status = 'draft';
  bool offline = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Failed host lookup',
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'status': 'success',
        'data': {
          'folderId': 'folder-id',
          'status': status,
          'book': {
            'id': 'book-id',
            'title': 'Sicilian studies',
            'gameCount': 12,
          },
        },
      }),
      responseStatus,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'the full author editing contract preserves every author and metadata field',
    () {
      final metadata = LibraryBookMetadata.fromJson(const {
        'title': 'Shared collection',
        'slug': 'shared-collection',
        'annotator': 'Coach',
        'publisher': 'ChessEver',
        'foreword': 'Introduction.',
        'authors': [
          {'name': 'Owner', 'credit': 'self', 'about': 'Owner bio.'},
          {
            'name': 'Writer',
            'credit': 'self',
            'userId': '11111111-1111-4111-8111-111111111111',
            'authProject': 'project',
            'about': 'Writer bio.',
          },
        ],
      });
      final body = metadata.toJson();
      expect(body['slug'], 'shared-collection');
      expect(body['annotator'], 'Coach');
      expect(body['foreword'], 'Introduction.');
      expect((body['authors'] as List)[1], {
        'name': 'Writer',
        'credit': 'self',
        'userId': '11111111-1111-4111-8111-111111111111',
        'authProject': 'project',
        'about': 'Writer bio.',
      });
      expect(metadata.author, 'Owner');
      expect(metadata.authorAbout, 'Owner bio.');
    },
  );
  test('each coauthor photo reaches its saved author index', () async {
    final adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final publisher = GamebaseLibraryBookPublisher(
      dio: dio,
      baseUrl: 'https://example.test/proxy/',
      accessToken: () => 'session',
    );
    await publisher.uploadAuthorPhoto(_folder(), Uint8List(4), index: 2);
    await publisher.removeAuthorPhoto(_folder(), index: 2);
    expect(
      adapter.requests.map((request) => request.queryParameters['index']),
      [2, 2],
    );
    dio.close();
  });

  test(
    'native publishing reuses the authenticated Gamebase transport',
    () async {
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final repo = GamebaseRepository(
        dio,
        baseUrl: 'https://service.chessever.com',
        apiKey: 'existing-app-key',
      );
      final publisher = GamebaseLibraryBookPublisher(
        dio: dio,
        baseUrl: 'https://service.chessever.com',
        production: true,
        accessToken: () => 'current-user-session',
        apiRequest: repo.requestLibraryBookPublication,
      );
      await publisher.load(_folder());
      await publisher.save(
        _folder(),
        const LibraryBookMetadata(title: 'Study'),
      );
      await publisher.unpublishTree(_folder());
      expect(adapter.requests.map((r) => r.method), ['GET', 'PUT', 'DELETE']);
      for (final request in adapter.requests) {
        expect(request.uri.host, 'service.chessever.com');
        expect(request.headers['X-API-Key'], 'existing-app-key');
        expect(request.headers['Authorization'], 'Bearer current-user-session');
        expect(request.followRedirects, isFalse);
        expect(request.receiveTimeout, const Duration(minutes: 5));
      }
      expect(adapter.requests[1].data.containsKey('publish'), isFalse);
      expect(
        adapter.requests.last.queryParameters['includeDescendants'],
        isTrue,
      );
      dio.close();
    },
  );

  test(
    'publication includes nested folders but excludes subscriptions and Likes',
    () {
      expect(libraryFolderCanPublish(_folder(parentId: 'parent')), isTrue);
      expect(libraryFolderCanPublish(_folder(subscribed: true)), isFalse);
      expect(libraryFolderCanPublish(_folder(liked: true)), isFalse);
    },
  );

  test('unpublished state falls back to private folder title', () {
    final publication = LibraryBookPublication.fromJson({
      'status': 'unpublished',
      'book': null,
    }, fallbackTitle: 'Private study');
    expect(publication.isPublished, isFalse);
    expect(publication.metadata.title, 'Private study');
    expect(
      () => LibraryBookPublication.fromJson({
        'status': 'unexpected',
      }, fallbackTitle: ''),
      throwsFormatException,
    );
  });

  test(
    'draft edits do not publish and empty optional metadata clears fields',
    () async {
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final publisher = GamebaseLibraryBookPublisher(
        dio: dio,
        baseUrl: 'https://example.test/proxy/',
        accessToken: () => 'user-session',
      );
      await publisher.save(
        _folder(),
        const LibraryBookMetadata(title: '  Sicilian studies  '),
      );
      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        'https://example.test/proxy/api/library/folders/folder-id/book',
      );
      expect(request.method, 'PUT');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Authorization'], 'Bearer user-session');
      expect(request.headers.containsKey('X-API-Key'), isFalse);
      expect(request.data['title'], 'Sicilian studies');
      expect(request.data['author'], isNull);
      expect(request.data.containsKey('publish'), isFalse);
      expect(request.data.containsKey('refreshGames'), isFalse);
      dio.close();
    },
  );

  test(
    'publish, refresh and withdraw are separate explicit operations',
    () async {
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final publisher = GamebaseLibraryBookPublisher(
        dio: dio,
        baseUrl: 'https://example.test',
        accessToken: () => 'session',
      );
      await publisher.save(
        _folder(),
        const LibraryBookMetadata(title: 'Study'),
        publish: true,
        refreshGames: true,
      );
      expect(adapter.requests.last.data['publish'], isTrue);
      expect(adapter.requests.last.data['refreshGames'], isTrue);
      await publisher.unpublish(_folder());
      expect(adapter.requests.last.method, 'DELETE');
      dio.close();
    },
  );

  test('folder deletion withdraws the entire subtree first', () async {
    final adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final publisher = GamebaseLibraryBookPublisher(
      dio: dio,
      baseUrl: 'https://example.test',
      accessToken: () => 'session',
    );
    var deleted = false;
    await deleteLibraryFolderWithPublications(
      folder: _folder(),
      publisher: publisher,
      deleteFolder: (_) async {
        expect(adapter.requests.single.method, 'DELETE');
        expect(
          adapter.requests.single.queryParameters['includeDescendants'],
          true,
        );
        deleted = true;
      },
    );
    expect(deleted, isTrue);
    dio.close();
  });

  test(
    'invalid configured target blocks deletion without sending a session',
    () async {
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      var deleted = false;
      final publisher = GamebaseLibraryBookPublisher(
        dio: dio,
        baseUrl: 'https://service.chessever.com',
        accessToken: () => 'session',
      );
      expect(publisher.isConfigured, isTrue);
      await expectLater(
        deleteLibraryFolderWithPublications(
          folder: _folder(),
          publisher: publisher,
          deleteFolder: (_) async {
            deleted = true;
          },
        ),
        throwsA(isA<LibraryBookPublicationException>()),
      );
      expect(deleted, isFalse);
      expect(adapter.requests, isEmpty);
      dio.close();
    },
  );

  test('a database that stays is not explained as a book', () async {
    Future<String> said(_Adapter adapter) async {
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      try {
        await deleteLibraryFolderWithPublications(
          folder: _folder(),
          publisher: GamebaseLibraryBookPublisher(
            dio: dio,
            baseUrl: 'https://example.test',
            accessToken: () => 'session',
          ),
          deleteFolder: (_) async => fail('still there'),
        );
      } on LibraryBookPublicationException catch (e) {
        return e.message;
      }
      return '';
    }

    // No internet, then a server that does not answer as it should.
    expect(
      await said(_Adapter()..offline = true),
      startsWith('No internet connection'),
    );
    expect(
      await said(_Adapter()..responseStatus = 503),
      allOf(contains('delete'), isNot(contains('ook'))),
    );
  });

  test(
    'failed subtree withdrawal blocks deletion; unconfigured retains legacy deletion',
    () async {
      final adapter = _Adapter()..responseStatus = 503;
      final dio = Dio()..httpClientAdapter = adapter;
      var deletions = 0;
      await expectLater(
        deleteLibraryFolderWithPublications(
          folder: _folder(),
          publisher: GamebaseLibraryBookPublisher(
            dio: dio,
            baseUrl: 'https://example.test',
            accessToken: () => 'session',
          ),
          deleteFolder: (_) async {
            deletions++;
          },
        ),
        throwsA(isA<LibraryBookPublicationException>()),
      );
      expect(deletions, 0);
      await deleteLibraryFolderWithPublications(
        folder: _folder(),
        publisher: GamebaseLibraryBookPublisher(
          dio: dio,
          baseUrl: null,
          accessToken: () => null,
        ),
        deleteFolder: (_) async {
          deletions++;
        },
      );
      expect(deletions, 1);
      await expectLater(
        deleteLibraryFolderWithPublications(
          folder: _folder(),
          publisher: GamebaseLibraryBookPublisher(
            dio: dio,
            baseUrl: null,
            accessToken: () => null,
          ),
          requirePublicationCheck: true,
          deleteFolder: (_) async {
            deletions++;
          },
        ),
        throwsA(isA<LibraryBookPublicationException>()),
      );
      expect(
        deletions,
        1,
        reason:
            'The test rollout must check books published from other clients.',
      );
      expect(adapter.requests, hasLength(1));
      dio.close();
    },
  );

  test(
    'missing configuration or sign-in fails without a network request',
    () async {
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      for (final publisher in [
        GamebaseLibraryBookPublisher(
          dio: dio,
          baseUrl: null,
          accessToken: () => 'session',
        ),
        GamebaseLibraryBookPublisher(
          dio: dio,
          baseUrl: 'https://example.test',
          accessToken: () => null,
        ),
      ]) {
        await expectLater(
          publisher.load(_folder()),
          throwsA(isA<LibraryBookPublicationException>()),
        );
      }
      expect(adapter.requests, isEmpty);
      dio.close();
    },
  );

  test(
    'busy publication is a recoverable error and never claims success',
    () async {
      final adapter = _Adapter()..responseStatus = 409;
      final dio = Dio()..httpClientAdapter = adapter;
      final publisher = GamebaseLibraryBookPublisher(
        dio: dio,
        baseUrl: 'https://example.test',
        accessToken: () => 'session',
      );
      await expectLater(
        publisher.save(
          _folder(),
          const LibraryBookMetadata(title: 'Study'),
          publish: true,
        ),
        throwsA(
          isA<LibraryBookPublicationException>().having(
            (error) => error.message,
            'message',
            contains('already being processed'),
          ),
        ),
      );
      dio.close();
    },
  );
}
