import 'dart:async';
import 'dart:math';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';

typedef LiveRows = Map<String, LiveGameUpdate>;

/// What tells whether a game moved on, without its notation.
class LiveGameMark {
  const LiveGameMark({
    required this.gameId,
    this.status,
    this.lastMove,
    this.lastMoveTime,
  });

  factory LiveGameMark.fromRow(Map<String, dynamic> row) => LiveGameMark(
    gameId: row['id'] as String,
    status: row['status'] as String?,
    lastMove: row['last_move'] as String?,
    lastMoveTime: row['last_move_time'] as String?,
  );

  final String gameId;
  final String? status;
  final String? lastMove;
  final String? lastMoveTime;

  bool matches(LiveGameUpdate row) =>
      (status ?? '*') == (row.status ?? '*') &&
      (lastMove ?? '') == (row.lastMove ?? '') &&
      _time(lastMoveTime) == _time(row.lastMoveTime);
}

DateTime? _time(String? text) => text == null ? null : DateTime.tryParse(text);

bool _isFinished(LiveGameUpdate row) =>
    const {'1-0', '0-1', '1/2-1/2', '½-½'}.contains(row.status?.trim());

/// Finds the changes that Supabase Realtime lost.
///
/// Under load the feed drops changes for minutes and reports no error. Cards
/// and boards then stand on an old position, the clock runs down to zero and
/// jumps back with the next move, and a lost last move or result stays lost.
/// So when a running clock reaches zero, or an open stream falls silent, one
/// small read asks for every game on screen together. Only a game that moved
/// on is read in full, and that row goes into the same stream.
///
/// chessever_frontend_desktop follows the same rule with the same numbers;
/// change one and you change both. A healthy, busy page costs one small read
/// in five minutes, and no page more than one in ten seconds.
class LiveCatchUp {
  LiveCatchUp({
    required this.readMarks,
    required this.readRows,
    this.onFinalRow,
    bool Function()? isForeground,
    DateTime Function()? now,
    Random? random,
  }) : _isForeground = isForeground ?? (() => true),
       _now = now ?? DateTime.now,
       _random = random ?? Random();

  final Future<List<LiveGameMark>> Function(List<String> gameIds) readMarks;
  final Future<List<LiveGameUpdate>> Function(List<String> gameIds) readRows;

  /// A finished game's corrected row. Cards leave the stream with the result,
  /// so they get it this way.
  final void Function(LiveGameUpdate row)? onFinalRow;

  final bool Function() _isForeground;
  final DateTime Function() _now;
  final Random _random;

  /// The waits while nothing changes; every change starts again at the first.
  static const List<Duration> _quiet = [
    Duration(seconds: 25),
    Duration(seconds: 50),
    Duration(seconds: 100),
  ];
  static const Duration _sweep = Duration(minutes: 5);
  static const Duration _betweenLooks = Duration(seconds: 10);
  static const Duration _readLimit = Duration(seconds: 10);

  /// Older games without a result were abandoned or never closed.
  static const Duration _stillPlayed = Duration(hours: 3);
  static const int _maxIdsPerRead = 100;
  static const List<int> _reopenSeconds = [1, 3, 5, 10, 20, 40, 60];

  final Set<_Feed> _feeds = {};
  final Map<String, _FinalLook> _finals = {};
  DateTime? _lastLook;
  Timer? _timer;
  bool _looking = false;
  bool _disposed = false;

