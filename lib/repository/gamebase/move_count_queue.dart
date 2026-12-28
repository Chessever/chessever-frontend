import 'dart:async';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A newer position took this question's place before it was sent.
class MoveCountSuperseded implements Exception {
  const MoveCountSuperseded();
}

/// The one way to the server for move counts by position.
///
/// A count deep in a game can hold a database connection for many seconds,
/// and the server finishes it even when nobody waits any more. So the app has
/// one count on its way. Meanwhile only the newest position of an Explorer
/// waits; those stepped over are never asked.
///
/// Desktop has the same queue (`move_count_queue.dart`), with Toby's labels
/// and a replaying board besides.
class MoveCountQueue {
  /// How long a position must stand still before it is asked about.
  static const Duration rest = Duration(milliseconds: 400);

  /// A count slower than this no longer holds up the next one.
  static const Duration patience = Duration(seconds: 10);

  /// A report has given up on an answer by then.
  static const Duration _reportPatience = Duration(seconds: 12);

  bool _chosen = false;

  /// The reader picked the next move in the table, rather than stepping.
  void moveChosen() => _chosen = true;

  bool takeChosen() {
    final chosen = _chosen;
    _chosen = false;
    return chosen;
  }

  /// By Explorer, the latest to ask last. There can be two: the one beside a
  /// board, and the Explorer screen on top of it.
  final Map<Object, _Ask> _newest = {};

  /// A game report's questions: every answer is needed, after everything a
  /// reader is waiting for.
  final List<_Ask> _inOrder = [];

  /// On the wire, also when slower than [patience].
  final Map<String, _Ask> _sent = {};
  _Ask? _running;
  Timer? _patience;
  bool _disposed = false;

  /// Asks for [explorer], whose earlier position gives way, or for a game
  /// report without one.
  Future<GamebaseResponse> ask({
    Object? explorer,
    required String fen,
    List<String> moves = const [],
    String filters = '',
    required Future<GamebaseResponse> Function() send,
  }) {
    final key = '$fen|${moves.join(' ')}|$filters';
    if (explorer != null) withdraw(explorer);
    if (_sent[key] case final sent?) return sent.answer.future;
    final ask =
        _newest.values.where((ask) => ask.key == key).firstOrNull ??
        _Ask(key, send);
    if (explorer == null) {
      _inOrder.add(ask);
    } else {
      _newest[explorer] = ask;
    }
    _next();
    return ask.answer.future;
  }

  /// The position [explorer] waits for is no longer of interest. A count
  /// already on its way is left to finish.
  void withdraw(Object explorer) {
    final ask = _newest.remove(explorer);
    if (ask == null || _newest.containsValue(ask) || _inOrder.contains(ask)) {
      return;
    }
    ask.drop();
  }

  void _next() {
    if (_disposed) return;
    while (_inOrder.isNotEmpty &&
        _inOrder.first.waited.elapsed > _reportPatience) {
      final late = _inOrder.removeAt(0);
      if (!_newest.containsValue(late)) late.drop();
    }
    final ask = _newest.values.lastOrNull ?? _inOrder.firstOrNull;
    if (ask == null) return;
    if (_running case final running?) {
      _patience ??= Timer(patience - running.sentFor.elapsed, () {
        _patience = null;
        _running = null;
        _next();
      });
      return;
    }
    _newest.removeWhere((_, waiting) => identical(waiting, ask));
    _inOrder.remove(ask);
    unawaited(_send(ask));
  }

  Future<void> _send(_Ask ask) async {
    _running = _sent[ask.key] = ask;
    ask.sentFor.start();
    try {
      ask.answer.complete(await ask.send());
    } catch (error, stack) {
      ask.answer.completeError(error, stack);
    } finally {
      if (identical(_sent[ask.key], ask)) _sent.remove(ask.key);
      if (identical(_running, ask)) {
        _patience?.cancel();
        _patience = null;
        _running = null;
        _next();
      }
    }
  }

  void dispose() {
    _disposed = true;
    _patience?.cancel();
  }
}

class _Ask {
  _Ask(this.key, this.send) {
    // Whoever asked may be gone by the time it ends.
    answer.future.ignore();
  }

  final String key;
  final Future<GamebaseResponse> Function() send;
  final Completer<GamebaseResponse> answer = Completer();
  final Stopwatch waited = Stopwatch()..start();
  final Stopwatch sentFor = Stopwatch();

  void drop() => answer.completeError(const MoveCountSuperseded());
}

/// One for the whole app.
final moveCountQueueProvider = Provider<MoveCountQueue>((ref) {
  final queue = MoveCountQueue();
  ref.onDispose(queue.dispose);
  return queue;
});
