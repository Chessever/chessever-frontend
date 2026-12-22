import 'dart:async';

import 'package:dio/dio.dart';
import 'package:chessever2/repository/library/library_book_publication.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/screens/library/library_book_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chessever2/screens/library/cover_cropper.dart';
import 'dart:typed_data';

Uint8List? pickedCover;
Uint8List? pickedAuthorPhoto;

class _Publisher implements LibraryBookPublisher {
  @override
  bool get isConfigured => true;
  @override
  Future<void> unpublishTree(LibraryFolder folder) async {}
  LibraryBookPublication publication = const LibraryBookPublication(
    status: 'unpublished',
    metadata: LibraryBookMetadata(
      title: 'My study',
      author: 'Owner',
      about: 'A chess study',
    ),
  );
  final saves =
      <({LibraryBookMetadata metadata, bool publish, bool refreshGames})>[];
  bool fail = false;
  int withdrawals = 0;
  @override
  Future<LibraryBookPublication> load(LibraryFolder folder) async =>
      publication;
  @override
  Future<LibraryBookPublication> save(
    LibraryFolder folder,
    LibraryBookMetadata metadata, {
    bool publish = false,
    bool refreshGames = false,
  }) async {
    saves.add((
      metadata: metadata,
      publish: publish,
      refreshGames: refreshGames,
    ));
    if (fail) {
      throw const LibraryBookPublicationException(
        'Offline. Retry when connected.',
      );
    }
    return publication = LibraryBookPublication(
      status: 'draft',
      metadata: metadata,
      bookId: 'book-1',
      gameCount: 2,
    );
  }

  final covers = <Uint8List>[];
  int coverRemovals = 0;
  @override
  Future<LibraryBookPublication> uploadCover(
    LibraryFolder folder,
    Uint8List image,
  ) async {
    covers.add(image);
    return publication = LibraryBookPublication(
      status: 'draft',
      bookId: publication.bookId,
      metadata: LibraryBookMetadata(
        title: publication.metadata.title,
        author: publication.metadata.author,
        about: publication.metadata.about,
        coverUrl: 'https://media.example.invalid/cover.webp',
      ),
    );
  }

  @override
  Future<LibraryBookPublication> removeCover(LibraryFolder folder) async {
    coverRemovals++;
    return publication = LibraryBookPublication(
      status: 'draft',
      bookId: publication.bookId,
      metadata: LibraryBookMetadata(
        title: publication.metadata.title,
        author: publication.metadata.author,
        about: publication.metadata.about,
      ),
    );
  }

  final authorPhotos = <Uint8List>[];
  final authorPhotoIndexes = <int>[];
  int authorPhotoRemovals = 0;
  final suggestionQueries = <String>[];

  /// Answers name suggestions; a test may hold one back with a completer.
  Future<List<LibraryAuthorSuggestion>> Function(String name) suggest =
      (_) async => const [];

  LibraryBookPublication _withAuthorPhoto(String url) => LibraryBookPublication(
    status: 'draft',
    bookId: publication.bookId,
    metadata: LibraryBookMetadata(
      title: publication.metadata.title,
      author: publication.metadata.author,
      about: publication.metadata.about,
      coverUrl: publication.metadata.coverUrl,
      authorCredit: LibraryAuthorCredit.other,
      authorPhotoUrl: url,
    ),
  );

  @override
  Future<LibraryBookPublication> uploadAuthorPhoto(
    LibraryFolder folder,
    Uint8List image, {
    int index = 0,
  }) async {
    authorPhotos.add(image);
    authorPhotoIndexes.add(index);
    if (index > 0) {
      return _withCoAuthorPhoto(index, 'https://example.test/coauthor.webp');
    }
    return publication = _withAuthorPhoto(
      'https://media.example.invalid/author.webp',
    );
  }

  @override
  Future<LibraryBookPublication> removeAuthorPhoto(
    LibraryFolder folder, {
    int index = 0,
  }) async {
    authorPhotoRemovals++;
    authorPhotoIndexes.add(index);
    if (index > 0) return _withCoAuthorPhoto(index, '');
    return publication = _withAuthorPhoto('');
  }

  LibraryBookPublication _withCoAuthorPhoto(int index, String photoUrl) {
    final authors = [...publication.metadata.coAuthors];
    final author = authors[index - 1];
    authors[index - 1] = LibraryBookAuthor(
      name: author.name,
      about: author.about,
      credit: LibraryAuthorCredit.other,
      photoUrl: photoUrl,
    );
    return publication = LibraryBookPublication(
      status: 'draft',
      bookId: publication.bookId,
      metadata: publication.metadata.copyWith(coAuthors: authors),
    );
  }

  @override
  Future<List<LibraryAuthorSuggestion>> suggestAuthors(String name) {
    suggestionQueries.add(name);
    return suggest(name);
  }

  @override
  Future<LibraryBookPublication> unpublish(LibraryFolder folder) async {
    withdrawals++;
    return publication = LibraryBookPublication(
      status: 'archived',
      metadata: publication.metadata,
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Publisher publisher, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryBookPublisherProvider.overrideWithValue(publisher),
        collectionCoverPickerProvider.overrideWithValue(
          (_) async => pickedCover,
        ),
        authorPhotoPickerProvider.overrideWithValue(
          (_) async => pickedAuthorPhoto,
        ),
        libraryAuthorProfilePhotoProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return LibraryBookScreen(
              folder: LibraryFolder(
                id: 'folder',
                userId: 'owner',
                name: 'My study',
                color: '#000000',
                icon: 'folder',
                orderIndex: 0,
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  // A focused field's caret scrolls itself back into view a frame later,
  // which would pull the target off-screen after it was scrolled to.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final list = find
      .descendant(
        of: find.byType(SingleChildScrollView).first,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;
  await tester.scrollUntilVisible(find.text(text), 300, scrollable: list);
  await Scrollable.ensureVisible(
    tester.element(find.text(text).last),
    alignment: 0.5,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);

  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('publish failure keeps entered metadata and retry publishes it', (
    tester,
  ) async {
    final publisher = _Publisher()..fail = true;
    await _pump(tester, publisher);
    await tester.enterText(
      find.byType(TextFormField).first,
      'My Sicilian study',
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'Submit');
    expect(find.text('Offline. Retry when connected.'), findsOneWidget);
    expect(publisher.saves.single.metadata.title, 'My Sicilian study');
    publisher.fail = false;
    await _tap(tester, 'Submit');
    expect(publisher.saves.last.publish, isTrue);
    expect(publisher.saves.last.refreshGames, isTrue);
    expect(publisher.publication.metadata.title, 'My Sicilian study');
    expect(publisher.publication.isPublished, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsubmitted edits are offered back on the next visit', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'library_book.draft.folder':
          '{"title":"Half-done study","author":"Owner","about":"A chess study"}',
    });
    final publisher = _Publisher();
    await _pump(tester, publisher);
    await tester.pumpAndSettle();
    expect(find.text('Continue where you left off?'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Half-done study',
    );
    await _tap(tester, 'Submit');
    expect(publisher.saves.single.metadata.title, 'Half-done study');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('library_book.draft.folder'), isNull);
  });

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