  /// [open]'s rows, with what the feed lost, and opened again when it closes.
  /// The library rejoins by itself after an error, but after one failed read
  /// it closes the stream for good.
  Stream<T> follow<T>({
    required Stream<T> Function() open,
    required LiveRows Function(T value) toRows,
    required T Function(LiveRows rows) fromRows,
  }) {
    late final StreamController<T> controller;
    late final _Feed feed;
    StreamSubscription<T>? source;
    Timer? retry;
    var failures = 0;
    var stopped = false;
    late void Function() connect;

    void reopen(DateTime openedAt) {
      if (stopped) return;
      if (_now().difference(openedAt) >= const Duration(seconds: 30)) {
        failures = 0;
      }
      final seconds = _reopenSeconds[min(failures, _reopenSeconds.length - 1)];
      failures++;
      final spread = 0.75 + _random.nextDouble() * 0.5;
      retry = Timer(
        Duration(milliseconds: (seconds * 1000 * spread).round()),
        connect,
      );
    }

    connect = () {
      if (stopped) return;
      if (!_isForeground()) {
        retry = Timer(const Duration(seconds: 10), connect);
        return;
      }
      final openedAt = _now();
      try {
        source = open().listen(
          (value) => feed.arrived(toRows(value)),
          onError: controller.addError,
          onDone: () => reopen(openedAt),
        );
      } catch (error, stackTrace) {
        controller.addError(error, stackTrace);
        reopen(openedAt);
      }
    };

    controller = StreamController<T>(
      onListen: () {
        feed = _Feed(this, (rows) => controller.add(fromRows(rows)));
        _feeds.add(feed);
        connect();
      },
      onCancel: () async {
        stopped = true;
        retry?.cancel();
        _feeds.remove(feed);
        _plan();
        await source?.cancel();
      },
    );
    return controller.stream;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _feeds.clear();
    _finals.clear();
  }

  Duration _wait(Duration least, [Duration? most]) {
    final spread = most == null ? least * 0.2 : most - least;
    return least + spread * _random.nextDouble();
  }

  void _lookAfterResult(LiveGameUpdate row) {
    _finals[row.gameId] = _FinalLook(
      row,
      _now().add(
        _wait(const Duration(seconds: 15), const Duration(seconds: 18)),
      ),
    );
  }

  void _plan() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _looking) return;
    DateTime? next;
    void consider(DateTime? at) {
      if (at != null && (next == null || at.isBefore(next!))) next = at;
    }

    for (final feed in _feeds) {
      consider(feed.dueAt);
    }
    for (final look in _finals.values) {
      consider(look.at);
    }
    if (next == null) return;
    final earliest = _lastLook?.add(_betweenLooks);
    if (earliest != null && next!.isBefore(earliest)) next = earliest;
    final wait = next!.difference(_now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      if (_isForeground()) {
        unawaited(_look());
      } else {
        // Nobody sees it. Returning to the app opens the streams anew.
        _timer = Timer(_quiet.first, _plan);
      }
    });
  }

  Future<void> _look() async {
    final now = _now();
    // What comes due in a moment shares this read.
    final soon = now.add(const Duration(seconds: 3));
    final feeds = [
      for (final feed in _feeds)
        if (feed.dueAt?.isAfter(soon) == false) feed,
    ];
    final finals = [
      for (final look in _finals.values)
        if (!look.at.isAfter(soon)) look,
    ];
    final ids = {
      for (final feed in feeds) ...feed.openIds,
      for (final look in finals) look.row.gameId,
    }.toList(growable: false);
    if (ids.isEmpty) return;

    _looking = true;
    _lastLook = now;
    final before = {for (final feed in _feeds) feed: Map.of(feed.revisions)};
    var repaired = const <String>{};
    try {
      final changed = <String>[];
      for (final part in _parts(ids)) {
        for (final mark in await readMarks(part).timeout(_readLimit)) {
          final known = [
            for (final feed in _feeds) ?feed.rows[mark.gameId],
            ?_finals[mark.gameId]?.row,
          ];
          if (known.any((row) => !mark.matches(row))) changed.add(mark.gameId);
        }
      }
      final rows = <String, LiveGameUpdate>{};
      for (final part in _parts(changed)) {
        for (final row in await readRows(part).timeout(_readLimit)) {
          rows[row.gameId] = row;
        }
      }
      if (_disposed) return;
      if (rows.isNotEmpty) {
        for (final feed in _feeds.toList()) {
          feed.repair(rows, before[feed]);
        }
      }
      for (final look in finals) {
        // A newer result asks for a look of its own.
        if (!identical(_finals[look.row.gameId], look)) continue;
        _finals.remove(look.row.gameId);
        final row = rows[look.row.gameId];
        if (row != null) onFinalRow?.call(row);
      }
      repaired = rows.keys.toSet();
    } catch (_) {
      // The next look tries again, later each time.
      for (final look in finals) {
        if (++look.failures >= 3) _finals.remove(look.row.gameId);
        look.at = _now().add(_wait(_quiet[min(look.failures - 1, 2)]));
      }
    } finally {
      _looking = false;
      for (final feed in feeds) {
        feed.looked(repaired);
      }
      _plan();
    }
  }

  static Iterable<List<String>> _parts(List<String> ids) sync* {
    for (var start = 0; start < ids.length; start += _maxIdsPerRead) {
      yield ids.sublist(start, min(start + _maxIdsPerRead, ids.length));
    }
  }
}

