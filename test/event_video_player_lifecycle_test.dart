import 'dart:async';

import 'package:chessever2/screens/chessboard/video/video_player.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';
import 'package:chessever2/screens/feed/widgets/feed_short_player.dart';
import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewWidget;
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'event_video_test.dart' show FakeVideoRepository, fixtureVideos;

class _WebViewPlatform extends WebViewPlatform {
  final controllers = <_Controller>[];
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final controller = _Controller(params);
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Navigation(params);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _View(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params) : super.implementation();
  final documents = <String>[];
  final baseUrls = <String?>[];
  final scripts = <String>[];
  _Navigation? navigation;
  JavaScriptChannelParams? channel;
  bool cancelOnBlank = false;
  Object muteSnapshot = 'null';

  /// Android drops evaluateJavascript's callback when the page navigates
  /// under it; the future then never completes.
  bool dropMuteRead = false;
  @override
  Future<Object> runJavaScriptReturningResult(String script) =>
      dropMuteRead ? Completer<Object>().future : Future.value(muteSnapshot);
  @override
  Future<void> runJavaScript(String script) async {
    scripts.add(script);
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {
    channel = params;
  }

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate delegate,
  ) async {
    navigation = delegate as _Navigation;
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    documents.add(html);
    baseUrls.add(baseUrl);
    if (!html.contains('ChessVideo') && cancelOnBlank) emitError(-999);
  }

  void emitError(int code, {bool mainFrame = true}) =>
      navigation?.onError?.call(
        WebResourceError(
          errorCode: code,
          description: 'Fixture navigation error',
          isForMainFrame: mainFrame,
        ),
      );
}

class _Navigation extends PlatformNavigationDelegate {
  _Navigation(super.params) : super.implementation();
  WebResourceErrorCallback? onError;
  NavigationRequestCallback? onNavigation;
  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {
    onNavigation = callback;
  }

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {
    onError = callback;
  }
}

class _View extends PlatformWebViewWidget {
  _View(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Colors.black,
    child: Text('Native player fixture'),
  );
}

class _Harness {
  _Harness({Future<bool> Function(Uri)? openExternal})
    : player = NativeEventVideoPlayer(
        Uri.parse('https://embed.test.example.com'),
        openExternal: openExternal,
      );
  final observer = RouteObserver<PageRoute<dynamic>>();
  final navigator = GlobalKey<NavigatorState>();
  final key = GlobalKey<EventVideoHostState>();
  final session = EventVideoSession(
    repository: FakeVideoRepository(fixtureVideos()),
  );
  final NativeEventVideoPlayer player;
  Widget get widget => MaterialApp(
    navigatorKey: navigator,
    navigatorObservers: [observer],
    home: EventVideoHost(
      pageObserver: observer,
      key: key,
      gameId: 'game',
      tourId: 'tour',
      roundId: 'round',
      session: session,
      player: player,
      child: Scaffold(
        appBar: AppBar(
          actions: [
            PopupMenuButton<String>(
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'swap', child: Text('Flip board')),
              ],
            ),
          ],
        ),
        body: const SingleChildScrollView(child: EventVideoSurface()),
      ),
    ),
  );
}

