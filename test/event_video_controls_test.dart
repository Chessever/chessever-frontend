import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/utils/live_stream_coachmark.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_context_menu.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_nav_bar.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_navbar.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'event_video_test.dart' show fixtureVideos;

class _Settings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

class _CoachmarkStore implements LiveStreamCoachmarkStore {
  _CoachmarkStore({this.seen = false});

  bool seen;

  @override
  Future<bool> hasSeen() async => seen;

  @override
  Future<void> markSeen() async => seen = true;
}

void main() {
  test('camera coachmark remains seen across tracker instances', () async {
    final store = _CoachmarkStore();
    final firstLifetime = LiveStreamCoachmarkTracker(store);
    expect(await firstLifetime.claim(), isTrue);
    await firstLifetime.markShown();

    final nextLifetime = LiveStreamCoachmarkTracker(store);
    expect(await nextLifetime.claim(), isFalse);
  });

  testWidgets(
    'bottom bar replaces only swap with show/hide and preserves other controls',
    (tester) async {
      var flips = 0, toggles = 0, next = 0;
      final coachmarkTracker = LiveStreamCoachmarkTracker(
        _CoachmarkStore(seen: true),
      );
      Widget app(bool hasVideo, bool visible) => ProviderScope(
        overrides: [
          engineSettingsProviderNew.overrideWith(_Settings.new),
          engineDepthStatusProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                bottomNavigationBar: ChessBoardBottomNavBar(
                  gameIndex: 0,
                  coachingGameId: 'actual-phone-game',
                  onLeftMove: () {},
                  onRightMove: () => next++,
                  onFlip: () => flips++,
                  onVideoToggle: hasVideo ? () => toggles++ : null,
                  videoVisible: visible,
                  canMoveForward: true,
                  canMoveBackward: true,
                  showEngineAnalysis: true,
                  showUnseenMoveBadge: false,
                  liveStreamCoachmarkTracker: coachmarkTracker,
                ),
              );
            },
          ),
        ),
      );
      Finder flip() => find.byWidgetPredicate(
        (w) => w is ChessSvgBottomNavbar && w.svgPath == SvgAsset.refresh,
      );
      await tester.pumpWidget(app(false, false));
      await tester.pump();
      expect(flip(), findsOneWidget);
      expect(find.byKey(const ValueKey('board_video_toggle')), findsNothing);
      await tester.tap(flip());
      expect(flips, 1);
      await tester.pumpWidget(app(true, true));
      await tester.pump();
      expect(flip(), findsNothing);
      expect(find.byTooltip('Turn off the live stream'), findsOneWidget);
      expect(find.byIcon(Icons.videocam_off_outlined), findsOneWidget);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.videocam_off_outlined)).color,
        Colors.white,
      );
      await tester.tap(find.byTooltip('Turn off the live stream'));
      expect(toggles, 1);
      expect(flips, 1);
      final forward = find.byWidgetPredicate(
        (w) =>
            w is ChessSvgBottomNavbarWithLongPress &&
            w.svgPath == SvgAsset.right_arrow,
      );
      await tester.tap(forward);
      expect(next, 1);
      await tester.pumpWidget(app(true, false));
      await tester.pump();
      expect(find.byTooltip('Turn on the live stream'), findsOneWidget);
      expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.videocam_outlined)).color,
        Colors.white,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'with no video the camera-plus takes the flip slot, drawn like its neighbours',
    (tester) async {
      var adds = 0, flips = 0;
      Widget app({required bool hasVideo}) => ProviderScope(
        overrides: [
          engineSettingsProviderNew.overrideWith(_Settings.new),
          engineDepthStatusProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                bottomNavigationBar: ChessBoardBottomNavBar(
                  gameIndex: 0,
                  coachingGameId: 'actual-phone-game',
                  onLeftMove: () {},
                  onRightMove: () {},
                  onFlip: () => flips++,
                  onVideoToggle: hasVideo ? () {} : null,
                  onAddVideo: hasVideo ? null : () => adds++,
                  canMoveForward: true,
                  canMoveBackward: true,
                  showEngineAnalysis: false,
                  showUnseenMoveBadge: false,
                  liveStreamCoachmarkTracker: LiveStreamCoachmarkTracker(
                    _CoachmarkStore(seen: true),
                  ),
                ),
              );
            },
          ),
        ),
      );
      Finder svg(String path) => find.byWidgetPredicate(
        (w) => w is ChessSvgBottomNavbar && w.svgPath == path,
      );
      await tester.pumpWidget(app(hasVideo: false));
      await tester.pump();
      expect(svg(SvgAsset.refresh), findsNothing);
      expect(svg(SvgAsset.videoAdd), findsOneWidget);
      expect(find.bySemanticsLabel('Add a video'), findsOneWidget);

      // The same button, box and glyph size as the laptop beside it.
      final add = tester.getSize(svg(SvgAsset.videoAdd));
      final laptop = tester.getSize(svg(SvgAsset.laptop));
      expect(add, laptop);
      Size glyph(String path) => tester.getSize(
        find.descendant(of: svg(path), matching: find.byType(SvgWidget)),
      );
      // The laptop's 25:24 canvas is a touch wider; both draw at one height,
      // so their ink is the same scale.
      expect(glyph(SvgAsset.videoAdd).height, glyph(SvgAsset.laptop).height);
      expect(
        tester.getCenter(svg(SvgAsset.videoAdd)).dy,
        tester.getCenter(svg(SvgAsset.laptop)).dy,
      );

      await tester.tap(svg(SvgAsset.videoAdd));
      await tester.longPress(svg(SvgAsset.videoAdd));
      expect(adds, 2);
      expect(flips, 0);

      // A game with a video shows its camera toggle instead.
      await tester.pumpWidget(app(hasVideo: true));
      await tester.pump();
      expect(svg(SvgAsset.videoAdd), findsNothing);
      expect(find.byKey(const ValueKey('board_video_toggle')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('camera coachmark points at its icon inside a left safe inset', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    tester.view.viewPadding = const FakeViewPadding(left: 64);
    addTearDown(tester.view.reset);
    var toggles = 0;
    final store = _CoachmarkStore();
    final tracker = LiveStreamCoachmarkTracker(store);
    Widget app({
      required bool hasVideo,
      required bool visible,
      bool isActivePage = true,
    }) => ProviderScope(
      overrides: [
        engineSettingsProviderNew.overrideWith(_Settings.new),
        engineDepthStatusProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => AdaptiveWindowScope(child: child!),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              bottomNavigationBar: ChessBoardBottomNavBar(
                gameIndex: 0,
                coachingGameId: 'actual-phone-game',
                onLeftMove: () {},
                onRightMove: () {},
                onFlip: () {},
                onVideoToggle: hasVideo ? () => toggles++ : null,
                videoVisible: visible,
                isActivePage: isActivePage,
                canMoveForward: true,
                canMoveBackward: true,
                showEngineAnalysis: false,
                showUnseenMoveBadge: false,
                liveStreamCoachmarkTracker: tracker,
              ),
            );
          },
        ),
      ),
    );

    // No stream: no camera, no bubble.
    await tester.pumpWidget(app(hasVideo: false, visible: false));
    await tester.pump();
    expect(find.text('Tap the camera to hide the stream.'), findsNothing);

    // Stream metadata arrives with video showing: bubble points at camera.
    await tester.pumpWidget(app(hasVideo: true, visible: true));
    await tester.pump();
    expect(find.text('Tap the camera to hide the stream.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('live_stream_toggle_coachmark_arrow')),
      findsOneWidget,
    );
    final coachmarkRect = tester.getRect(
      find.byKey(const ValueKey('live_stream_toggle_coachmark')),
    );
    final arrowRect = tester.getRect(
      find.byKey(const ValueKey('live_stream_toggle_coachmark_arrow')),
    );
    final cameraRect = tester.getRect(
      find.byKey(const ValueKey('board_video_toggle')),
    );
    final appRect = tester.getRect(find.byType(MaterialApp));
    expect(coachmarkRect.left, greaterThanOrEqualTo(appRect.left + 16));
    expect(coachmarkRect.right, lessThanOrEqualTo(appRect.right - 16));
    expect(arrowRect.center.dx, closeTo(cameraRect.center.dx, 0.1));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.videocam_off_outlined)).color,
      kPrimaryColor,
    );
    // The hint uses the app's dark raised surface and readable light text.
    final bubbleDecoration =
        tester
                .widget<Container>(
                  find.byKey(const ValueKey('live_stream_toggle_coachmark')),
                )
                .decoration!
            as BoxDecoration;
    expect(bubbleDecoration.color, kBlack3Color);
    final bubbleLabel = tester.widget<Text>(
      find.text('Tap the camera to hide the stream.'),
    );
    expect(bubbleLabel.style?.color, kWhiteColor);
    expect(store.seen, isTrue);

    // Tapping the camera toggles and clears the bubble.
    await tester.tap(find.byKey(const ValueKey('board_video_toggle')));
    await tester.pumpAndSettle();
    expect(toggles, 1);
    expect(find.text('Tap the camera to hide the stream.'), findsNothing);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.videocam_off_outlined)).color,
      Colors.white,
    );

    // Hiding and re-opening the stream never repeats the lifetime hint.
    await tester.pumpWidget(app(hasVideo: true, visible: false));
    await tester.pump();
    expect(find.text('Turn on the live stream'), findsNothing);
    await tester.pumpWidget(app(hasVideo: true, visible: true));
    await tester.pump();
    expect(find.text('Tap the camera to hide the stream.'), findsNothing);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.videocam_off_outlined)).color,
      Colors.white,
    );

    // A fresh tracker models a fresh install. Off-screen pages do not claim
    // the hint; it appears only when that page becomes active.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final freshTracker = LiveStreamCoachmarkTracker(_CoachmarkStore());
    var backgroundTaps = 0;
    Widget freshApp(bool isActivePage) => ProviderScope(
      overrides: [
        engineSettingsProviderNew.overrideWith(_Settings.new),
        engineDepthStatusProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => AdaptiveWindowScope(child: child!),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => backgroundTaps++,
                child: const SizedBox.expand(),
              ),
              bottomNavigationBar: ChessBoardBottomNavBar(
                gameIndex: 0,
                coachingGameId: 'actual-phone-game',
                onLeftMove: () {},
                onRightMove: () {},
                onFlip: () {},
                onVideoToggle: () {},
                videoVisible: true,
                isActivePage: isActivePage,
                canMoveForward: true,
                canMoveBackward: true,
                showEngineAnalysis: false,
                showUnseenMoveBadge: false,
                liveStreamCoachmarkTracker: freshTracker,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpWidget(freshApp(false));
    await tester.pump();
    expect(find.text('Tap the camera to hide the stream.'), findsNothing);
    await tester.pumpWidget(freshApp(true));
    await tester.pump();
    expect(find.text('Tap the camera to hide the stream.'), findsOneWidget);

    // The copy remains after its short pulse until explicitly dismissed.
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Tap the camera to hide the stream.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close_live_stream_coachmark')));
    await tester.pump();
    expect(find.text('Tap the camera to hide the stream.'), findsNothing);
    expect(backgroundTaps, 0);

    await tester.pumpWidget(const SizedBox());
  });
  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    testWidgets('board menu styling and actions match in ${theme.brightness}', (
      tester,
    ) async {
      final session = EventVideoSession(repository: null);
      addTearDown(session.dispose);
      var selected = '';
      var copies = 0;
      Widget app() => MaterialApp(
        theme: theme,
        home: Scaffold(
          body: PopupMenuButton<String>(
            onSelected: (value) {
              selected = value;
              if (value == 'copy_pgn') copies++;
              if (value == 'enable_video' || value == 'disable_video') {
                session.toggle();
              }
            },
            itemBuilder: (context) {
              ResponsiveHelper.init(context);
              return chessBoardContextMenuItems(
                context,
                videoSession: session,
                analysisCleared: false,
              );
            },
          ),
        ),
      );
      Finder flipIcon() => find.byWidgetPredicate(
        (w) => w is SvgWidget && w.path == SvgAsset.refresh,
      );
      await tester.pumpWidget(app());
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Flip Board'), findsOneWidget);
      // Watch: an icon and its label, on the same geometry as every row.
      final watchIcon = find.byIcon(Icons.smart_display_outlined);
      expect(watchIcon, findsOneWidget);
      expect(
        tester.getSize(watchIcon),
        tester.getSize(find.byIcon(Icons.settings)),
      );
      expect(
        tester.getTopLeft(find.text('Watch')).dx,
        tester.getTopLeft(find.text('Board Settings')).dx,
      );
      await tester.tap(find.text('Watch'));
      await tester.pumpAndSettle();
      expect(selected, 'watch');
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Board Settings'));
      await tester.pumpAndSettle();
      session.streams = fixtureVideos();
      session.selected = session.streams.first;
      for (final visible in [true, false]) {
        session.visible = visible;
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        expect(find.text('Flip Board'), findsOneWidget);
        expect(
          find.text(visible ? 'Close Stream' : 'Show Stream'),
          findsOneWidget,
        );
        // Same circular refresh mark as the bottom-bar flip control.
        expect(flipIcon(), findsOneWidget);
        expect(find.byIcon(Icons.swap_vert), findsNothing);
        final settingsIcon = find.byIcon(Icons.settings);
        expect(tester.getSize(flipIcon()), tester.getSize(settingsIcon));
        expect(
          tester.getTopLeft(find.text('Flip Board')).dx,
          tester.getTopLeft(find.text('Board Settings')).dx,
        );
        expect(
          tester.widget<SvgWidget>(flipIcon()).colorFilter,
          ColorFilter.mode(
            IconTheme.of(tester.element(settingsIcon)).color!,
            BlendMode.srcIn,
          ),
        );
        TextStyle textStyle(String label) => tester
            .widget<RichText>(
              find.descendant(
                of: find.text(label),
                matching: find.byType(RichText),
              ),
            )
            .text
            .style!;
        final streamLabel = visible ? 'Close Stream' : 'Show Stream';
        final settingsStyle = textStyle('Board Settings');
        final labelLeft = tester.getTopLeft(find.text('Board Settings')).dx;
        for (final label in [
          'Flip Board',
          streamLabel,
          'Watch',
          'Share Game',
          'Copy PGN',
        ]) {
          expect(textStyle(label), settingsStyle, reason: label);
          expect(
            tester.getTopLeft(find.text(label)).dx,
            labelLeft,
            reason: label,
          );
        }
        final streamIcon = find.byIcon(
          visible ? Icons.close : Icons.videocam_outlined,
        );
        expect(tester.getSize(streamIcon), tester.getSize(settingsIcon));
        expect(
          IconTheme.of(tester.element(streamIcon)).color,
          IconTheme.of(tester.element(settingsIcon)).color,
        );
        await tester.tap(find.text('Flip Board'));
        await tester.pumpAndSettle();
        expect(selected, 'flip_board');
      }

      session.visible = true;
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.tap(find.text('Close Stream'));
      await tester.pumpAndSettle();
      expect(selected, 'disable_video');
      expect(session.visible, isFalse);

      // The option remains available and changes to the inverse action.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Show Stream'), findsOneWidget);
      await tester.tap(find.text('Show Stream'));
      await tester.pumpAndSettle();
      expect(selected, 'enable_video');
      expect(session.visible, isTrue);
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy PGN'));
      await tester.pumpAndSettle();
      expect(copies, 1);
      expect(selected, 'copy_pgn');

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear Analysis'));
      await tester.pumpAndSettle();
      expect(selected, 'clear_analysis');

      await tester.pumpWidget(const SizedBox());
    });
  }
}