class _FinalLook {
  _FinalLook(this.row, this.at);

  final LiveGameUpdate row;
  DateTime at;
  int failures = 0;
}

/// A clock at zero, for the move it counts from.
class _ZeroLook {
  _ZeroLook(this.since, this.at);

  final DateTime since;
  DateTime at;
  int looks = 0;
}

class _Feed {
  _Feed(this._owner, this._emit);

  final LiveCatchUp _owner;
  final void Function(LiveRows rows) _emit;

  /// What the stream itself holds. It sends its whole list with every change.
  LiveRows _source = const {};

  /// The same with the repairs laid over it.
  LiveRows rows = const {};

  /// Repaired rows, each with the stream's own row at that time.
  final Map<String, ({LiveGameUpdate row, LiveGameUpdate? over})> _repairs = {};

  /// Counts a game's changes, so an answer older than one is dropped.
  final Map<String, int> revisions = {};
  final Map<String, _ZeroLook> _zeros = {};
  DateTime? _lastArrival;
  DateTime? _quietAt;
  DateTime? _sweepAt;
  DateTime? _soonAt;
  int _quietStep = 0;

  bool _isRunning(LiveGameUpdate row) {
    final moved = _time(row.lastMoveTime);
    return !_isFinished(row) &&
        moved != null &&
        _owner._now().difference(moved) < LiveCatchUp._stillPlayed;
  }

  bool get _hasRunning => rows.values.any(_isRunning);

  /// The games a look asks for: running ones, and those without a move yet.
  Iterable<String> get openIds => [
    for (final row in rows.values)
      if (_isRunning(row) || (!_isFinished(row) && row.lastMoveTime == null))
        row.gameId,
  ];

  DateTime? get dueAt {
    if (openIds.isEmpty) return null;
    DateTime? due;
    for (final at in [
      _quietAt,
      if (_hasRunning) ...[
        _sweepAt,
        _soonAt,
        for (final zero in _zeros.values) zero.at,
      ],
    ]) {
      if (at != null && (due == null || at.isBefore(due))) due = at;
    }
    return due;
  }

  void arrived(LiveRows next) {
    final now = _owner._now();
    final silentFor = _lastArrival == null
        ? null
        : now.difference(_lastArrival!);
    for (final entry in next.entries) {
      if (entry.value != _source[entry.key]) {
        revisions[entry.key] = (revisions[entry.key] ?? 0) + 1;
      }
    }
    final previous = rows;
    _source = next;
    rows = _withRepairs(next, now);
    _lastArrival = now;
    _quietStep = 0;
    _sweepAt ??= now.add(_owner._wait(LiveCatchUp._sweep));
    // An outage ends with one game; what the others missed stays missing.
    if (silentFor != null &&
        silentFor >= LiveCatchUp._quiet.first &&
        openIds.length > 1) {
      _lookSoon(now);
    }
    _settle(previous, now);
  }

