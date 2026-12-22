import 'package:flutter/widgets.dart';

/// What a restart into a patch (`ShorebirdPatchGate`) must never cut off and
/// the route on screen cannot tell: a store purchase, a sign-in, a system
/// file picker, a running download, picture-in-picture.
class RestartSafety {
  RestartSafety._();

  /// A fresh registry, for tests.
  @visibleForTesting
  factory RestartSafety.test() => RestartSafety._();

  static final RestartSafety instance = RestartSafety._();

  /// Work whose future never completes stops counting after this long, so a
  /// lost callback cannot hold patches back for the life of the process.
  static const holdLimit = Duration(minutes: 15);

  final Map<Object, DateTime> _holds = {};
  final Set<bool Function()> _checks = {};
  final Map<Route<dynamic>, BoardRestartInfo> _boards = {};

  /// Runs [work]; the app does not restart itself until it is done.
  Future<T> during<T>(Future<T> Function() work) async {
    final token = Object();
    _holds[token] = DateTime.now();
    try {
      return await work();
    } finally {
      _holds.remove(token);
    }
  }

  /// [busy] is asked before every restart. Returns its remover.
  VoidCallback addCheck(bool Function() busy) {
    _checks.add(busy);
    return () => _checks.remove(busy);
  }

  /// A board standing on [route]; null [info] when it leaves.
  void setBoard(Route<dynamic>? route, BoardRestartInfo? info) {
    if (route == null) return;
    if (info == null) {
      _boards.remove(route);
    } else {
      _boards[route] = info;
    }
  }

  BoardRestartInfo? board(Route<dynamic>? route) => _boards[route];

  /// Whether something is running, or unsaved on an open board, that a
  /// restart would lose. A check that throws counts as busy.
  bool get busy {
    final now = DateTime.now();
    if (_holds.values.any((at) => now.difference(at) < holdLimit)) return true;
    // Any board in the stack: another page may cover the one with the work.
    final boards = _boards.values.map((board) => board.hasUnsavedWork);
    for (final check in [..._checks, ...boards]) {
      try {
        if (check()) return true;
      } catch (_) {
        return true;
      }
    }
    return false;
  }
}

/// What a board tells a restart.
class BoardRestartInfo {
  const BoardRestartInfo({required this.hasUnsavedWork, required this.link});

  final bool Function() hasUnsavedWork;

  /// The link that opens this game again; null when it has none.
  final Uri? Function() link;
}
