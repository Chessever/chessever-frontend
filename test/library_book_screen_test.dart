import 'package:dio/dio.dart';
import 'package:chessever2/repository/library/library_book_publication.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:typed_data';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('editor metadata only carries the credit it knows', () {
    final legacy = LibraryBookMetadata.fromJson({'title': 'A'});
    expect(legacy.authorCredit, isNull);
    expect(legacy.toJson().containsKey('authorCredit'), isFalse);
    final credited = LibraryBookMetadata.fromJson({
      'title': 'A',
      'authorCredit': 'other',
      'authorPhotoUrl': 'https://media.example.invalid/a.webp',
    });
    expect(credited.authorCredit, LibraryAuthorCredit.other);
    expect(credited.authorPhotoUrl, 'https://media.example.invalid/a.webp');
    // The photo is set by its upload, never sent with the details.
    expect(credited.toJson().containsKey('authorPhotoUrl'), isFalse);
    expect(
      LibraryAuthorSuggestion.fromJson({
        'id': 'credit:1',
        'name': ' Magnus Carlsen ',
        'bookCount': 2,
        'avatarUrl': 'http://insecure.invalid/a.png',
      })!.avatarUrl,
      isNull,
    );
    expect(LibraryAuthorSuggestion.fromJson({'name': ' '}), isNull);
  });

  group('publisher service', () {
    final folder = LibraryFolder(
      id: 'folder',
      userId: 'owner',
      name: 'My study',
      color: '#000000',
      icon: 'folder',
      orderIndex: 0,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    GamebaseLibraryBookPublisher failing(int status, [Object? data]) =>
        GamebaseLibraryBookPublisher(
          dio: Dio(),
          production: true,
          baseUrl: 'https://service.chessever.com',
          accessToken: () => 'token',
          apiRequest:
              ({
                required folderId,
                required method,
                required bearer,
                body,
                query,
                required resource,
              }) async => throw DioException(
                requestOptions: RequestOptions(path: '/x'),
                response: Response(
                  requestOptions: RequestOptions(path: '/x'),
                  statusCode: status,
                  data: data,
                ),
              ),
        );

    test('an older server refusing a someone-else credit says so', () async {
      final publisher = failing(400, {
        'status': 'error',
        'error': {'message': 'Check the book details and try again.'},
      });
      await expectLater(
        publisher.save(
          folder,
          const LibraryBookMetadata(
            title: 'A',
            author: 'Garry Kasparov',
            authorCredit: LibraryAuthorCredit.other,
          ),
        ),
        throwsA(
          isA<LibraryBookPublicationException>().having(
            (e) => e.message,
            'message',
            startsWith('Crediting someone else is not available here yet'),
          ),
        ),
      );
    });

    test('author photo refusals keep their reason', () async {
      await expectLater(
        failing(422, {
          'status': 'error',
          'error': {'code': 'author_photo_aspect'},
        }).uploadAuthorPhoto(folder, Uint8List(4)),
        throwsA(
          isA<LibraryBookPublicationException>().having(
            (e) => e.message,
            'message',
            'The author photo must be a square.',
          ),
        ),
      );
      await expectLater(
        failing(404).uploadAuthorPhoto(folder, Uint8List(4)),
        throwsA(
          isA<LibraryBookPublicationException>().having(
            (e) => e.message,
            'message',
            'Author photo uploads are not available here yet.',
          ),
        ),
      );
    });

    test('suggestions fail quietly and skip one-letter names', () async {
      var asked = 0;
      final publisher = GamebaseLibraryBookPublisher(
        dio: Dio(),
        production: true,
        baseUrl: 'https://service.chessever.com',
        accessToken: () => 'token',
        suggestionRequest:
            ({required name, required limit, required bearer}) async {
              asked++;
              throw StateError('offline');
            },
      );
      expect(await publisher.suggestAuthors('M'), isEmpty);
      expect(asked, 0);
      expect(await publisher.suggestAuthors('Magnus'), isEmpty);
      expect(asked, 1);
    });
  });
}
