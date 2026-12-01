import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:chessever2/watch/core/watch_account.dart';
import 'package:chessever2/watch/core/watch_eval.dart';
import 'package:chessever2/watch/core/watch_repository.dart';
import 'package:chessever2/watch/ui/watch_board.dart';
import 'package:chessever2/watch/watch_app.dart';
import 'package:chessever2/watch/watch_controller.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_watchos/flutter_watchos.dart';
import 'package:flutter_watch_link/flutter_watch_link.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'watch_controller_test.dart' show FakeWatchLink;
import 'watch_live_test_support.dart';

/// App Store screenshots of the real watch app, rendered off-watch from a
/// recorded snapshot of the public production feed.
///
///   flutter test --dart-define=WATCH_STORE_SCREENSHOTS=true \
///     test/watch/watch_store_screenshots_test.dart
///
/// Responses are read from `build/watch-store/fixtures/<hash>`. A request
/// with no recording is listed in `build/watch-store/missing.tsv` (hash, URL);
/// `tool/watch_store_record.sh` fetches those with the public key, and the
/// next run renders them. Output: `build/watch-store/<size>/NN-name.png`.
/// Off by default, so the normal suite skips it.
const _enabled = bool.fromEnvironment('WATCH_STORE_SCREENSHOTS');

/// App Store Connect sizes, in points at 2x.
const _sizes = {
  'ultra-422x514': Size(211, 257),
  'series-416x496': Size(208, 248),
};

final _root = Directory('build/watch-store');
final _missing = <String, String>{};

String _hash(String text) {
  var h = 0xcbf29ce484222325;
  for (final unit in utf8.encode(text)) {
    h ^= unit;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

Uint8List? _recorded(String url) {
  final file = File('${_root.path}/fixtures/${_hash(url)}');
  if (file.existsSync()) return file.readAsBytesSync();
  _missing[_hash(url)] = url;
  return null;
}

class _ImageClient implements HttpClient {
  @override
  bool autoUncompress = false;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _ImageRequest(url);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ImageRequest implements HttpClientRequest {
  _ImageRequest(this.url);
  final Uri url;
  @override
  final HttpHeaders headers = _Headers();
  @override
  Future<HttpClientResponse> close() async =>
      _ImageResponse(_recorded(url.toString()));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  _ImageResponse(this.bytes);
  final Uint8List? bytes;
  @override
  int get statusCode => bytes == null ? 404 : 200;
  @override
  int get contentLength => bytes?.length ?? 0;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([if (bytes != null) bytes!]).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _fonts() async {
  final font = File('/System/Library/Fonts/SFCompact.ttf');
  if (!font.existsSync()) return;
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
    await loader.load();
  }
  final icons = FontLoader('packages/cupertino_icons/CupertinoIcons')
    ..addFont(
      rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
    );
  await icons.load();
}

const _key = Key('watch-store');

final _replay = MockClient((request) async {
  final body = _recorded(request.url.toString());
  return http.Response.bytes(
    body ?? utf8.encode('[]'),
    body == null ? 404 : 200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
});

Future<void> _settle(WidgetTester tester) async {
  // Network images decode outside fake time.
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> _shot(WidgetTester tester, String folder, String name) async {
  if (find.byType(WatchBoard).evaluate().isNotEmpty) {
    final context = tester.element(find.byType(WatchBoard).first);
    await tester.runAsync(
      () => Future.wait([
        for (final color in ['w', 'b'])
          for (final role in ['P', 'N', 'B', 'R', 'Q', 'K'])
            precacheImage(
              AssetImage(
                'packages/chessground/assets/piece_sets/cburnett/$color$role.webp',
              ),
              context,
            ),
      ]),
    );
  }
  await _settle(tester);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('${_root.path}/$folder/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    if (!_enabled) return;
    await _fonts();
  });

  tearDownAll(() {
    if (!_enabled) return;
    final file = File('${_root.path}/missing.tsv');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      _missing.entries.map((e) => '${e.key}\t${e.value}\n').join(),
    );
  });

  for (final MapEntry(key: folder, value: size) in _sizes.entries) {
    testWidgets('App Store screenshots, $folder', skip: !_enabled, (
      tester,
    ) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      debugNetworkImageHttpClientProvider = _ImageClient.new;
      WatchCrown.instance.debugAutoTick = false;
      SharedPreferences.setMockInitialValues({});
      final link = FakeWatchLink()
        ..context = const WatchAccount(
          revision: 1,
          userId: 'store',
          name: 'ChessEver',
          eventIds: [_event],
          playerNames: [],
          preferences: {'favorite_event_alerts': true},
        ).toJson();
      WatchLink.backendOverride = link;
      final evals = WatchEvalSource.shared;
      WatchEvalSource.shared = WatchEvalSource(
        client: _replay,
        apiKey: () => 'public',
      );
      addTearDown(() => WatchEvalSource.shared = evals);
      final controller = WatchController(
        repository: WatchRepository(
          apiKey: 'public',
          realtimeFactory: (_) => FakeWatchRealtime(),
          client: _replay,
        ),
      );
      await tester.runAsync(controller.initialize);
      await tester.pumpWidget(
        RepaintBoundary(
          key: _key,
          child: ChessEverWatchApp(controller: controller),
        ),
      );
      await _settle(tester);
      await _shot(tester, folder, '01-current');

      await tester.tap(find.text(_eventName).first);
      await tester.pumpAndSettle();
      await _settle(tester);
      final tile = find.byKey(const ValueKey('watch-board-$_game'));
      await tester.scrollUntilVisible(
        tile,
        60,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 400,
      );
      await tester.pumpAndSettle();

      // A game opens on its board alone; a touch opens the page.
      await tester.tap(
        find.descendant(of: tile, matching: find.byType(WatchBoard)),
      );
      await tester.pumpAndSettle();
      await _settle(tester);
      await _shot(tester, folder, '02-board');
      await tester.tapAt(tester.getCenter(find.byType(WatchBoard).last));
      await tester.pumpAndSettle();
      // Review the middlegame with the board's own arrow, a move a tap.
      final back = find.bySemanticsLabel('Previous move');
      for (var i = 0; i < _reviewBack; i++) {
        await tester.tap(back, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 120));
      }
      await tester.pumpAndSettle();
      await _settle(tester);
      await _shot(tester, folder, '03-review');
      // Back to the final position, then the details under the board.
      await tester.longPress(back, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.longPress(
        find.bySemanticsLabel('Next move'),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      final caption = find.byKey(const ValueKey('watch-game-caption'));
      await tester.scrollUntilVisible(
        caption,
        30,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(caption);
      await tester.pumpAndSettle();
      // Frame the players and the iPhone handoff whole: the first card sits
      // a gutter below the top edge, nothing half-cut above or below it.
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position;
      page.jumpTo(page.pixels + tester.getRect(caption).bottom + 2);
      await tester.pumpAndSettle();
      await _settle(tester);
      await _shot(tester, folder, '04-details');

      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(_secondName),
        60,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text(_secondName).first);
      await tester.pumpAndSettle();
      await _settle(tester);
      await _shot(tester, folder, '05-feed');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 7));
      controller.dispose();
      debugNetworkImageHttpClientProvider = null;
    });
  }
}

const _event = 'fide_world_chess_championship_2026';
const _eventName = 'FIDE World Chess Championship 2026';
const _game = 'q6Dz7E8d';
const _reviewBack = 24;
const _secondName = 'London Chess Classic 2026';
