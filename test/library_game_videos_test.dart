// A collection save names only the videos its author changed. The server keeps
// a game that is left out and removes one sent as null.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever2/repository/library/library_book_publication.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/screens/library/cover_cropper.dart';
import 'package:chessever2/screens/library/library_book_screen.dart';
import 'package:chessever2/screens/library/library_game_videos.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _a = 'https://youtu.be/aaaaaaaaaaa';
const _b = 'https://youtu.be/bbbbbbbbbbb';
const _new = 'https://youtu.be/ccccccccccc';
final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);
const _draftKey = 'library_book.draft.folder';

class _Games implements LibraryRepository {
  @override
  Future<List<({String id, String title})>> getPublicationGameLabels(
    String folderId,
  ) async => [
    (id: 'a', title: 'Game A'),
    (id: 'b', title: 'Game B'),
    (id: 'c', title: 'Game C'),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Publisher implements LibraryBookPublisher {
  Map<String, String> videos = {'a': _a, 'b': _b};
  Map<String, String> languages = {'a': 'en', 'b': 'tr'};
  final bodies = <Map<String, dynamic>>[];
  bool fail = false;

  /// The save is taken, and its answer never arrives.
  bool loseAnswer = false;

  /// Holds a cover upload open.
  Future<void>? coverWaitsOn;
  @override
  Future<LibraryBookPublication> uploadCover(
    LibraryFolder folder,
    Uint8List image,
  ) async {
    await coverWaitsOn;
    return _publication;
  }

  LibraryBookPublication get _publication => LibraryBookPublication(
    status: 'draft',
    bookId: 'book',
    metadata: LibraryBookMetadata.fromJson({
      'title': 'My study',
      'author': 'Owner',
      'about': 'A chess study',
      'gameVideos': videos,
      'gameVideoLanguages': languages,
    }),
  );

  @override
  bool get isConfigured => true;
  @override
  Future<LibraryBookPublication> load(LibraryFolder folder) async =>
      _publication;

  /// Merges as the server does.
  @override
  Future<LibraryBookPublication> save(
    LibraryFolder folder,
    LibraryBookMetadata metadata, {
    bool publish = false,
    bool refreshGames = false,
  }) async {
    final body = jsonDecode(jsonEncode(metadata.toJson())) as Map;
    bodies.add(Map<String, dynamic>.from(body));
    if (fail) throw const LibraryBookPublicationException('Offline.');
    for (final (key, stored) in [
      ('gameVideos', videos),
      ('gameVideoLanguages', languages),
    ]) {
      for (final MapEntry(key: game, :value)
          in ((body[key] as Map?) ?? const {}).entries) {
        value == null ? stored.remove(game) : stored['$game'] = '$value';
        if (key == 'gameVideos' && value == null) languages.remove(game);
      }
    }
    if (loseAnswer) throw const LibraryBookPublicationException('Offline.');
    return _publication;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Publisher publisher;
  setUp(() {
    publisher = _Publisher();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(600, 8000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryBookPublisherProvider.overrideWithValue(publisher),
          libraryRepositoryProvider.overrideWithValue(_Games()),
          libraryAuthorProfilePhotoProvider.overrideWithValue(null),
          collectionCoverPickerProvider.overrideWithValue(
            (_) async => _onePixelPng,
          ),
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

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> showGames(WidgetTester tester) =>
      tap(tester, find.text('Game videos (optional)'));

  /// Opens [title]'s fields, sets its address, and closes them again.
  Future<void> setVideo(WidgetTester tester, String title, String url) async {
    await tap(tester, find.textContaining(title));
    final field = find.widgetWithText(
      TextFormField,
      'YouTube video URL (optional)',
    );
    await tester.enterText(field, url);
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining(title));
  }

  Future<Map<String, dynamic>> save(WidgetTester tester) async {
    await tap(tester, find.text('Submit'));
    // The saved message.
    await tester.pumpAndSettle(const Duration(seconds: 5));
    return publisher.bodies.last;
  }

  testWidgets('removing one of two videos sends that removal alone', (
    tester,
  ) async {
    await open(tester);
    await showGames(tester);
    await setVideo(tester, 'Game A', '');
    final body = await save(tester);
    expect(body['gameVideos'], {'a': null});
    expect(body.containsKey('gameVideoLanguages'), isFalse);
    expect(publisher.videos, {'b': _b});
    expect(find.text('Game A'), findsOneWidget);
    expect(find.text('Game B · Video attached'), findsOneWidget);
  });

  testWidgets('a save that touched no video leaves both lists out', (
    tester,
  ) async {
    await open(tester);
    await showGames(tester);
    await tap(tester, find.textContaining('Game A'));
    await tester.enterText(find.byType(TextFormField).first, 'New title');
    final body = await save(tester);
    expect(body['title'], 'New title');
    expect(body.containsKey('gameVideos'), isFalse);
    expect(body.containsKey('gameVideoLanguages'), isFalse);
  });

  testWidgets('an added and a replaced video send their addresses', (
    tester,
  ) async {
    await open(tester);
    await showGames(tester);
    await setVideo(tester, 'Game C', _new);
    await setVideo(tester, 'Game A', _new);
    final sent = (await save(tester))['gameVideos'] as Map;
    expect(sent.keys, unorderedEquals(['a', 'c']));
    expect(sent.values, everyElement(contains('ccccccccccc')));
    expect(publisher.videos['b'], _b);
  });

  testWidgets('a video added then removed in one session', (tester) async {
    await open(tester);
    await showGames(tester);
    // Before any save there is nothing to say.
    await setVideo(tester, 'Game C', _new);
    await setVideo(tester, 'Game C', '');
    expect((await save(tester)).containsKey('gameVideos'), isFalse);
    // Saved in between, the removal has to be sent.
    await setVideo(tester, 'Game C', _new);
    await save(tester);
    expect(publisher.videos.keys, contains('c'));
    await setVideo(tester, 'Game C', '');
    expect((await save(tester))['gameVideos'], {'c': null});
    expect(publisher.videos.keys, ['a', 'b']);
  });

  testWidgets('a removal after a save that failed is still sent', (
    tester,
  ) async {
    await open(tester);
    await showGames(tester);
    await setVideo(tester, 'Game C', _new);
    // The server may have taken it before the answer was lost.
    publisher.fail = true;
    await save(tester);
    publisher.fail = false;
    await setVideo(tester, 'Game C', '');
    expect((await save(tester))['gameVideos'], {'c': null});
  });

  testWidgets('a removed video takes its language from the form too', (
    tester,
  ) async {
    await open(tester);
    await showGames(tester);
    await setVideo(tester, 'Game A', '');
    await save(tester);
    await tap(tester, find.textContaining('Game A'));
    expect(find.text('en'), findsNothing);
  });

  testWidgets('a new address after a removal of unknown outcome brings the '
      'language shown', (tester) async {
    await open(tester);
    await showGames(tester);
    await setVideo(tester, 'Game A', '');
    publisher.loseAnswer = true;
    await save(tester);
    expect(publisher.languages, {'b': 'tr'});
    publisher.loseAnswer = false;
    await setVideo(tester, 'Game A', _new);
    expect((await save(tester))['gameVideoLanguages'], {'a': 'en'});
    expect(publisher.languages, {'a': 'en', 'b': 'tr'});
  });

  testWidgets('a language without a video is not sent', (tester) async {
    await open(tester);
    await showGames(tester);
    await tap(tester, find.textContaining('Game C'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Spoken language (optional)'),
      'de',
    );
    await tester.pumpAndSettle();
    expect((await save(tester)).containsKey('gameVideoLanguages'), isFalse);
  });

  testWidgets('videos cannot be edited while a cover is saved', (tester) async {
    await open(tester);
    await showGames(tester);
    final cover = Completer<void>();
    publisher.coverWaitsOn = cover.future;
    bool editable() => tester
        .widget<LibraryGameVideos>(find.byType(LibraryGameVideos))
        .enabled;
    expect(editable(), isTrue);
    final button = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          const [
            'Saving cover…',
            'Replace photo',
            'Choose from gallery',
          ].contains(w.data),
    );
    await tester.ensureVisible(button.first);
    await tester.pumpAndSettle();
    await tester.tap(button.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(editable(), isFalse);
    cover.complete();
    await tester.pumpAndSettle();
    expect(editable(), isTrue);
  });

  group('a draft from the last visit', () {
    Future<Map<String, dynamic>> resume(
      WidgetTester tester,
      Map<String, Object?> draft,
    ) async {
      SharedPreferences.setMockInitialValues({
        _draftKey: jsonEncode({'title': 'Draft title', ...draft}),
      });
      await open(tester);
      await tap(tester, find.text('Continue'));
      return save(tester);
    }

    testWidgets('keeps a removal', (tester) async {
      final body = await resume(tester, {
        'gameVideoChanges': {'a': null},
      });
      expect(body['gameVideos'], {'a': null});
    });

    testWidgets('of an older build adds, and undoes nothing done since', (
      tester,
    ) async {
      final body = await resume(tester, {
        // 'a' was replaced and 'b' attached after this list was kept.
        'gameVideos': {'a': 'https://youtu.be/ddddddddddd', 'c': _new},
        'gameVideoLanguages': {'a': 'en'},
      });
      expect(body['title'], 'Draft title');
      expect(body['gameVideos'], {'c': _new});
      expect(body.containsKey('gameVideoLanguages'), isFalse);
    });
  });

  test('a changed language is sent alone, and a cleared one as null', () {
    final list = LibraryGameEdits({'a': 'en', 'b': 'tr'})
      ..set('a', 'de')
      ..set('b', '');
    expect(list.changes, {'a': 'de', 'b': null});
    expect(list.current, {'a': 'de'});
    list
      ..set('a', 'en')
      ..set('b', 'tr');
    expect(list.changes, isEmpty);
  });
}
