import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show liveGameCardsPausedProvider, shouldStreamProvider;
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever2/utils/pgn_link_rebrand.dart' show kChesseverHost;
import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// A round's games by id, and when the server read them.
typedef LiveRoundAnswer = ({DateTime? at, Map<String, LiveGameUpdate> rows});

/// Reads one round; null when the server has switched this off.
typedef FetchLiveRound = Future<LiveRoundAnswer?> Function(String roundId);

/// A game as the database has it, without its moves and players.
@immutable
class LiveRoundRow {
  const LiveRoundRow(this.row, {this.takenBack = const {}});

  final LiveGameUpdate row;

  /// What the database had before and withdrew ([liveRoundPositionKeys]). The
  /// feed can still bring it a minute later.
  final Set<String> takenBack;
}

/// Names a position by its ply, and once more together with its result.
List<String> liveRoundPositionKeys(String fen, GameStatus status) {
  final position =
      '${plyFromFen(fen)} ${fen.trim().split(RegExp(r'\s+')).take(4).join(' ')}';
  return [position, '$position ${status.name}'];
}

/// Reads the rounds on screen from the database every few seconds, for the
/// cards.
///
/// The live feed runs a minute and more behind when thousands watch the same
/// round. The rows themselves are current, and /api/live-round answers for
/// all readers of a place with one small read. One question per round, shared
/// by all its cards, and none while the app is hidden or nothing is played.
///
/// The rows are for display only and never become the shared base game: they
/// have no moves, so a board would take its own next row for a step back.
/// chessever_frontend_desktop has the same class; see
/// docs/agents/clocks-and-ratings.md.
class LiveRoundRows {
  LiveRoundRows(this._fetch, {Random? random}) : _random = random ?? Random();

  final FetchLiveRound _fetch;
  final Random _random;

  static const Duration pause = Duration(seconds: 3);
  static const Duration beforeStart = Duration(seconds: 10);
  static const Duration longestPause = Duration(seconds: 30);
  static const Duration offPause = Duration(minutes: 5);

  /// A round that was over is looked at again when somebody opens it later.
  static const Duration lookAgain = Duration(minutes: 1);

  /// Cards built in the same frame share the first question.
  static const Duration _gather = Duration(milliseconds: 150);
  static const Duration _current = Duration(seconds: 15);
  static const Duration _givenUpAfter = Duration(hours: 3);
  static const Duration _readLimit = Duration(seconds: 8);

  /// Counts the waits. The phone's time of day can jump, this cannot.
  final Stopwatch _running = clock.stopwatch()..start();
  Duration get _elapsed => _running.elapsed;

  final Map<String, _Round> _rounds = {};
  Timer? _timer;
  bool _active = true;
  bool _onHold = false;
  bool _disposed = false;

  /// Switched off on the server: no round is asked for before this.
  Duration? _offUntil;

