import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameStatus;
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show liveGameCardsPausedProvider, shouldStreamProvider;
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever2/services/live_stream/live_board_reducer.dart';
import 'package:chessever2/services/live_stream/live_ws_client.dart';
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
/// Castling rights and en passant squares are left out: sources write them
/// differently.
List<String> liveRoundPositionKeys(String fen, GameStatus status) {
  final position =
      '${plyFromFen(fen)} ${fen.trim().split(RegExp(r'\s+')).take(2).join(' ')}';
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
///
/// A round that `chessever-live` streams ([LiveWsClient]) brings its games
/// here too, within a moment and for every card alike; the questions then go
/// on slowly beside it, and at full pace again when the stream ends.
class LiveRoundRows {
  LiveRoundRows(this._fetch, {Random? random, LiveWsClient? stream})
    : _random = random ?? Random(),
      _stream = stream {
    stream?.aliveListeners.add(_streamChanged);
  }

  final FetchLiveRound _fetch;
  final LiveWsClient? _stream;
  final Random _random;

  static const Duration pause = Duration(seconds: 3);
  static const Duration beforeStart = Duration(seconds: 10);
  static const Duration besideStream = Duration(seconds: 10);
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
  bool _foreground = true;
  bool _disposed = false;

  /// Switched off on the server: no round is asked for before this.
  Duration? _offUntil;

  /// Whether the app is in front and shows live cards. Coming back asks at
  /// once.
  set active(bool value) {
    if (_active == value) return;
    _active = value;
    if (value) _rounds.values.forEach(_askSoon);
    _schedule();
  }

  /// Whether the app can be seen at all. An open board covers the cards and
  /// still wants its own round while that is streamed ([watchReads]).
  set foreground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (value) _rounds.values.forEach(_askSoon);
    _schedule();
  }

  void _askSoon(_Round round) {
    final soon = _soon();
    final at = round.nextAt;
    if (at != null && at > soon) round.nextAt = soon;
  }

  bool _isWanted(_Round round) =>
      _foreground &&
      ((round.streaming && round.readers.isNotEmpty) ||
          (_active && !_onHold && round.watchers.isNotEmpty));

  void _streamChanged(String roundId, bool alive) {
    final round = _rounds[roundId];
    if (round == null) return;
    round.streaming = alive;
    if (alive && round.watchers.isEmpty && round.nextAt != null) {
      round.nextAt = _besideStream();
    }
    if (!alive && round.nextAt != null) {
      _askSoon(round);
      // A stream ends for everybody in the same second.
      round.nextAt =
          round.nextAt! +
          Duration(milliseconds: _random.nextInt(pause.inMilliseconds));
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
  /// has to ask whether the feed has lost something. A streamed game needs no
  /// question at all.
  bool covers(String gameId) => _rounds.values.any(
    (round) =>
        (round.streaming && round._streamed.containsKey(gameId)) ||
        (round.games.containsKey(gameId) &&
            round.answeredAt != null &&
            _elapsed - round.answeredAt! < _current),
  );

  /// Keeps [gameId] current while its card is on screen. Returns how to stop.
  void Function() watch(
    String roundId,
    String gameId,
    void Function(LiveRoundRow?) onRow,
  ) {
    final round = _open(roundId);
    if (_isDue(round)) {
      // An open board alone waits longer than cards do.
      if (round.watchers.isEmpty && round.failures == 0) round.nextAt = null;
      round.nextAt ??= _soon();
    }
    (round.watchers[gameId] ??= {}).add(onRow);
    final stream = _stream;
    if (stream != null) {
      round.stops[gameId] ??= stream.watch(
        roundId,
        gameId,
        (incoming) => round.advance(gameId, incoming),
      );
    }
    _schedule();
    return () {
      final watchers = round.watchers[gameId];
      watchers?.remove(onRow);
      if (watchers?.isEmpty ?? false) {
        round.watchers.remove(gameId);
        round.stops.remove(gameId)?.call();
      }
      _schedule();
    };
  }

  /// Every answer about [gameId] as it came, for an open board. It has the
  /// moves and decides for itself; cards take [watch].
  ///
  /// Only beside a running stream, every [besideStream]: it finds what the
  /// stream missed. A round without one costs no question here, its board has
  /// Realtime and `LiveCatchUp`.
  void Function() watchReads(
    String roundId,
    String gameId,
    void Function(LiveIncoming read) onRead,
  ) {
    final round = _open(roundId);
    if (_isDue(round)) round.nextAt ??= _besideStream();
    (round.readers[gameId] ??= {}).add(onRead);
    _schedule();
    return () {
      final readers = round.readers[gameId];
      readers?.remove(onRead);
      if (readers?.isEmpty ?? false) round.readers.remove(gameId);
      _schedule();
    };
  }

  _Round _open(String roundId) {
    final now = _elapsed;
    _rounds.removeWhere(
      (id, round) =>
          id != roundId &&
          round.isIdle &&
          !round.asking &&
          now - (round.answeredAt ?? now) > offPause,
    );
    return _rounds.putIfAbsent(
      roundId,
      () => _Round()..streaming = _stream?.isAlive(roundId) ?? false,
    );
  }

  bool _isDue(_Round round) {
    final answered = round.answeredAt;
    return answered == null || _elapsed - answered > lookAgain;
  }

  Duration _besideStream() =>
      _elapsed + besideStream * (1 + _random.nextDouble() * 0.2);

  Duration _soon() {
    final soon = _elapsed + _gather;
    final off = _offUntil;
    return off != null && off > soon ? off : soon;
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_disposed) return;
    Duration? next;
    for (final round in _rounds.values) {
      final at = round.nextAt;
      if (at == null || round.asking || !_isWanted(round)) continue;
      if (next == null || at < next) next = at;
    }
    if (next == null) return;
    final wait = next - _elapsed;
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      final now = _elapsed;
      for (final MapEntry(key: id, value: round) in _rounds.entries.toList()) {
        final at = round.nextAt;
        if (at == null || round.asking || !_isWanted(round)) continue;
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
        if (round.take(answer)) {
          round
            ..answeredAt = _elapsed
            ..tellReaders(answer);
        }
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
            .where((round) => !round.isIdle)
            .length;
        final seconds = Duration(seconds: watched);
        // Beside the stream only a result it missed is looked for.
        final least = round.streaming ? besideStream : pause;
        return seconds > least ? seconds : least;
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
    _stream?.aliveListeners.remove(_streamChanged);
    for (final round in _rounds.values) {
      for (final stop in round.stops.values) {
        stop();
      }
    }
    _rounds.clear();
  }
}

class _Round {
  final Map<String, Set<void Function(LiveRoundRow?)>> watchers = {};
  final Map<String, LiveRoundRow> rows = {};
  final Map<String, Set<void Function(LiveIncoming)>> readers = {};

  /// How to stop the stream of each watched game.
  final Map<String, void Function()> stops = {};

  /// Games whose row the stream brought. An answer that lags behind it is not
  /// a move taken back, so they follow [reduceLiveBoard]; the others follow
  /// [take] alone.
  final Map<String, LiveBoardState> _streamed = {};
  bool streaming = false;

  bool get isIdle => watchers.isEmpty && readers.isEmpty;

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
    final ids = [
      for (final id in rows.keys)
        if (!_streamed.containsKey(id)) id,
    ];
    ids.forEach(rows.remove);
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
      if (_streamed.containsKey(id)) {
        advance(id, liveIncomingOfRow(next, at: at, streamAlive: streaming));
        continue;
      }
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

  void tellReaders(LiveRoundAnswer answer) {
    if (!streaming) return;
    for (final id in readers.keys.toList()) {
      final row = answer.rows[id];
      if (row == null || !isValidGameFen(row.fen)) continue;
      final read = liveIncomingOfRow(
        row,
        at: answer.at,
        streamAlive: streaming,
      );
      for (final reader in [...?readers[id]]) {
        reader(read);
      }
    }
  }

  /// Takes a frame of the stream, or an answer about a game that has one.
  /// Answers whether the card changes.
  bool advance(String id, LiveIncoming incoming) {
    final held = rows[id];
    var takenBack = held?.takenBack ?? const <String>{};
    final fen = incoming.board.fen;
    if (incoming.source != LiveSource.stream &&
        incoming.streamAlive &&
        isValidGameFen(fen) &&
        takenBack.contains(
          liveRoundPositionKeys(fen!, GameStatus.unknown).first,
        )) {
      // The database hears of a move taken back after the stream does.
      return false;
    }
    final before = _streamed[id] ?? _stateOf(held?.row);
    final result = reduceLiveBoard(before, incoming);
    final state = result.fetchExactPgn
        ? adoptLivePosition(result.state, incoming)
        : result.state;
    if (state.lastSource == LiveSource.stream || streaming) {
      _streamed[id] = state;
    } else {
      // The answers have caught up with a stream that ended.
      _streamed.remove(id);
    }
    if (result.action == LiveAction.ignore || !isValidGameFen(state.fen)) {
      return false;
    }
    final row = _rowOf(id, state);
    if (held?.row == row) return false;
    final now = liveRoundPositionKeys(
      row.fen!,
      GameStatus.fromString(row.status),
    );
    if (held != null) {
      final was = liveRoundPositionKeys(
        held.row.fen!,
        GameStatus.fromString(held.row.status),
      );
      if (was.first != now.first && state.ply <= before.ply) {
        takenBack = {...takenBack, was.first};
      } else if (was.first == now.first &&
          before.isFinished &&
          state.status != before.status) {
        takenBack = {...takenBack, was.last};
      }
    }
    if (takenBack.isNotEmpty) takenBack = takenBack.difference(now.toSet());
    _tell(id, rows[id] = LiveRoundRow(row, takenBack: takenBack));
    return true;
  }

  LiveBoardState _stateOf(LiveGameUpdate? row) {
    if (row == null) return const LiveBoardState();
    return adoptLivePosition(
      const LiveBoardState(),
      liveIncomingOfRow(row, at: readAt, streamAlive: streaming),
    );
  }

  static LiveGameUpdate _rowOf(String id, LiveBoardState state) =>
      LiveGameUpdate(
        gameId: id,
        fen: state.fen,
        lastMove: state.lastMove,
        lastMoveTime: liveTimeText(state.lastMoveTime),
        lastClockWhite: state.clockWhite,
        lastClockBlack: state.clockBlack,
        status: state.status,
      );

  static String _position(LiveGameUpdate row) =>
      liveRoundPositionKeys(row.fen!, GameStatus.unknown).first;

  static String _state(LiveGameUpdate row) =>
      liveRoundPositionKeys(row.fen!, GameStatus.fromString(row.status)).last;

  static bool _isBehind(LiveGameUpdate next, LiveGameUpdate held) {
    final plies = (plyFromFen(next.fen) ?? 0) - (plyFromFen(held.fen) ?? 0);
    if (plies != 0) return plies < 0;
    // The table counts microseconds, a streamed row milliseconds.
    final nextAt = DateTime.tryParse(
      next.lastMoveTime ?? '',
    )?.millisecondsSinceEpoch;
    final heldAt = DateTime.tryParse(
      held.lastMoveTime ?? '',
    )?.millisecondsSinceEpoch;
    if (nextAt != null && heldAt != null && nextAt != heldAt) {
      return nextAt < heldAt;
    }
    return _position(next) == _position(held) &&
        GameStatus.fromString(held.status).isFinished &&
        !GameStatus.fromString(next.status).isFinished;
  }
}

/// A row without its moves as the reducer takes it. Columns that are empty say
/// nothing. [at] null is no moment of its own, so it never proves anything.
LiveIncoming liveIncomingOfRow(
  LiveGameUpdate row, {
  required DateTime? at,
  bool streamAlive = false,
  LiveSource source = LiveSource.liveRound,
}) {
  final movedAt = DateTime.tryParse(row.lastMoveTime ?? '');
  return LiveIncoming(
    source: source,
    at: at?.millisecondsSinceEpoch ?? 0,
    streamAlive: streamAlive,
    board: WireBoard({
      'id': row.gameId,
      'ply': plyFromFen(row.fen) ?? 0,
      'st': ?row.status,
      'fen': ?row.fen,
      'lm': ?row.lastMove,
      'mt': ?movedAt?.millisecondsSinceEpoch,
      'cw': ?row.lastClockWhite,
      'cb': ?row.lastClockBlack,
    }),
  );
}

/// Whether the live services take the id.
bool isLiveRoundId(String roundId) => _roundIdPattern.hasMatch(roundId);

final RegExp _roundIdPattern = RegExp(r'^[\w-]{1,64}$');

String? liveTimeText(int? ms) => ms == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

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
  final rows = LiveRoundRows(
    ref.watch(liveRoundFetchProvider),
    stream: ref.watch(liveWsClientProvider),
  );
  var foreground = isLiveRoundForeground(
    WidgetsBinding.instance.lifecycleState,
  );
  void apply() => rows
    ..foreground = foreground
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
