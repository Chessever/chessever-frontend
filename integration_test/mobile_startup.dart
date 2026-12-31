// A standalone --profile entry point. Do not install the integration binding:
// this route must keep the app's Sentry binding, splash and normal SDK setup.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io';

import 'package:chessever2/main.dart' as app;
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_list_view.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

const _event = String.fromEnvironment('PERF_EVENT_ID');

void main() {
  final clock = Stopwatch()..start();
  if (!kProfileMode ||
      !(Platform.isIOS || Platform.isAndroid) ||
      !const bool.fromEnvironment('PERF_PHYSICAL') ||
      _event.isEmpty) {
    throw StateError(
      'Use tool/mobile_perf.py startup on a dedicated physical phone or tablet',
    );
  }
  unawaited(app.main());
  final binding = WidgetsBinding.instance;
  final metrics = <String, int>{};
  void mark(String key) {
    metrics[key] = clock.elapsedMicroseconds;
    dev.Timeline.instantSync('ChessEver.$key');
  }

  // The observer runs on the UI thread inside the window it measures. Report
  // its own cost so a change in the walk is not read as a change in the app.
  final observer = Stopwatch();
  var observedFrames = 0;
  void report(String outcome) {
    metrics['observerUs'] = observer.elapsedMicroseconds;
    metrics['observerFrames'] = observedFrames;
    debugPrint('MOBILE_STARTUP $outcome ${jsonEncode(metrics)}');
  }

  var stopped = false;
  final deadline = Timer(const Duration(seconds: 60), () {
    stopped = true;
    report('incomplete');
  });

  void observe(Duration _) {
    if (stopped) return;
    observer.start();
    observedFrames++;
    EventCard? target;
    var foundGame = false;
    void visit(Element element) {
      if (foundGame || target != null) return;
      final w = element.widget;
      if (!metrics.containsKey('openEventUs')) {
        if (w is EventCard &&
            (w.heroTagSuffix?.startsWith('_foryou') ?? false) &&
            w.onTap != null &&
            _visible(element)) {
          if (!metrics.containsKey('homeUs')) mark('homeUs');
          if (w.tourEventCardModel.id == _event) target = w;
        }
      } else if ((w is GameCardWrapperWidget ||
              w is GridGameCardWrapperWidget) &&
          element.findAncestorWidgetOfExactType<GamesListView>() != null &&
          _visible(element)) {
        foundGame = true;
        return;
      }
      element.visitChildElements(visit);
    }

    binding.rootElement?.visitChildElements(visit);
    observer.stop();
    if (foundGame) {
      mark('eventUs');
      metrics['eventLatencyUs'] = metrics['eventUs']! - metrics['openEventUs']!;
      deadline.cancel();
      report('complete');
      return;
    }
    if (target != null) {
      // Invoke only the matched public event's navigation callback. Never tap
      // an arbitrary position (it could be a star, an ad or a permission).
      mark('openEventUs');
      target!.onTap!();
    }
    binding.addPostFrameCallback(observe);
  }

  unawaited(
    binding.waitUntilFirstFrameRasterized.then((_) {
      mark('firstRasterNotificationUs');
      // A warm launch may already have content and no more scheduled frames.
      observe(Duration.zero);
    }),
  );
}

bool _visible(Element element) {
  final box = element.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) {
    return false;
  }
  final point = box.localToGlobal(box.size.center(Offset.zero));
  final hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(hit, point, View.of(element).viewId);
  return hit.path.any((e) => identical(e.target, box));
}