  /// Whether the app is in front and shows live cards. Coming back asks at
  /// once.
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    if (value) {
      final soon = _soon();
      for (final round in _rounds.values) {
        final at = round.nextAt;
        if (at != null && at > soon) round.nextAt = soon;
      }
    }
    _schedule();
  }

  /// Waits while the list scrolls. What came due meanwhile is asked after it,
  /// and nothing earlier than it was due.
  set onHold(bool value) {
    if (_onHold == value) return;
    _onHold = value;
    _schedule();
  }

  LiveRoundRow? rowOf(String roundId, String gameId) =>
      _rounds[roundId]?.rows[gameId];

  /// Whether the database was asked about the game just now, so that nobody
  /// has to ask whether the feed has lost something.
  bool covers(String gameId) => _rounds.values.any(
    (round) =>
        round.games.containsKey(gameId) &&
        round.answeredAt != null &&
        _elapsed - round.answeredAt! < _current,
  );

  /// Keeps [gameId] current while its card is on screen. Returns how to stop.
  void Function() watch(
    String roundId,
    String gameId,
    void Function(LiveRoundRow?) onRow,
  ) {
    final now = _elapsed;
    _rounds.removeWhere(
      (id, round) =>
          id != roundId &&
          round.watchers.isEmpty &&
          !round.asking &&
          now - (round.answeredAt ?? round.since) > offPause,
    );
    final round = _rounds.putIfAbsent(roundId, () => _Round(now));
    (round.watchers[gameId] ??= {}).add(onRow);
    final answered = round.answeredAt;
    if (answered == null || now - answered > lookAgain) {
      round.nextAt ??= _soon();
    }
    _schedule();
    return () {
      final watchers = round.watchers[gameId];
      watchers?.remove(onRow);
      if (watchers?.isEmpty ?? false) round.watchers.remove(gameId);
      _schedule();
    };
  }

  Duration _soon() {
    final soon = _elapsed + _gather;
    final off = _offUntil;
    return off != null && off > soon ? off : soon;
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_active || _onHold) return;
    Duration? next;
    for (final round in _rounds.values) {
      final at = round.nextAt;
      if (at == null || round.asking || round.watchers.isEmpty) continue;
      if (next == null || at < next) next = at;
    }
    if (next == null) return;
    final wait = next - _elapsed;
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      final now = _elapsed;
      for (final MapEntry(key: id, value: round) in _rounds.entries.toList()) {
        final at = round.nextAt;
        if (at == null || round.asking || round.watchers.isEmpty) continue;
        if (at <= now) unawaited(_ask(id, round));
      }
      _schedule();
    });
  }

  Future<void> _ask(String roundId, _Round round) async {
    round.asking = true;
    Duration? wait;
    try {
      final answer = await _fetch(roundId).timeout(_readLimit);
      if (_disposed) return;
      round.failures = 0;
      if (answer == null) {
        _switchOff();
        wait = offPause;
      } else {
        if (round.take(answer)) round.answeredAt = _elapsed;
        wait = _pauseAfter(round);
      }
    } catch (_) {
      final longer = pause * (1 << min(++round.failures, 4));
      wait = longer > longestPause ? longestPause : longer;
    }
    if (_disposed) return;
    round
      ..asking = false
      ..nextAt = wait == null
          ? null
          // Not everybody in the same second.
          : _elapsed + wait * (0.9 + _random.nextDouble() * 0.2);
    _schedule();
  }

  /// The switch is for all rounds, so the others need not ask to hear of it.
  void _switchOff() {
    final until = _offUntil = _elapsed + offPause;
    for (final round in _rounds.values) {
      round
        ..answeredAt = null
        ..clear();
      if (round.nextAt case final at? when at < until) round.nextAt = until;
    }
  }

  Duration? _pauseAfter(_Round round) {
    // The server's time: a phone's clock can be hours off.
    final now = round.readAt ?? clock.now();
    var waiting = false, open = false;
    for (final row in round.games.values) {
      if (GameStatus.fromString(row.status).isFinished) continue;
      open = true;
      final movedAt = DateTime.tryParse(row.lastMoveTime ?? '');
      if (movedAt == null) {
        waiting = true;
      } else if (now.difference(movedAt).abs() < _givenUpAfter) {
        round.wasPlayed = true;
        // A list of many rounds asks for one of them a second.
        final watched = _rounds.values
            .where((round) => round.watchers.isNotEmpty)
            .length;
        final seconds = Duration(seconds: watched);
        return seconds > pause ? seconds : pause;
      }
    }
    if (waiting) return beforeStart;
    if (open) return lookAgain;
    // Over. Results are often corrected at the very end: one more look.
    final again = round.wasPlayed;
    round.wasPlayed = false;
    return again ? beforeStart : null;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _rounds.clear();
  }
}

class _Round {
  _Round(this.since);

  /// When it was first asked for: one that never answers goes as well.
  final Duration since;

  final Map<String, Set<void Function(LiveRoundRow?)>> watchers = {};
  final Map<String, LiveRoundRow> rows = {};

  /// The last answer, with the games that have no position yet.
  Map<String, LiveGameUpdate> games = const {};

  /// Rows that were behind the shown one in the last answer.
  final Map<String, LiveGameUpdate> _steppedBack = {};

  /// When the server read the rows, by its own clock.
  DateTime? readAt;
  Duration? answeredAt;
  Duration? nextAt;
  bool asking = false;
  bool wasPlayed = false;
  int failures = 0;

  void _tell(String gameId, LiveRoundRow? row) {
    for (final watcher in [...?watchers[gameId]]) {
      watcher(row);
    }
  }

  void clear() {
    final ids = rows.keys.toList();
    rows.clear();
    games = const {};
    _steppedBack.clear();
    readAt = null;
    for (final id in ids) {
      _tell(id, null);
    }
  }

