import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'perf/board_drags.dart';
import 'perf/event_grid.dart';
import 'perf/frame_report.dart';

// Trace runs record widget build events, so their frames are slower and never
// belong in the timing cohort. The launcher keeps the two modes apart.
const _diagnostic = bool.fromEnvironment('PERF_TRACE');

// Mirrors ChessBoardScreenNotifierNew._pvApplyInterval. The app draws a
// search's first burst at once and then the newest one on a trailing timer.
// This drops bursts inside the interval instead: the same peak rate, no timer.
const _pvApplyInterval = Duration(milliseconds: 90);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'ChessEver physical device profile',
    (tester) async {
      if (!kProfileMode ||
          !(Platform.isAndroid || Platform.isIOS) ||
          !const bool.fromEnvironment('PERF_PHYSICAL')) {
        fail('Use the physical-device launcher in tool/mobile_perf.py.');
      }
      await ChessgroundPieceImageCache.ensurePieceSetLoaded(PieceSet.cburnett);
      final replay = EventReplay();
      try {
        await tester.pumpWidget(replay.grid());
        await tester.pump(const Duration(seconds: 1));
        final first = find.byKey(const ValueKey('grid_game_grid-0'));
        final secondRow = find.byKey(const ValueKey('grid_game_grid-2'));
        final pitch =
            tester.getTopLeft(secondRow).dy - tester.getTopLeft(first).dy;
        final scroll = Scrollable.of(tester.element(first)).position;
        expect(pitch, greaterThan(0));
        await _capture(binding, tester, 'scroll200', () async {
          // scrollTo(index: 99) would skip the middle via a second list.
          await scroll.animateTo(
            pitch * 99,
            duration: const Duration(seconds: 20),
            curve: Curves.linear,
          );
        });
        expect(
          replay.positions.itemPositions.value.any(
            (p) =>
                p.index == 99 &&
                p.itemLeadingEdge < 1 &&
                p.itemTrailingEdge > 0,
          ),
          isTrue,
        );
        scroll.jumpTo(0);
        await tester.pump(const Duration(seconds: 1));
        expect(first, findsOneWidget);
        await _capture(binding, tester, 'broadcast', () async {
          for (var i = 0; i < replay.updates.length; i++) {
            replay.send(i);
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        });
        expect(
          tester.widget<GridChessBoardFromFENNew>(first).gamesTourModel.fen,
          replay.updates.last.fen,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await replay.close();
      }

      final board = DragSession();
      final engine = StockfishSingleton();
      var bursts = 0;
      final searches = <Future<void>>[];
      final interval = Stopwatch()..start();
      try {
        await engine.warmUp();
        await tester.pumpWidget(board.view());
        board.onPosition = (fen) {
          var first = true;
          searches.add(
            engine
                .evaluatePosition(
                  fen,
                  searchDuration: const Duration(milliseconds: 500),
                  multiPV: 3,
                  allowCache: false,
                  isCurrentPosition: true,
                  ownerId: 'profile-drags',
                  onPvUpdate: (pvs, depth) {
                    if (board.controller.fen != fen ||
                        pvs.isEmpty ||
                        (!first && interval.elapsed < _pvApplyInterval)) {
                      return;
                    }
                    first = false;
                    interval.reset();
                    bursts++;
                    board.lines.value = normalizeStockfishPvsToWhitePerspective(
                      pvs,
                      fen,
                    );
                  },
                )
                .then<void>((_) {}),
          );
        };
        await tester.pump(const Duration(milliseconds: 500));
        await _capture(binding, tester, 'dragEngine', () => board.play(tester));
        expect(
          bursts,
          greaterThan(0),
          reason: 'No Stockfish output during interaction',
        );
        binding.reportData!['engineBursts'] = bursts;
        await Future.wait(searches).timeout(const Duration(seconds: 15));
      } finally {
        await engine.disposeAsync();
        await tester.pumpWidget(const SizedBox.shrink());
        board.dispose();
      }
    },
    semanticsEnabled: false,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

Future<void> _capture(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  String key,
  Future<void> Function() action,
) async {
  final dispatcher = binding.platformDispatcher;
  final frames = <FrameTiming>[];
  final delivered = Completer<void>();
  int? last;
  void collect(List<FrameTiming> batch) {
    frames.addAll(batch);
    if (last != null &&
        !delivered.isCompleted &&
        batch.any((f) => f.frameNumber >= last!)) {
      delivered.complete();
    }
  }

  // Callbacks are batched. Delimit by engine frame numbers, not receipt time.
  binding.addTimingsCallback(collect);
  try {
    await tester.pump();
    final after = dispatcher.frameData.frameNumber;
    final hz = tester.view.display.refreshRate;
    final before = ProcessInfo.currentRss;
    if (_diagnostic) {
      final previous = debugProfileBuildsEnabled;
      debugProfileBuildsEnabled = true;
      try {
        await binding.traceAction(action, reportKey: '${key}Timeline');
      } finally {
        debugProfileBuildsEnabled = previous;
      }
    } else {
      await action();
    }
    await tester.pump();
    last = dispatcher.frameData.frameNumber;
    final rss = ProcessInfo.currentRss;
    if (!frames.any((f) => f.frameNumber >= last!)) {
      await delivered.future.timeout(const Duration(seconds: 5));
    }
    final data = frameReport(frames, after: after, through: last, hz: hz);
    expect(data['sumMs'], isNotNull, reason: '$key: fewer than 100 frames');
    data.addAll({
      'rssStartBytes': before,
      'rssEndBytes': rss,
      'diagnostic': _diagnostic,
      'displayHzEnd': tester.view.display.refreshRate,
    });
    (binding.reportData ??= {})[key] = data;
    debugPrint('MOBILE_PERF $key ${jsonEncode({...data}..remove('samples'))}');
  } finally {
    binding.removeTimingsCallback(collect);
  }
}