// The adapter defers native loads to the event queue after a widget build.
// A settled frame can still leave that zero-delay task waiting to execute.
Future<void> _flushPlayer(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  late _WebViewPlatform platform;
  setUp(() {
    platform = _WebViewPlatform();
    WebViewPlatform.instance = platform;
  });

  testWidgets(
    'Android fullscreen overlays the board without pausing playback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final h = _Harness();
      await tester.pumpWidget(h.widget);
      await _flushPlayer(tester);
      h.session.select('english-main');
      await _flushPlayer(tester);
      final controller = platform.controllers.single;
      final loads = controller.documents.length;
      final revision = h.session.playerRevision;
      h.session.reportPlayback(true, revision);
      var closed = 0;
      h.player.enterFullscreen(
        const Text('Fullscreen native video'),
        () => closed++,
      );
      await tester.pump();
      expect(find.text('Fullscreen native video'), findsOneWidget);
      expect(
        tester.getSize(find.text('Fullscreen native video')),
        const Size(800, 400),
      );
      expect(
        tester
            .widget<RotatedBox>(
              find.byKey(const ValueKey('native_video_landscape')),
            )
            .quarterTurns,
        1,
      );
      await tester.binding.setSurfaceSize(const Size(800, 400));
      await tester.pump();
      expect(
        tester
            .widget<RotatedBox>(
              find.byKey(const ValueKey('native_video_landscape')),
            )
            .quarterTurns,
        0,
      );
      expect(
        tester.getSize(find.text('Fullscreen native video')),
        const Size(800, 400),
      );
      expect(h.session.foreground, isTrue);
      expect(h.session.playing, isTrue);
      expect(h.session.playerRevision, revision);
      expect(controller.documents.length, loads);
      await tester.tap(find.byTooltip('Exit fullscreen'));
      await tester.pump();
      expect(closed, 1);
      expect(h.session.playing, isTrue);
      h.player.enterFullscreen(
        const Text('Fullscreen native video'),
        () => closed++,
      );
      expect(h.key.currentState!.closeFullscreenIfOpen(), isTrue);
      expect(closed, 2);
      h.player.enterFullscreen(
        const Text('Fullscreen native video'),
        () => closed++,
      );
      h.session.setForeground(false);
      await _flushPlayer(tester);
      expect(h.player.fullscreenView, isNull);
      expect(closed, 3);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('Android fullscreen nudges a live stream back to playing', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    controller.scripts.clear();
    h.session.reportPlayback(true, h.session.playerRevision);
    var closed = 0;
    h.player.enterFullscreen(
      const Text('Fullscreen native video'),
      () => closed++,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      controller.scripts.any((script) => script.contains('chessVideoPlay')),
      isTrue,
    );
    // Exiting before the nudge fires leaves the document untouched.
    controller.scripts.clear();
    h.player.enterFullscreen(
      const Text('Fullscreen native video'),
      () => closed++,
    );
    h.player.exitFullscreen();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      controller.scripts.any((script) => script.contains('chessVideoPlay')),
      isFalse,
      reason: 'the nudge only fires while fullscreen is still open',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('Android fullscreen leaves a paused stream alone', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    controller.scripts.clear();
    h.player.enterFullscreen(const Text('Fullscreen native video'), () {});
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      controller.scripts.any((script) => script.contains('chessVideoPlay')),
      isFalse,
    );
    h.player.exitFullscreen();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
    'a same-event game change re-asserts playback without reloading',
    (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.widget);
      await _flushPlayer(tester);
      h.session.select('english-main');
      await _flushPlayer(tester);
      final controller = platform.controllers.single;
      final loads = controller.documents.length;
      final revision = h.session.playerRevision;
      controller.scripts.clear();
      h.session.reportPlayback(true, revision);
      h.session.openGame(gameId: 'game-2', tourId: 'tour', roundId: 'round');
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.documents.length, loads);
      expect(h.session.playerRevision, revision);
      expect(h.session.playing, isTrue);
      expect(
        controller.scripts.any((script) => script.contains('chessVideoPlay')),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'switch captures native mute state and applies it to the next video',
    (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.widget);
      await _flushPlayer(tester);
      h.session.select('english-main');
      await _flushPlayer(tester);
      final controller = platform.controllers.single;
      controller.muteSnapshot = true;
      h.session.reportPlayback(true, h.session.playerRevision);
      h.session.select('english-second');
      await _flushPlayer(tester);
      expect(h.session.muted, isTrue);
      expect(controller.documents.last, contains('mute:1'));
      expect(controller.documents.last, contains('autoplay:1'));
      controller.muteSnapshot = false;
      h.session.select('english-main');
      await _flushPlayer(tester);
      expect(h.session.muted, isFalse);
      expect(controller.documents.last, contains('mute:0'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('only the visible Feed Short hands YouTube links off', (
    tester,
  ) async {
    final opened = <Uri>[];
    PackageInfo.setMockInitialValues(
      appName: 'ChessEver',
      packageName: 'com.chessEver.app',
      version: '39.22.3',
      buildNumber: '4050',
      buildSignature: '',
    );
    final players = FeedShortPlayers(
      supported: true,
      openExternal: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    addTearDown(players.dispose);
    const current = 'abcdefghijk';
    const next = 'lmnopqrstuv';
    players.hold([current, next], current: current);
    await _flushPlayer(tester);
    expect(platform.controllers.first.baseUrls, ['https://com.chessever.app/']);
    expect(
      platform.controllers.first.documents.single,
      contains('var site="https://com.chessever.app";'),
    );
    final active = platform.controllers.first.navigation!.onNavigation!;
    final preloaded = platform.controllers.last.navigation!.onNavigation!;
    const watch = NavigationRequest(
      url: 'https://www.youtube.com/watch?v=lmnopqrstuv',
      isMainFrame: false,
    );
    const shorts = NavigationRequest(
      url: 'https://www.youtube.com/shorts/abcdefghijk',
      isMainFrame: true,
    );
    expect(await preloaded(watch), NavigationDecision.prevent);
    expect(opened, isEmpty);
    expect(await active(watch), NavigationDecision.prevent);
    expect(opened, isEmpty);
    players.playerFor(current)!.setVisible(current, true);
    expect(
      await active(
        const NavigationRequest(
          url: 'https://www.youtube.com/embed/abcdefghijk',
          isMainFrame: false,
        ),
      ),
      NavigationDecision.navigate,
    );
    expect(await active(watch), NavigationDecision.prevent);
    expect(await active(shorts), NavigationDecision.prevent);
    expect(
      await active(
        const NavigationRequest(
          url: 'https://www.youtube.com/',
          isMainFrame: false,
        ),
      ),
      NavigationDecision.prevent,
    );
    final destinations = [
      Uri.parse(watch.url),
      Uri.parse(shorts.url),
      Uri.parse('https://www.youtube.com/'),
    ];
    expect(opened, destinations);
    expect(
      await active(
        const NavigationRequest(
          url: 'https://youtube.com.example.org/shorts/abcdefghijk',
          isMainFrame: true,
        ),
      ),
      NavigationDecision.prevent,
    );
    players.seen = false;
    expect(await active(shorts), NavigationDecision.prevent);
    expect(opened, destinations);
    expect(platform.controllers.first.documents, hasLength(1));
  });

  testWidgets(
    'YouTube watch links open externally without replacing the player',
    (tester) async {
      final opened = <Uri>[];
      final h = _Harness(
        openExternal: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      await tester.pumpWidget(h.widget);
      await _flushPlayer(tester);
      h.session.select('english-main');
      await _flushPlayer(tester);
      final navigation = platform.controllers.single.navigation!.onNavigation!;
      expect(
        await navigation(
          const NavigationRequest(
            url: 'https://www.youtube.com/embed/abcdefghijk',
            isMainFrame: false,
          ),
        ),
        NavigationDecision.navigate,
      );
      expect(opened, isEmpty);
      h.session.reportPlayback(true, h.session.playerRevision);
      expect(
        await navigation(
          const NavigationRequest(
            url: 'https://www.youtube.com/watch?v=abcdefghijk',
            isMainFrame: false,
          ),
        ),
        NavigationDecision.prevent,
      );
      expect(opened.single.host, 'www.youtube.com');
      expect(h.session.playing, isFalse);
      expect(h.player.failed, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      await _flushPlayer(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('menu preserves playback but a profile page stops it', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    final revision = h.session.playerRevision;
    final loads = controller.documents.length;
    h.session.reportPlayback(true, revision);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await _flushPlayer(tester);
    expect(find.text('Flip board'), findsOneWidget);
    expect(h.session.playing, isTrue);
    expect(h.session.foreground, isTrue);
    expect(controller.documents.length, loads);
    h.navigator.currentState!.pop();
    await _flushPlayer(tester);
    expect(h.session.playing, isTrue);
    expect(h.session.playerRevision, revision);
    expect(controller.documents.length, loads);

    h.navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Profile')),
      ),
    );
    await _flushPlayer(tester);
    expect(h.session.playing, isFalse);
    expect(controller.documents.last, isNot(contains('ChessVideo')));
    h.navigator.currentState!.pop();
    await _flushPlayer(tester);
    expect(h.session.foreground, isTrue);
    expect(h.session.playing, isFalse);
    expect(controller.documents.last, contains('autoplay:0'));
    expect(h.player.failed, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('profile return reloads the cleared native document paused', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    expect(controller.documents.last, contains('youtube.com/iframe_api'));
    h.session.reportPlayback(true, h.session.playerRevision);
    final selected = h.session.selected!.id;
    for (var visit = 0; visit < 2; visit++) {
      h.key.currentState!.setRouteVisible(false);
      await _flushPlayer(tester);
      expect(controller.documents.last, isNotEmpty);
      expect(controller.documents.last, isNot(contains('ChessVideo')));
      h.key.currentState!.setRouteVisible(true);
      await _flushPlayer(tester);
      expect(controller.documents.last, contains('youtube.com/iframe_api'));
      expect(controller.documents.last, contains('autoplay:0'));
      expect(h.session.selected!.id, selected);
      expect(h.session.playing, isFalse);
      expect(h.player.failed, isFalse);
      expect(platform.controllers, hasLength(1));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('intentional cancellation never presents the retry overlay', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single..cancelOnBlank = true;
    h.key.currentState!.setRouteVisible(false);
    await _flushPlayer(tester);
    expect(h.player.failed, isFalse);
    // An obsolete failure while the board is covered must not poison return.
    controller.emitError(-1003);
    expect(h.player.failed, isFalse);
    h.key.currentState!.setRouteVisible(true);
    await _flushPlayer(tester);
    // WKWebView may deliver the canceled load's error after the new load starts.
    controller.emitError(-999);
    await tester.pump();
    expect(h.player.failed, isFalse);
    expect(find.text('Video unavailable · Retry'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
    'real current-document failure shows Retry and retry reloads paused',
    (tester) async {
      final h = _Harness();
      await tester.pumpWidget(h.widget);
      await _flushPlayer(tester);
      h.session.select('english-main');
      await _flushPlayer(tester);
      final controller = platform.controllers.single;
      controller.emitError(-1003, mainFrame: false);
      expect(h.player.failed, isFalse);
      controller.emitError(-1003);
      await tester.pump();
      expect(h.player.failed, isTrue);
      final loadCount = controller.documents.length;
      await tester.tap(find.text('Video unavailable · Retry'));
      await _flushPlayer(tester);
      expect(controller.documents.length, greaterThan(loadCount));
      expect(controller.documents.last, contains('autoplay:0'));
      expect(h.player.failed, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
  testWidgets('a hidden video stays hidden through a profile visit', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    h.session.toggle();
    await _flushPlayer(tester);
    h.key.currentState!.setRouteVisible(false);
    await _flushPlayer(tester);
    h.key.currentState!.setRouteVisible(true);
    await _flushPlayer(tester);
    expect(h.session.showVideo, isFalse);
    expect(controller.documents.last, isNot(contains('ChessVideo')));
    expect(h.player.failed, isFalse);
    // Hiding releases the native WebView instead of parking it blank, so the
    // hidden state holds no renderer; the profile visit created none either.
    expect(platform.controllers, hasLength(1));
    h.session.toggle();
    await _flushPlayer(tester);
    // Showing autoplays the selected YouTube stream in a fresh WebView.
    h.session.select('english-main');
    await _flushPlayer(tester);
    expect(platform.controllers, hasLength(2));
    final shown = platform.controllers.last;
    expect(shown.documents.last, contains('autoplay:1'));
    expect(shown.documents.last, contains('onAutoplayBlocked:'));
    expect(
      shown.documents.last,
      contains('ytPlayer.mute();ytPlayer.playVideo();'),
    );
    expect(controller.documents.last, isNot(contains('ChessVideo')));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(shown.documents.last, isNotEmpty);
    expect(shown.documents.last, isNot(contains('ChessVideo')));
    expect(tester.takeException(), isNull);
  });
  testWidgets('expanded YouTube keeps vertical gestures for settings', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final webView = find.byType(WebViewWidget);
    final revision = h.session.playerRevision;

    h.session.setExpanded(true);
    await _flushPlayer(tester);

    expect(
      tester.widget<WebViewWidget>(webView).gestureRecognizers.single.type,
      EagerGestureRecognizer,
    );
    expect(h.session.playerRevision, revision);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('inline players let the page scroll and carry mute', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    expect(controller.documents.last, contains('mute:0'));
    final webView = find.byType(WebViewWidget);
    expect(
      tester.widget<WebViewWidget>(webView).gestureRecognizers,
      eventVideoGestureRecognizers,
    );
    h.session.reportPlayback(true, h.session.playerRevision);
    controller.channel!.onMessageReceived(
      JavaScriptMessage(
        message:
            '{"type":"muted","revision":${h.session.playerRevision},"muted":true}',
      ),
    );
    expect(h.session.muted, isTrue);
    // Switching to the Twitch fixture carries the reported mute across.
    h.session.select('german');
    await _flushPlayer(tester);
    expect(controller.documents.last, contains('muted:true'));
    expect(controller.documents.last, contains('p.setMuted(true)'));
    expect(
      tester.widget<WebViewWidget>(webView).gestureRecognizers,
      eventVideoGestureRecognizers,
    );
    controller.channel!.onMessageReceived(
      JavaScriptMessage(
        message:
            '{"type":"muted","revision":${h.session.playerRevision},"muted":false}',
      ),
    );
    expect(h.session.muted, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('a dropped mute read never strands the player on black', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    expect(controller.documents.last, contains('ChessVideo'));
    // Quick chip taps: the switch's mute read lands mid-navigation and its
    // callback is lost. The next stream must still load.
    controller.dropMuteRead = true;
    h.session.select('german');
    await _flushPlayer(tester);
    await tester.pump(const Duration(seconds: 1));
    await _flushPlayer(tester);
    expect(controller.documents.last, contains('ChessVideo'));
    expect(controller.documents.last, contains('Twitch.Player'));
    expect(h.player.failed, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('returning from background resumes the live stream', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    h.session.reportPlayback(true, h.session.playerRevision);
    // Background the app: the document clears and playback stops.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _flushPlayer(tester);
    expect(h.session.playing, isFalse);
    expect(controller.documents.last, isNot(contains('ChessVideo')));
    // Returning reloads the live stream playing instead of paused. The
    // platform passes through hidden and inactive on the way back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _flushPlayer(tester);
    expect(h.session.playRequested, isTrue);
    expect(controller.documents.last, contains('autoplay:1'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('a notification-shade peek keeps the live stream', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    h.session.reportPlayback(true, h.session.playerRevision);
    final loads = controller.documents.length;
    // Pulling the Android notification shade down only takes window focus:
    // the app goes inactive and straight back to resumed, never paused.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _flushPlayer(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _flushPlayer(tester);
    await tester.pump(const Duration(seconds: 1));
    await _flushPlayer(tester);
    expect(controller.documents.last, contains('ChessVideo'));
    expect(controller.documents.length, loads);
    expect(h.session.playing, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets('Android picture-in-picture stops the hidden stream', (
    tester,
  ) async {
    Future<void> pip(bool on) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'com.chessever/pip',
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('onPipModeChanged', {'isInPip': on}),
        ),
        (_) {},
      );
      await _flushPlayer(tester);
    }

    final h = _Harness();
    await tester.pumpWidget(h.widget);
    await _flushPlayer(tester);
    h.session.select('english-main');
    await _flushPlayer(tester);
    final controller = platform.controllers.single;
    h.session.reportPlayback(true, h.session.playerRevision);
    // Home on a live board: the activity enters PiP and only pauses, so
    // Flutter stays `inactive`. The native PiP board covers the player.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _flushPlayer(tester);
    await pip(true);
    expect(h.session.foreground, isFalse);
    expect(h.session.playing, isFalse);
    expect(controller.documents.last, isNot(contains('ChessVideo')));
    // Expanding PiP back to the app continues the stream that was live,
    // whichever of the two signals arrives first.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _flushPlayer(tester);
    expect(h.session.foreground, isFalse);
    await pip(false);
    expect(h.session.foreground, isTrue);
    expect(h.session.playRequested, isTrue);
    expect(controller.documents.last, contains('ChessVideo'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets(
    'iOS: returning by the app icon resumes the stream while PiP stays open',
    (tester) async {
      Future<void> pip(bool on) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'com.chessever/pip',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('onPipModeChanged', {'isInPip': on}),
          ),
          (_) {},
        );
        await _flushPlayer(tester);
      }

      final h = _Harness();
      await tester.pumpWidget(h.widget);
      await _flushPlayer(tester);
      h.session.select('english-main');
      await _flushPlayer(tester);
      final controller = platform.controllers.single;
      h.session.reportPlayback(true, h.session.playerRevision);
      // Home: iOS backgrounds the app and opens the chess PiP window.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await pip(true);
      addTearDown(() => pip(false));
      expect(h.session.foreground, isFalse);
      expect(controller.documents.last, isNot(contains('ChessVideo')));
      // The app icon, not the PiP restore button: no "PiP closed" signal.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _flushPlayer(tester);
      expect(h.session.foreground, isTrue);
      expect(h.session.playRequested, isTrue);
      expect(controller.documents.last, contains('ChessVideo'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
