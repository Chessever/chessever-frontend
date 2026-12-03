import 'dart:async';

import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/youtube_video_search.dart';
import 'package:chessever2/screens/chessboard/video/game_video_search.dart';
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
  ) async => [];
}

Widget _searchScreen(
  _SearchRepository repository, {
  required ValueChanged<YoutubeSearchVideo> onPick,
  required VoidCallback onPaste,
}) => ProviderScope(
  overrides: [gamebaseRepositoryProvider.overrideWithValue(repository)],
  child: MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: GameVideoSearch(
          pgn: _gamePgn,
          selectedId: null,
          attachedIds: {_attached.id},
          onPick: onPick,
          onPaste: onPaste,
        ),
      ),
    ),
  ),
);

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

  test('only the PGN search tags travel with the search request', () {
    expect(youtubeSearchPgnHeaders(_gamePgn), '''[Event "World Championship"]
[White "Gukesh D"]
[Black "Sindarov, Javokhir"]
[Date "2026.11.28"]
[Round "4"]''');
  });

  testWidgets('an edited query wins over suggestions and hides attachments', (
    tester,
  ) async {
    final suggested = Completer<YoutubeSearchAnswer>();
    final edited = Completer<YoutubeSearchAnswer>();
    final searches = <String?>[];
    YoutubeSearchVideo? picked;
    final repository = _SearchRepository((query) {
      searches.add(query);
      return query == null ? suggested.future : edited.future;
    });
    await tester.pumpWidget(
      _searchScreen(
        repository,
        onPick: (video) => picked = video,
        onPaste: () {},
      ),
    );

    await tester.enterText(find.byType(TextField), 'Gukesh Sindarov recap');
    await tester.pump();
    await tester.tap(find.byTooltip('Search YouTube'));
    edited.complete((
      query: 'Gukesh Sindarov recap',
      items: [_attached, _result],
    ));
    await tester.pumpAndSettle();
    suggested.complete((
      query: 'World Championship',
      items: <YoutubeSearchVideo>[],
    ));
    await tester.pumpAndSettle();

    expect(searches, [null, 'Gukesh Sindarov recap']);
    expect(find.text('Gukesh Sindarov recap'), findsOneWidget);
    expect(find.text(_attached.title), findsNothing);
    await tester.tap(find.text(_result.title));
    expect(picked, _result);
  });

  testWidgets('a search failure leaves the link action available', (
    tester,
  ) async {
    var pasteTapped = false;
    final repository = _SearchRepository((query) async {
      throw const CollectionsRequestException(
        'Search unavailable',
        code: 'video_search_unavailable',
        statusCode: 503,
      );
    });
    await tester.pumpWidget(
      _searchScreen(
        repository,
        onPick: (_) {},
        onPaste: () => pasteTapped = true,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('YouTube search is unavailable right now.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Use a link'));
    expect(pasteTapped, isTrue);
  });

  testWidgets('picking fills video details and a new link clears auto credit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 580));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _SearchRepository(
      (_) async => (query: 'World Championship', items: [_result, _alternate]),
    );
    await tester.pumpWidget(
      ProviderScope(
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
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(_result.title));
    await tester.pumpAndSettle();
    expect(find.text(_result.url), findsOneWidget);
    expect(find.text(_result.language!), findsOneWidget);
    expect(find.text(_result.channelTitle), findsNWidgets(2));

    final url = find.widgetWithText(TextFormField, 'YouTube video URL');
    await tester.enterText(url, _alternate.url);
    await tester.pumpAndSettle();
    expect(find.text(_result.channelTitle), findsOneWidget);
    expect(find.text(_result.language!), findsNothing);

    for (final video in [_result, _alternate]) {
      final row = find.text(video.title);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(video.url), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