  LiveRows _withRepairs(LiveRows next, DateTime now) {
    if (_repairs.isEmpty) return next;
    final merged = Map.of(next);
    for (final MapEntry(key: id, value: repair) in _repairs.entries.toList()) {
      final own = next[id];
      if (own == null) {
        _repairs.remove(id);
      } else if (own == repair.over) {
        merged[id] = repair.row;
      } else if (_isOlder(own, repair.row)) {
        // Late news or a move taken back: the server knows which.
        merged[id] = repair.row;
        _repairs[id] = (row: repair.row, over: own);
        _lookSoon(now);
      } else {
        _repairs.remove(id);
      }
    }
    return merged;
  }

  static bool _isOlder(LiveGameUpdate row, LiveGameUpdate than) {
    final time = _time(row.lastMoveTime);
    final other = _time(than.lastMoveTime);
    if (time == null || other == null) return time == null && other != null;
    return time.isBefore(other) ||
        (time == other && !_isFinished(row) && _isFinished(than));
  }

  void _lookSoon(DateTime now) => _soonAt ??= now.add(
    _owner._wait(const Duration(seconds: 2), const Duration(seconds: 5)),
  );

  /// The rows the server gave for games that moved on without the stream.
  void repair(LiveRows found, Map<String, int>? before) {
    final merged = Map.of(rows);
    for (final row in found.values) {
      final shown = rows[row.gameId];
      if (shown == null || shown == row) continue;
      if (before == null || before[row.gameId] != revisions[row.gameId]) {
        continue;
      }
      merged[row.gameId] = row;
      _repairs[row.gameId] = (row: row, over: _source[row.gameId]);
    }
    if (merged.entries.every((entry) => rows[entry.key] == entry.value)) return;
    final previous = rows;
    rows = merged;
    _settle(previous, _owner._now());
  }

  void _settle(LiveRows previous, DateTime now) {
    for (final row in rows.values) {
      final earlier = previous[row.gameId];
      if (earlier != null && !_isFinished(earlier) && _isFinished(row)) {
        _owner._lookAfterResult(row);
      }
    }
    _quietAt = now.add(_owner._wait(LiveCatchUp._quiet[_hasRunning ? 0 : 2]));
    _planZeros(now);
    _emit(rows);
    _owner._plan();
  }

  void _planZeros(DateTime now) {
    _zeros.removeWhere((id, _) => rows[id] == null || !_isRunning(rows[id]!));
    for (final row in rows.values) {
      if (!_isRunning(row)) continue;
      final moved = _time(row.lastMoveTime)!;
      if (_zeros[row.gameId]?.since == moved) continue;
      final clock = switch (row.fen?.split(' ').elementAtOrNull(1)) {
        'w' => row.lastClockWhite,
        'b' => row.lastClockBlack,
        _ => null,
      };
      if (clock == null) {
        _zeros.remove(row.gameId);
        continue;
      }
      final zero = moved.add(Duration(seconds: clock.round()));
      _zeros[row.gameId] = _ZeroLook(
        moved,
        (zero.isBefore(now) ? now : zero).add(
          _owner._wait(const Duration(seconds: 1), const Duration(seconds: 4)),
        ),
      );
    }
  }

  /// After a look that this stream was due for.
  void looked(Set<String> repaired) {
    final now = _owner._now();
    _soonAt = null;
    _sweepAt = now.add(_owner._wait(LiveCatchUp._sweep));
    final found = rows.keys.any(repaired.contains);
    _quietStep = found ? 0 : min(_quietStep + 1, 2);
    _quietAt = now.add(
      _owner._wait(LiveCatchUp._quiet[_hasRunning ? _quietStep : 2]),
    );
    for (final zero in _zeros.values) {
      if (zero.at.isAfter(now)) continue;
      zero.at = now.add(_owner._wait(LiveCatchUp._quiet[min(zero.looks, 2)]));
      zero.looks++;
    }
  }
}
