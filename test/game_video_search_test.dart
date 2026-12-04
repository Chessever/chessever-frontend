import 'dart:async';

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
  late List<Object?> popped;

  Future<void> pumpSheet(
    WidgetTester tester, {
    bool shares = true,
    YoutubeVideoInfoReader? readInfo,
  }) async {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer();
    addTearDown(container.dispose);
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
                                gameKey: 'g1',
                                sendForReview: shares,
                                readInfo:
                                    readInfo ??
                                    (url) async => (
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
    expect(find.text('Add Analysis'), findsOneWidget);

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
    expect(local.single.videoId, 'bcdefghijkl');
    expect(local.single.authorName, 'Chess Coach');
    // Marked unsent until Gamebase takes it (the board retries otherwise).
    expect(local.single.unsent, isTrue);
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
    expect(find.text('Paste a video link first.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Gukesh recap');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('That is not a YouTube, Twitch or Kick link.'), findsOneWidget);
    expect(container.read(localGameVideosProvider), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a private game keeps the video on the device and sends nothing',
    (tester) async {
      await pumpSheet(tester, shares: false);
      await tester.enterText(
        find.byType(TextField),
        'https://youtu.be/bcdefghijkl',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('video_add_button')));
      await tester.pumpAndSettle();
      final local = container.read(localGameVideosProvider)['g1']!.single;
      expect(local.videoId, 'bcdefghijkl');
      expect(local.unsent, isFalse);
    },
  );

  testWidgets('Add waits for YouTube to name the channel, never the reader', (
    tester,
  ) async {
    final answer = Completer<YoutubeVideoInfo?>();
    await pumpSheet(tester, readInfo: (url) => answer.future);
    await tester.enterText(
      find.byType(TextField),
      'https://youtu.be/bcdefghijkl',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pump();
    expect(container.read(localGameVideosProvider), isEmpty);
    answer.complete((title: 'Recap', channel: 'Chess Coach'));
    await tester.pumpAndSettle();
    expect(
      container.read(localGameVideosProvider)['g1']!.single.authorName,
      'Chess Coach',
    );
  });

  testWidgets('with no answer from YouTube the channel reads "YouTube"', (
    tester,
  ) async {
    await pumpSheet(tester, readInfo: (url) async => null);
    await tester.enterText(
      find.byType(TextField),
      'https://youtu.be/bcdefghijkl',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pumpAndSettle();
    expect(
      container.read(localGameVideosProvider)['g1']!.single.authorName,
      'YouTube',
    );
  });

  testWidgets('a Twitch stream is added under its channel, never sent', (
    tester,
  ) async {
    var asked = 0;
    await pumpSheet(
      tester,
      readInfo: (url) async {
        asked++;
        return null;
      },
    );
    await tester.enterText(
      find.byType(TextField),
      'https://www.twitch.tv/GMHikaru',
    );
    await tester.pumpAndSettle();
    expect(find.text('Twitch live stream'), findsOneWidget);
    expect(
      find.text('It is on this game for you right away, on this device only.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('video_add_button')));
    await tester.pumpAndSettle();
    final local = container.read(localGameVideosProvider)['g1']!.single;
    expect(local.videoId, 'twitch-gmhikaru');
    expect(local.authorName, 'gmhikaru');
    // ChessEver's review takes YouTube only: nothing to send.
    expect(local.unsent, isFalse);
    expect(asked, 0);
    expect(popped, ['local-twitch-gmhikaru']);
  });

  testWidgets('the sheet says where the video goes before it is added', (
    tester,
  ) async {
    String said() => tester
        .widget<Text>(find.byKey(const ValueKey('video_where_it_goes')))
        .data!;
    await pumpSheet(tester);
    expect(said(), contains('ChessEver reviews it'));
    expect(find.textContaining('YouTube, Twitch or Kick'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpSheet(tester, shares: false);
    expect(said(), contains('nothing is sent to ChessEver'));
    // A private game's video is never offered to ChessEver.
    expect(said(), isNot(contains('review')));
    expect(said(), isNot(contains('everyone')));
  });
}
