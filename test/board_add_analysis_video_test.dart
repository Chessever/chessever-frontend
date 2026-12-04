import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/event_video_provider.dart';
import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/utils/live_stream_coachmark.dart';
import 'package:chessever2/screens/chessboard/video/game_video_submission_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/chessboard_surfaces_harness.dart';

void main() {
  setUp(() => addAnalysisVideoEnabled = true);
  tearDown(() => addAnalysisVideoEnabled = false);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'swipable_walkthrough_dont_show': true,
      'board_pinch_coachmark_dont_show': true,
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.tekartik.sqflite'),
          (call) async => switch (call.method) {
            'getDatabasesPath' => '/board-add-video-test',
            'openDatabase' => {'id': 1},
            'query'
                when (call.arguments['sql'] as String).contains(
                  'user_version',
                ) =>
              [
                {'user_version': 1},
              ],
            'query'
                when (call.arguments['arguments'] as List?)?.contains(
                      AppDatabaseLiveStreamCoachmarkStore.storageKey,
                    ) ==
                    true =>
              [
                {'value': '1'},
              ],
            'query' => <Map<String, Object>>[],
            _ => null,
          },
        );
    SqflitePlugin.registerWith();
    await AppDatabase.instance.database;
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
    GameAnalysisReportStore.debugSetInstance(GameAnalysisReportStore.memory());
  });
  tearDownAll(() async {
    GameAnalysisReportStore.debugResetInstance();
    await AppDatabase.instance.close();
    await Supabase.instance.dispose();
  });

  for (final guest in [false, true]) {
    testWidgets('video row add button opens the right screen (guest: $guest)', (
      tester,
    ) async {
      final board = await pumpSurfacesBoard(
        tester,
        size: const Size(393, 932),
        extraOverrides: [
          eventVideoConfigurationProvider.overrideWithValue(null),
          currentUserProvider.overrideWithValue(
            guest ? null : AppUser(id: 'member', createdAt: DateTime(2026)),
          ),
          gameVideoViewerRightsProvider.overrideWith(
            (ref) async => (
              superadmin: false,
              ownsCollections: false,
              canAttach: false,
              canSubmit: true,
              verifiedEmail: true,
            ),
          ),
          gameVideoSourcesProvider.overrideWith(
            (ref, lookup) async => [
              for (var i = 0; i < 8; i++)
                {
                  'id': '${lookup.gameId}-analysis-$i',
                  'label': 'Analysis $i',
                  'kind': 'analysis',
                  'provider': 'youtube',
                  'url': 'https://youtu.be/abcdefghij$i',
                },
            ],
          ),
        ],
      );

      final add = find.bySemanticsLabel('Add analysis video');
      final flags = find.byKey(const ValueKey('event_video_flags'));
      await tester.ensureVisible(add);
      await board.settle();
      expect(add.hitTestable(), findsOneWidget);
      // ensureVisible also lined the chip up with the list's edge.
      await tester.drag(flags, const Offset(300, 0));
      await board.settle();
      final start = tester.getTopLeft(add);
      // The flags' first item, in their own list: it scrolls with them.
      expect(find.descendant(of: flags, matching: add), findsOneWidget);
      final chip = find.byKey(const ValueKey('video_add_analysis'));
      expect(tester.getTopLeft(chip).dx - tester.getTopLeft(flags).dx, 8);
      final firstChip = find.byKey(
        const ValueKey('video_stream_game-0-analysis-0'),
      );
      expect(firstChip.hitTestable(), findsOneWidget);
      await tester.drag(flags, const Offset(-300, 0));
      await board.settle();
      expect(add.hitTestable(), findsNothing);
      await tester.drag(flags, const Offset(600, 0));
      await board.settle();
      expect(tester.getTopLeft(add), start);

      await tester.tap(add);
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      if (guest) {
        expect(find.text('Sign in to share your video'), findsOneWidget);
        expect(find.byType(GameVideoSubmissionSheet), findsNothing);
      } else {
        final screen = tester.widget<GameVideoSubmissionSheet>(
          find.byType(GameVideoSubmissionSheet),
        );
        // A broadcast game: kept by its id, and sent for review.
        expect(screen.gameKey, 'game-0');
        expect(screen.sendForReview, isTrue);

        // A long press opens the same sheet over the board.
        await tester.tap(find.bySemanticsLabel('Done'));
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(GameVideoSubmissionSheet), findsNothing);
        await tester.longPress(add);
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.byType(GameVideoSubmissionSheet), findsOneWidget);
      }
      await board.dispose();
    });
  }
}
