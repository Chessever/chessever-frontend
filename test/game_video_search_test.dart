import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/youtube_video_search.dart';
import 'package:chessever2/screens/chessboard/video/game_video_submission_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _gamePgn = '''
[Event "World Championship"]
[White "Gukesh D"]
[Black "Sindarov, Javokhir"]
[Date "2026.11.28"]
[Round "4"]
[LibraryGameId "private-library-id"]

1. e4 {Reader's note} e5 1/2-1/2
''';

const _attached = YoutubeSearchVideo(
  id: 'abcdefghijk',
  url: 'https://youtu.be/abcdefghijk',
  title: 'Already submitted',
  channelTitle: 'Chess Channel',
);
const _result = YoutubeSearchVideo(
  id: 'bcdefghijkl',
  url: 'https://youtu.be/bcdefghijkl',
  title: 'Game 4 analysis',
  channelTitle: 'Chess Channel',
  language: 'en',
);
const _alternate = YoutubeSearchVideo(
  id: 'cdefghijklm',
  url: 'https://youtu.be/cdefghijklm',
  title: 'World Championship recap',
  channelTitle: 'Recap Channel',
);

class _SearchRepository extends GamebaseRepository {
  _SearchRepository(this.search) : super(Dio());

  final Future<YoutubeSearchAnswer> Function(String?) search;

  @override
  Future<YoutubeSearchAnswer> searchGameAnalysisVideos({
    String? query,
    required String pgn,
  }) {
    expect(pgn, _gamePgn);
    return search(query);
  }

  @override
  Future<List<Map<String, dynamic>>> getOwnGameAnalysisVideos(
    String gameId,
  ) async => [
    {'url': _attached.url, 'status': 'pending'},
  ];

  final submits = <Map<String, String?>>[];

  @override
  Future<({String id, String status, bool existing})> submitGameAnalysisVideo({
    required String gameId,
    required String pgn,
    required String url,
    required String authorName,
    String? language,
    String? submissionId,
  }) async {
    submits.add({
      'gameId': gameId,
      'url': url,
      'authorName': authorName,
      'language': language,
    });
    return (id: 'sub-${submits.length}', status: 'pending', existing: false);
  }
}

Widget _sheet(_SearchRepository repository) => ProviderScope(
  overrides: [
    gamebaseRepositoryProvider.overrideWithValue(repository),
    gameVideoSourcesProvider((
      gameId: 'g1',
      pgn: null,
    )).overrideWith((ref) async => []),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          return const GameVideoSubmissionSheet(
            gameId: 'g1',
            pgn: _gamePgn,
            videoSourcesPgn: null,
          );
        },
      ),
    ),
  ),
);

Finder _toggle(String label) => find.bySemanticsLabel(label);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() => GameVideoSubmissionSheet.youtubeSearchEnabled = true);
  tearDown(() => GameVideoSubmissionSheet.youtubeSearchEnabled = false);

  testWidgets('with search off, the sheet takes pasted links only', (
    tester,
  ) async {
    GameVideoSubmissionSheet.youtubeSearchEnabled = false;
    final searches = <String?>[];
    final repository = _SearchRepository((query) async {
      searches.add(query);
      return (query: '', items: <YoutubeSearchVideo>[]);
    });
    await tester.pumpWidget(_sheet(repository));
    await tester.pumpAndSettle();
    expect(
      find.text("Paste a YouTube video's link to add it to this game."),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Gukesh recap');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(searches, isEmpty);
    expect(find.text('That is not a YouTube video link.'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      'https://youtu.be/defghijklmn',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add this link'));
    await tester.pumpAndSettle();
    expect(repository.submits.single['url'], contains('defghijklmn'));
  });

  test('only the PGN search tags travel with the search request', () {
    expect(youtubeSearchPgnHeaders(_gamePgn), '''[Event "World Championship"]
[White "Gukesh D"]
[Black "Sindarov, Javokhir"]
[Date "2026.11.28"]
[Round "4"]''');
  });

  testWidgets('opens on the game search; the keyboard search key asks again', (
    tester,
  ) async {
    final searches = <String?>[];
    final repository = _SearchRepository((query) async {
      searches.add(query);
      return query == null
          ? (query: 'Gukesh vs Sindarov World Championship', items: [_result])
          : (query: query, items: [_alternate]);
    });
    await tester.pumpWidget(_sheet(repository));
    await tester.pumpAndSettle();

    expect(find.text('Add Analysis'), findsOneWidget);
    expect(find.text('Gukesh vs Sindarov World Championship'), findsOneWidget);
    expect(find.text(_result.title), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Sindarov recap');
    await tester.pump();
    // Typing alone spends no quota.
    expect(searches, [null]);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(searches, [null, 'Sindarov recap']);
    expect(find.text(_alternate.title), findsOneWidget);
    expect(find.text(_result.title), findsNothing);
  });

  testWidgets('one tap sends a result, credited to its channel', (
    tester,
  ) async {
    final repository = _SearchRepository(
      (_) async => (query: 'World Championship', items: [_attached, _result]),
    );
    await tester.pumpWidget(_sheet(repository));
    await tester.pumpAndSettle();

    // Already sent by the reader: shown as added, not sent again.
    expect(_toggle('${_attached.title} is added'), findsOneWidget);
    await tester.tap(find.text(_attached.title));
    await tester.pumpAndSettle();
    expect(repository.submits, isEmpty);

    await tester.tap(_toggle('Add ${_result.title}'));
    await tester.pumpAndSettle();
    expect(repository.submits, [
      {
        'gameId': 'g1',
        'url': _result.url,
        'authorName': _result.channelTitle,
        'language': 'en',
      },
    ]);
    expect(_toggle('${_result.title} is added'), findsOneWidget);
  });

  testWidgets('a pasted link is a row of its own, sent without a search', (
    tester,
  ) async {
    final searches = <String?>[];
    final repository = _SearchRepository((query) async {
      searches.add(query);
      return (query: 'World Championship', items: [_result]);
    });
    await tester.pumpWidget(_sheet(repository));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'https://www.youtube.com/watch?v=defghijklmn',
    );
    await tester.pumpAndSettle();
    expect(find.text('Add this link'), findsOneWidget);
    expect(find.text(_result.title), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(searches, [null]);

    await tester.tap(find.text('Add this link'));
    await tester.pumpAndSettle();
    expect(repository.submits.single['url'], contains('defghijklmn'));
  });

  testWidgets('a search failure says so and points to pasting a link', (
    tester,
  ) async {
    final repository = _SearchRepository((query) async {
      throw const CollectionsRequestException(
        'Search unavailable',
        code: 'video_search_unavailable',
        statusCode: 503,
      );
    });
    await tester.pumpWidget(_sheet(repository));
    await tester.pumpAndSettle();

    expect(
      find.text(
        "YouTube search isn't available right now. Paste a video's link instead.",
      ),
      findsOneWidget,
    );

    // New words are not a search yet: no "No videos found" before the
    // search key, and the error comes back once they are searched.
    await tester.enterText(find.byType(TextField), 'Gukesh recap');
    await tester.pump();
    expect(find.text('No videos found'), findsNothing);
    expect(
      find.text('Tap search on your keyboard to look for “Gukesh recap”.'),
      findsOneWidget,
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      find.text(
        "YouTube search isn't available right now. Paste a video's link instead.",
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