  /// False for an answer from another cache, older than the one at hand.
  bool take(LiveRoundAnswer answer) {
    final at = answer.at;
    final last = readAt;
    if (at != null && last != null) {
      if (at.isBefore(last)) return false;
      // The same read once more proves nothing about a move taken back.
      if (at.isAtSameMomentAs(last)) return true;
    }
    readAt = at;
    games = answer.rows;
    for (final MapEntry(key: id, value: next) in answer.rows.entries) {
      if (!isValidGameFen(next.fen)) continue;
      final held = rows[id];
      if (held?.row == next) {
        _steppedBack.remove(id);
        continue;
      }
      var takenBack = held?.takenBack ?? const <String>{};
      if (held != null && _isBehind(next, held.row)) {
        // Only what two reads in a row say was taken back.
        final before = _steppedBack[id];
        _steppedBack[id] = next;
        if (before == null || _state(before) != _state(next)) continue;
        final was = liveRoundPositionKeys(
          held.row.fen!,
          GameStatus.fromString(held.row.status),
        );
        final samePosition = _position(next) == _position(held.row);
        takenBack = {...takenBack, samePosition ? was.last : was.first};
      }
      _steppedBack.remove(id);
      if (takenBack.isNotEmpty) {
        takenBack = takenBack.difference(
          liveRoundPositionKeys(
            next.fen!,
            GameStatus.fromString(next.status),
          ).toSet(),
        );
      }
      _tell(id, rows[id] = LiveRoundRow(next, takenBack: takenBack));
    }
    return true;
  }

  static String _position(LiveGameUpdate row) =>
      liveRoundPositionKeys(row.fen!, GameStatus.unknown).first;

  static String _state(LiveGameUpdate row) =>
      liveRoundPositionKeys(row.fen!, GameStatus.fromString(row.status)).last;

  static bool _isBehind(LiveGameUpdate next, LiveGameUpdate held) {
    final plies = (plyFromFen(next.fen) ?? 0) - (plyFromFen(held.fen) ?? 0);
    if (plies != 0) return plies < 0;
    final nextAt = DateTime.tryParse(next.lastMoveTime ?? '');
    final heldAt = DateTime.tryParse(held.lastMoveTime ?? '');
    if (nextAt != null && heldAt != null && nextAt != heldAt) {
      return nextAt.isBefore(heldAt);
    }
    return _position(next) == _position(held) &&
        GameStatus.fromString(held.status).isFinished &&
        !GameStatus.fromString(next.status).isFinished;
  }
}

/// The body of /api/live-round; null when it says that it is switched off.
@visibleForTesting
LiveRoundAnswer? parseLiveRound(String body) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  if (json['off'] == true) return null;
  final at = json['at'];
  return (
    at: at is int ? DateTime.fromMillisecondsSinceEpoch(at, isUtc: true) : null,
    rows: {
      for (final row in (json['games'] as List).cast<Map<String, dynamic>>())
        row['id'] as String: LiveGameUpdate.fromRow(row),
    },
  );
}

final liveRoundFetchProvider = Provider<FetchLiveRound>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return (roundId) async {
    final response = await client.get(
      Uri.https(kChesseverHost, '/api/live-round/$roundId'),
    );
    if (response.statusCode != 200) throw http.ClientException('No round');
    return parseLiveRound(utf8.decode(response.bodyBytes));
  };
});

final liveRoundRowsProvider = Provider<LiveRoundRows>((ref) {
  final rows = LiveRoundRows(ref.watch(liveRoundFetchProvider));
  var foreground = isLiveRoundForeground(
    WidgetsBinding.instance.lifecycleState,
  );
  void apply() => rows
    ..active = foreground && ref.read(shouldStreamProvider)
    ..onHold = ref.read(liveGameCardsPausedProvider);

  final lifecycle = AppLifecycleListener(
    onStateChange: (state) {
      foreground = isLiveRoundForeground(state);
      apply();
    },
  );
  ref.listen(shouldStreamProvider, (_, _) => apply());
  ref.listen(liveGameCardsPausedProvider, (_, _) => apply());
  apply();
  ref.onDispose(() {
    lifecycle.dispose();
    rows.dispose();
  });
  return rows;
});

/// The app can be seen: in front, or under a system panel for a moment.
@visibleForTesting
bool isLiveRoundForeground(AppLifecycleState? state) => switch (state) {
  null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
  _ => false,
};

typedef LiveRoundGame = ({String roundId, String gameId});

final liveRoundRowProvider = StateNotifierProvider.autoDispose
    .family<_RowNotifier, LiveRoundRow?, LiveRoundGame>((ref, game) {
      final rows = ref.watch(liveRoundRowsProvider);
      final notifier = _RowNotifier(rows.rowOf(game.roundId, game.gameId));
      ref.onDispose(rows.watch(game.roundId, game.gameId, notifier.take));
      return notifier;
    });

class _RowNotifier extends StateNotifier<LiveRoundRow?> {
  _RowNotifier(super.state);

  void take(LiveRoundRow? row) {
    if (mounted) state = row;
  }
}
