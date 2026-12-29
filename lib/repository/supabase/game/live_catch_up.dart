import 'dart:async';
import 'dart:math';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:clock/clock.dart';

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
/// A healthy, busy page costs one small read in five minutes, and no page
/// more than one in ten seconds. docs/agents/clocks-and-ratings.md names the
/// other copies of this rule; their numbers are the same.
class LiveCatchUp {
  LiveCatchUp({
    required this.readMarks,
    required this.readRows,
    this.onFinalRow,
    this.isCovered,
    bool Function()? isForeground,
    DateTime Function()? now,
    Random? random,
  }) : _isForeground = isForeground ?? (() => true),
       _phoneTime = now ?? DateTime.now,
       _random = random ?? Random();

  final Future<List<LiveGameMark>> Function(List<String> gameIds) readMarks;
  final Future<List<LiveGameUpdate>> Function(List<String> gameIds) readRows;

  /// A finished game's corrected row, and the status it corrects. Cards leave
  /// the stream with the result, so they get it this way.
  final void Function(LiveGameUpdate row, String? status)? onFinalRow;

  /// Whether the cards read this game from the database anyway
  /// (`LiveRoundRows`). Only streams that feed nothing but cards ask it.
  final bool Function(String gameId)? isCovered;

  final bool Function() _isForeground;
  final DateTime Function() _phoneTime;
  final Random _random;

  /// Counts the waits. The phone's time of day can jump, this cannot.
  final Stopwatch _running = clock.stopwatch()..start();
  Duration get _elapsed => _running.elapsed;

  /// How far the phone's time was past the last moves that just came in: a few
  /// seconds of delay, or more when its clock is fast.
  final List<Duration> _behindMoves = [];

  /// The server's time as far as the moves tell. A phone with a wrong clock
  /// would see every chess clock at zero, or no game as running.
  DateTime _now() {
    var ahead = Duration.zero;
    if (_behindMoves.isNotEmpty) {
      // The middle one: a late change or a wrong time in the feed is an exception.
      ahead = ([..._behindMoves]..sort())[_behindMoves.length ~/ 2];
    }
    return _phoneTime().subtract(ahead);
  }

  void _noteMove(LiveGameUpdate row) {
    final moved = _time(row.lastMoveTime);
    if (moved == null) return;
    _behindMoves.add(_phoneTime().difference(moved));
    if (_behindMoves.length > 9) _behindMoves.removeAt(0);
  }

  /// The waits while nothing changes; every change starts again at the first.
  static const List<Duration> _quiet = [
    Duration(seconds: 25),
    Duration(seconds: 50),
    Duration(seconds: 100),
  ];

  /// The first one spreads widely: every reader loses the feed in the same
  /// second.
  Duration _quietWait(int step) =>
      step == 0 ? _wait(_quiet[0], _quiet[1]) : _wait(_quiet[min(step, 2)]);
  static const Duration _sweep = Duration(minutes: 5);
  static const Duration _betweenLooks = Duration(seconds: 10);
  static const Duration _readLimit = Duration(seconds: 10);

  /// Older games without a result were abandoned or never closed.
  static const Duration _stillPlayed = Duration(hours: 3);
  static const int _maxIdsPerRead = 100;
  static const List<int> _reopenSeconds = [1, 3, 5, 10, 20, 40, 60];

  final Set<_Feed> _feeds = {};
  final Map<String, _FinalLook> _finals = {};
  Duration? _lastLook;
  Timer? _timer;
  bool _looking = false;
  bool _disposed = false;

