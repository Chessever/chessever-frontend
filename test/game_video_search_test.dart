import 'package:chessever2/providers/local_game_videos_provider.dart';
import 'package:chessever2/repository/gamebase/youtube_video_search.dart';
import 'package:chessever2/screens/chessboard/video/game_video_submission_sheet.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  late ProviderContainer container;
  late List<LocalGameVideo> sent;
  late List<Object?> popped;

  Future<void> pumpSheet(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer();
    addTearDown(container.dispose);
    sent = [];
    popped = [];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      popped.add(
                        await Navigator.of(context).push<String>(
                          MaterialPageRoute(
                            builder: (_) => Scaffold(
                              body: GameVideoSubmissionSheet(
                                gameId: 'g1',
                                pgn: _gamePgn,
                                videoSourcesPgn: null,
                                submit: (video) async => sent.add(video),
                                readInfo: (url) async => (
                                  title: 'Game 4 analysis',
                                  channel: 'Chess Coach',
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a pasted live link is on the game at once and sent for review', (
    tester,
  ) async {
    await pumpSheet(tester);
    expect(find.text('Add Video'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      'https://www.youtube.com/live/bcdefghijkl?si=share',
    );
    await tester.pumpAndSettle();
    // The preview names the video from YouTube.
    expect(find.text('Game 4 analysis'), findsOneWidget);
    expect(find.text('Chess Coach'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pumpAndSettle();

    final local = container.read(localGameVideosProvider)['g1']!;
    expect(local.single.youtubeId, 'bcdefghijkl');
    expect(local.single.authorName, 'Chess Coach');
    expect(sent.single.youtubeId, 'bcdefghijkl');
    expect(popped, ['local-bcdefghijkl']);
  });

  testWidgets('Paste fills the field from the clipboard', (tester) async {
    await pumpSheet(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'https://youtu.be/cdefghijklm'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('video_paste_button')));
    await tester.pumpAndSettle();
    expect(find.text('https://youtu.be/cdefghijklm'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('video_preview_cdefghijklm')),
      findsOneWidget,
    );
  });

  testWidgets('Add says what is wrong with text that is not a video link', (
    tester,
  ) async {
    await pumpSheet(tester);
    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('Paste a YouTube link first.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Gukesh recap');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('That is not a YouTube video link.'), findsOneWidget);
    expect(container.read(localGameVideosProvider), isEmpty);
    expect(sent, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