  /// [open]'s rows, with what the feed lost, and opened again when it closes.
  /// The library rejoins by itself after an error, but after one failed read
  /// it closes the stream for good.
  ///
  /// [onlyCards] leaves games out that [isCovered]. An open board needs the
  /// moves too, so its stream is always looked after.
  Stream<T> follow<T>({
    required Stream<T> Function() open,
    required LiveRows Function(T value) toRows,
    required T Function(LiveRows rows) fromRows,
    bool onlyCards = false,
  }) {
    late final StreamController<T> controller;
    late final _Feed feed;
    StreamSubscription<T>? source;
    Timer? retry;
    var failures = 0;
    var stopped = false;
    late void Function() connect;

    void reopen(Duration openedAt) {
      if (stopped) return;
      if (_elapsed - openedAt >= const Duration(seconds: 30)) {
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
      final openedAt = _elapsed;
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
        feed = _Feed(
          this,
          (rows) => controller.add(fromRows(rows)),
          onlyCards: onlyCards,
        );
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

  /// Games that have a move, as another read saw them. A stream that still
  /// shows only their pairing lost the beginning of the round.
  void noteBegun(Iterable<String> gameIds) {
    for (final feed in _feeds) {
      feed.noteBegun(gameIds);
    }
    _plan();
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
      _elapsed +
          _wait(const Duration(seconds: 15), const Duration(seconds: 18)),
    );
  }

  void _plan() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _looking) return;
    final due = [
      for (final feed in _feeds) ?feed.dueAt,
      for (final look in _finals.values) look.at,
    ];
    if (due.isEmpty) return;
    var next = due.reduce((a, b) => a < b ? a : b);
    final last = _lastLook;
    if (last != null && next < last + _betweenLooks)
      next = last + _betweenLooks;
    final wait = next - _elapsed;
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
    // What comes due in a moment shares this read.
    final soon = _elapsed + const Duration(seconds: 3);
    final feeds = [
      for (final feed in _feeds)
        if (feed.dueAt case final at?
            when at <= soon && feed.openIds.isNotEmpty)
          feed,
    ];
    final finals = [
      for (final look in _finals.values)
        if (look.at <= soon) look,
    ];
    final ids = {
      for (final feed in feeds) ...feed.openIds,
      for (final look in finals) look.row.gameId,
    }.toList(growable: false);
    if (ids.isEmpty) {
      // A game can stop counting as running between the plan and now, or the
      // cards read it themselves; that can end at any time, for all readers
      // at once. Never without a pause: this must not turn in circles.
      _timer = Timer(_wait(_betweenLooks, _betweenLooks * 2), _plan);
      return;
    }

    _looking = true;
    _lastLook = _elapsed;
    final before = {for (final feed in _feeds) feed: Map.of(feed.revisions)};
    var repaired = const <String>{};
    var answered = false;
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
        if (row != null) onFinalRow?.call(row, look.row.status);
      }
      repaired = rows.keys.toSet();
      answered = true;
    } catch (_) {
      // The next look tries again, later each time.
      for (final look in finals) {
        if (++look.failures >= 3) _finals.remove(look.row.gameId);
        look.at = _elapsed + _wait(_quiet[min(look.failures - 1, 2)]);
      }
    } finally {
      _looking = false;
      for (final feed in feeds) {
        feed.looked(repaired, answered ? before[feed] : null, ids);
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
  Duration at;
  int failures = 0;
}

/// A clock at zero, for the move it counts from.
class _ZeroLook {
  _ZeroLook(this.since, this.at);

  final DateTime since;
  Duration at;
  int looks = 0;
}

class _Feed {
  _Feed(this._owner, this._emit, {required this.onlyCards});

  final LiveCatchUp _owner;
  final void Function(LiveRows rows) _emit;
  final bool onlyCards;

  /// What the stream itself holds. It sends its whole list with every change.
  LiveRows _source = const {};

  /// The same with the repairs laid over it.
  LiveRows rows = const {};

  /// Repaired rows, each with the stream's own row at that time.
  final Map<String, ({LiveGameUpdate row, LiveGameUpdate? over})> _repairs = {};

  /// Counts a game's changes, so an answer older than one is dropped.
  final Map<String, int> revisions = {};
  final Map<String, _ZeroLook> _zeros = {};

  /// Games to ask for whatever else is running: those whose own news is older
  /// than their repair (late news, a move taken back or a game reopened; the
  /// repair stays until the server says which), and those said to have begun.
  final Set<String> _doubted = {};
  Duration? _lastArrival;
  Duration? _quietAt;
  Duration? _sweepAt;
  Duration? _soonAt;
  int _quietStep = 0;

  bool _isRunning(LiveGameUpdate row) {
    final moved = _time(row.lastMoveTime);
    return !_isFinished(row) &&
        moved != null &&
        _owner._now().difference(moved) < LiveCatchUp._stillPlayed;
  }

  bool get _hasRunning => rows.values.any(_isRunning);

  /// The games a look asks for: running ones with those about to begin, and
  /// doubted ones. A page of pairings or results alone asks for nothing.
  Iterable<String> get openIds => {
    if (_hasRunning)
      for (final row in rows.values)
        if (_isRunning(row) || (!_isFinished(row) && row.lastMoveTime == null))
          row.gameId,
    ..._doubted,
  }.where((id) => !onlyCards || !(_owner.isCovered?.call(id) ?? false));

  Duration? get dueAt {
    final running = _hasRunning;
    final due = [
      if (running || _doubted.isNotEmpty) ?_soonAt,
      if (running) ...[
        ?_quietAt,
        ?_sweepAt,
        for (final zero in _zeros.values) zero.at,
      ],
    ];
    return due.isEmpty ? null : due.reduce((a, b) => a < b ? a : b);
  }

  void arrived(LiveRows next) {
    final now = _owner._elapsed;
    final silentFor = _lastArrival == null ? null : now - _lastArrival!;
    for (final MapEntry(key: id, value: row) in next.entries) {
      final known = _source[id];
      if (row == known) continue;
      revisions[id] = (revisions[id] ?? 0) + 1;
      if (known != null && row.lastMoveTime != known.lastMoveTime) {
        _owner._noteMove(row);
      }
    }
    final previous = rows;
    _source = next;
    rows = _withRepairs(next);
    _lastArrival = now;
    _quietStep = 0;
    _sweepAt ??= now + _owner._wait(LiveCatchUp._sweep);
    // An outage ends with one game; what the others missed stays missing.
    if (silentFor != null &&
        silentFor >= LiveCatchUp._quiet.first &&
        openIds.length > 1) {
      _lookSoon();
    }
    _settle(previous);
  }

  LiveRows _withRepairs(LiveRows next) {
    if (_repairs.isEmpty) return next;
    final merged = Map.of(next);
    for (final MapEntry(key: id, value: repair) in _repairs.entries.toList()) {
      final own = next[id];
      if (own == null) {
        _repairs.remove(id);
        _doubted.remove(id);
      } else if (own == repair.over) {
        merged[id] = repair.row;
      } else if (_isOlder(own, repair.row)) {
        merged[id] = repair.row;
        _repairs[id] = (row: repair.row, over: own);
        _doubted.add(id);
        _lookSoon();
      } else {
        _repairs.remove(id);
        _doubted.remove(id);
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

  void noteBegun(Iterable<String> gameIds) {
    for (final id in gameIds) {
      final row = rows[id];
      if (row == null || row.lastMoveTime != null || _isFinished(row)) continue;
      _doubted.add(id);
      _lookSoon();
    }
  }

  void _lookSoon() => _soonAt ??=
      _owner._elapsed +
      _owner._wait(const Duration(seconds: 2), const Duration(seconds: 5));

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
    _settle(previous);
  }

  void _settle(LiveRows previous) {
    for (final row in rows.values) {
      final earlier = previous[row.gameId];
      // A result that brings a move is the whole row. One without can have
      // come before the last move.
      if (earlier != null &&
          !_isFinished(earlier) &&
          _isFinished(row) &&
          earlier.lastMove == row.lastMove &&
          _time(earlier.lastMoveTime) == _time(row.lastMoveTime)) {
        _owner._lookAfterResult(row);
      }
    }
    _quietAt = _owner._elapsed + _owner._quietWait(0);
    _planZeros(opened: previous.isEmpty);
    _emit(rows);
    _owner._plan();
  }

  void _planZeros({required bool opened}) {
    final now = _owner._now();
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
      final left = moved.add(Duration(seconds: clock.round())).difference(now);
      _zeros[row.gameId] = _ZeroLook(
        moved,
        _owner._elapsed +
            (left.isNegative ? Duration.zero : left) +
            // Rows that just came from the server know nothing newer. In fast
            // games a clock often touches zero just before the move arrives.
            (opened && left.isNegative
                ? _owner._quietWait(0)
                : _owner._wait(
                    const Duration(seconds: 10),
                    const Duration(seconds: 20),
                  )),
      );
    }
  }

  /// After a look that this stream was due for.
  void looked(
    Set<String> repaired,
    Map<String, int>? answered,
    List<String> asked,
  ) {
    final now = _owner._elapsed;
    _soonAt = null;
    _doubted.removeWhere(
      (id) => asked.contains(id) && answered?[id] == revisions[id],
    );
    _sweepAt = now + _owner._wait(LiveCatchUp._sweep);
    // One find proves the feed broken for every game of this look.
    final found = repaired.isNotEmpty;
    _quietStep = found ? 0 : min(_quietStep + 1, 2);
    _quietAt = now + _owner._quietWait(_quietStep);
    // Not answered, or doubted anew meanwhile.
    if (_doubted.isNotEmpty) _soonAt = _quietAt;
    for (final zero in _zeros.values) {
      if (zero.at > now) continue;
      if (found) zero.looks = 0;
      zero.at = now + _owner._quietWait(zero.looks);
      zero.looks++;
    }
  }
}
