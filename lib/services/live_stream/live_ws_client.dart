import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart'
    show plyFromFen;
import 'package:chessever2/services/live_stream/live_board_reducer.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const String _configUrl = 'https://live.chessever.com/v1/config';

/// `--dart-define=LIVE_WS_FORCE=on` (or `off`) for internal builds.
const String _forceDefine = String.fromEnvironment('LIVE_WS_FORCE');

/// Whether this phone goes by the rollout or was told otherwise.
enum LiveWsForce {
  /// The server's rollout decides.
  server,

  /// Connects ahead of the rollout. `enabled: false` and `denyRounds` still
  /// hold: the kill switch is for everybody.
  on,
  off;

  static LiveWsForce parse(String? text) => switch (text) {
    'on' => on,
    'off' => off,
    _ => server,
  };
}

/// `GET /v1/config`.
@immutable
class LiveWsConfig {
  const LiveWsConfig({
    required this.enabled,
    this.rolloutPct = 0,
    this.wsBase = defaultWsBase,
    this.allowRounds = const {},
    this.denyRounds = const {},
  });

  static const String defaultWsBase = 'wss://live.chessever.com';
  static const LiveWsConfig off = LiveWsConfig(enabled: false);

  factory LiveWsConfig.parse(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    Set<String> ids(Object? list) => {
      if (list is List)
        for (final id in list)
          if (id is String) id,
    };
    final base = json['wsBase'];
    return LiveWsConfig(
      enabled: json['enabled'] == true,
      rolloutPct: (json['rolloutPct'] as num?) ?? 0,
      wsBase: base is String && base.startsWith('wss://')
          ? base
          : defaultWsBase,
      allowRounds: ids(json['allowRounds']),
      denyRounds: ids(json['denyRounds']),
    );
  }

  final bool enabled;
  final num rolloutPct;
  final String wsBase;
  final Set<String> allowRounds;
  final Set<String> denyRounds;

  /// [bucket] is this phone's own number from 0 to 99, so a phone that is in
  /// at 5 percent stays in at 25.
  bool allows(
    String roundId, {
    required int bucket,
    required LiveWsForce force,
  }) {
    if (force == LiveWsForce.off || !enabled || denyRounds.contains(roundId)) {
      return false;
    }
    return force == LiveWsForce.on ||
        allowRounds.contains(roundId) ||
        bucket < rolloutPct;
  }
}

/// The last few hundred delays, in ms. Kept in memory, never sent anywhere.
class LiveLatency {
  static const int _kept = 500;
  final List<int> _values = [];

  void add(int ms) {
    if (_values.length >= _kept) _values.removeAt(0);
    _values.add(ms);
  }

  int get count => _values.length;

  /// [share] 0.95 is the p95. Null while nothing was measured.
  int? percentile(double share) {
    if (_values.isEmpty) return null;
    final sorted = [..._values]..sort();
    return sorted[((sorted.length * share).ceil() - 1).clamp(
      0,
      sorted.length - 1,
    )];
  }

  @override
  String toString() => count == 0
      ? 'nothing yet'
      : 'p50 ${percentile(0.5)} ms, p95 ${percentile(0.95)} ms ($count)';
}

/// Answers whether anything on screen changed.
typedef LiveFrameListener = bool Function(LiveIncoming incoming);

/// The rounds on screen over `wss://live.chessever.com`: one socket per round,
/// whoever watches its games, and none in the background.
///
/// It only delivers. When there is no socket, or the server has nothing for
/// the round, [isAlive] is false and `/api/live-round` with Supabase Realtime
/// go on as before; what is on screen stays there.
class LiveWsClient {
  LiveWsClient({
    required this._fetchConfig,
    required this._open,
    required this._identity,
    void Function(VoidCallback painted)? afterPaint,
    Random? random,
  }) : _afterPaint = afterPaint ?? ((painted) => painted()),
       _random = random ?? Random();

  final Future<LiveWsConfig> Function() _fetchConfig;
  final WebSocketChannel Function(Uri uri) _open;
  final Future<({int bucket, LiveWsForce force})> Function() _identity;
  final void Function(VoidCallback painted) _afterPaint;
  final Random _random;

  static const int maxViewport = 250;
  static const Duration pingEvery = Duration(seconds: 25);
  static const Duration _silentLimit = Duration(seconds: 60);
  static const Duration _viewportPause = Duration(milliseconds: 150);

  /// Cards built together are asked for together.
  static const Duration _gather = Duration(milliseconds: 100);

  /// More ids go in a message: they would not fit an address.
  static const int _idsInAddress = 100;

  /// A card gives way to its board and back without a new connection.
  static const Duration _linger = Duration(seconds: 10);
  static const Duration _configEvery = Duration(seconds: 60);
  static const Duration _configRetryMost = Duration(minutes: 5);
  static const Duration _configLimit = Duration(seconds: 8);

  final Map<String, _RoundSocket> _rounds = {};

  /// Told when a round's stream starts or stops delivering.
  final Set<void Function(String roundId, bool alive)> aliveListeners = {};

  /// `paintAt - pubAt`, by this phone's own clock, and `doAt - pubAt`.
  final LiveLatency painted = LiveLatency();
  final LiveLatency relayed = LiveLatency();

  LiveWsConfig? _config;
  int _bucket = 100;
  LiveWsForce _force = LiveWsForce.server;
  Timer? _configTimer;
  bool _readingConfig = false;
  bool _readAgain = false;

  /// Outlives the screens: leaving the live ones for a while must not end the
  /// questions, nor start them anew with every card.
  DateTime? _nextConfigAt;
  int _configFailures = 0;
  bool _foreground = true;
  bool _disposed = false;

  bool isAlive(String roundId) => _rounds[roundId]?.alive ?? false;

  /// For the support dialog.
  String describe() => [
    'Server: ${_config == null
        ? 'no answer'
        : _config!.enabled
        ? 'on, ${_config!.rolloutPct}%'
        : 'off'}',
    'This phone: ${_force.name}, bucket $_bucket',
    'Rounds: ${_rounds.values.where((round) => round.alive).length} live of ${_rounds.length}',
    'Publish to paint: $painted',
    'Publish to relay: $relayed',
  ].join('\n');

  /// Delivers [gameId] while it is on screen. Returns how to stop. What is
  /// known of the game already comes right after the call.
  VoidCallback watch(
    String roundId,
    String gameId,
    LiveFrameListener listener,
  ) {
    final round = _rounds.putIfAbsent(roundId, () => _RoundSocket(roundId));
    round.linger?.cancel();
    round.linger = null;
    (round.watchers[gameId] ??= {}).add(listener);
    if (round.boards[gameId] case final known?) {
      scheduleMicrotask(() {
        if (round.watchers[gameId]?.contains(listener) ?? false) {
          listener(_incoming(round, known.board, seq: known.seq, full: true));
        }
      });
    }
    _planViewport(round);
    _connectSoon(round);
    _planConfig();
    return () {
      final listeners = round.watchers[gameId];
      if (listeners == null || !listeners.remove(listener)) return;
      if (listeners.isEmpty) round.watchers.remove(gameId);
      if (_disposed) return;
      if (round.watchers.isNotEmpty) {
        _planViewport(round);
      } else if (round.channel == null) {
        _forget(round);
      } else {
        round.linger = Timer(_linger, () => _forget(round));
      }
    };
  }

  /// Hidden apps hold no socket. Coming back resumes after the last frame.
  set foreground(bool value) {
    if (_foreground == value || _disposed) return;
    _foreground = value;
    if (value) {
      for (final round in _rounds.values) {
        round.failures = 0;
        _connect(round);
      }
      _askConfigNow();
    } else {
      _configTimer?.cancel();
      _configTimer = null;
      for (final round in _rounds.values.toList()) {
        _close(round);
        if (round.watchers.isEmpty) _forget(round);
      }
    }
  }

  /// Takes a changed override without a restart.
  Future<void> refresh() async {
    // The answer on its way still goes by the old one.
    if (_readingConfig) _readAgain = true;
    await _readConfig();
  }

  void dispose() {
    _disposed = true;
    _configTimer?.cancel();
    aliveListeners.clear();
    for (final round in _rounds.values) {
      _close(round);
      round.linger?.cancel();
    }
    _rounds.clear();
  }

  // The switch.

  /// Asks when it is due, at once if it was due already.
  void _planConfig() {
    if (_disposed ||
        !_foreground ||
        _rounds.isEmpty ||
        _readingConfig ||
        _configTimer != null) {
      return;
    }
    var wait = _nextConfigAt?.difference(clock.now()) ?? Duration.zero;
    if (wait.isNegative) wait = Duration.zero;
    // The phone's time can be set back meanwhile.
    if (wait > _configRetryMost * 1.2) wait = _configEvery;
    _configTimer = Timer(wait, () => unawaited(_readConfig()));
  }

  void _askConfigNow() {
    _nextConfigAt = null;
    _configTimer?.cancel();
    _configTimer = null;
    _planConfig();
  }

  Future<void> _readConfig() async {
    if (_disposed || _readingConfig) return;
    _configTimer?.cancel();
    _configTimer = null;
    _readingConfig = true;
    var wait = _configEvery;
    try {
      final identity = await _identity();
      _bucket = identity.bucket;
      _force = identity.force;
      // Told to stay off: nobody has to be asked.
      _config = _force == LiveWsForce.off
          ? LiveWsConfig.off
          : await _fetchConfig().timeout(_configLimit);
      _configFailures = 0;
    } catch (_) {
      // An unreachable switch changes nothing that is running.
      final longer = _configEvery * (1 << min(_configFailures++, 3));
      wait = longer > _configRetryMost ? _configRetryMost : longer;
    } finally {
      _readingConfig = false;
    }
    if (_disposed) return;
    if (_readAgain) {
      _readAgain = false;
      return _readConfig();
    }
    for (final round in _rounds.values.toList()) {
      if (_allowed(round)) {
        _connectSoon(round);
      } else {
        _close(round);
      }
    }
    _nextConfigAt = clock.now().add(_spread(wait, 0.2));
    _planConfig();
  }

  bool _allowed(_RoundSocket round) =>
      _config?.allows(round.id, bucket: _bucket, force: _force) ?? false;

  // The connection.

  void _connectSoon(_RoundSocket round) {
    // A reconnect keeps its own wait.
    if (round.channel != null ||
        round.reconnect != null ||
        round.opening != null ||
        !_foreground ||
        !_allowed(round)) {
      return;
    }
    round.opening = Timer(_gather, () => _connect(round));
  }

  void _connect(_RoundSocket round) {
    round.opening?.cancel();
    round.opening = null;
    if (_disposed ||
        !_foreground ||
        round.channel != null ||
        round.watchers.isEmpty ||
        !_allowed(round)) {
      return;
    }
    round.reconnect?.cancel();
    round.reconnect = null;
    // The server resumes these games after [seq] and sends a game that joins
    // the viewport whole. One we hold nothing of has to join, not resume.
    // Without the ids in the address the server takes every game as known, so
    // a long list starts with a whole snapshot.
    final watched = round.watchers.keys.toList();
    final short = watched.length <= _idsInAddress;
    final held = watched.where(round.boards.containsKey).toList();
    final resumes = short && round.epoch != null && held.isNotEmpty;
    final ids = resumes ? held : watched;
    final uri =
        Uri.parse(
          '${_config!.wsBase}/v1/round/${Uri.encodeComponent(round.id)}/ws',
        ).replace(
          queryParameters: {
            if (resumes) ...{'epoch': round.epoch!, 'since': '${round.seq}'},
            if (short) 'ids': ids.join(','),
          },
        );
    final WebSocketChannel channel;
    try {
      channel = _open(uri);
    } catch (_) {
      _retry(round);
      return;
    }
    round
      ..channel = channel
      ..sent = short ? ids.toSet() : null
      ..heardAt = clock.now();
    unawaited(channel.ready.catchError((Object _) => _lost(round, channel)));
    round.messages = channel.stream.listen(
      (message) {
        if (message is String) _take(round, channel, message);
      },
      onError: (Object _) => _lost(round, channel),
      onDone: () => _lost(round, channel),
    );
    round.ping = Timer.periodic(pingEvery, (_) {
      if (clock.now().difference(round.heardAt!) > _silentLimit) {
        _lost(round, channel);
      } else {
        _send(round, 'ping');
      }
    });
    _planViewport(round);
  }

  void _send(_RoundSocket round, String message) {
    try {
      round.channel?.sink.add(message);
    } catch (_) {
      // The stream reports the loss.
    }
  }

  void _lost(_RoundSocket round, WebSocketChannel channel) {
    if (!identical(round.channel, channel)) return;
    _close(round);
    _retry(round);
  }

  void _retry(_RoundSocket round) {
    if (_disposed || !_foreground || round.watchers.isEmpty) return;
    round.reconnect?.cancel();
    final tries = round.failures++;
    // Not everybody in the same second; and a host that is down is left alone.
    final wait = tries < 5
        ? Duration(milliseconds: 1000 + _random.nextInt(7001))
        : _spread(const Duration(seconds: 45), 0.5);
    round.reconnect = Timer(wait, () => _connect(round));
  }

  Duration _spread(Duration wait, double by) =>
      wait * (1 + by * _random.nextDouble());

  /// Ends the connection and keeps what it brought, to resume after it.
  void _close(_RoundSocket round) {
    round.opening?.cancel();
    round.opening = null;
    round.reconnect?.cancel();
    round.reconnect = null;
    round.ping?.cancel();
    round.viewport?.cancel();
    round.viewport = null;
    unawaited(round.messages?.cancel());
    round.messages = null;
    final channel = round.channel;
    round.channel = null;
    if (channel != null) {
      unawaited(channel.sink.close().catchError((Object _) => null));
    }
    _setAlive(round, false);
  }

  void _forget(_RoundSocket round) {
    if (round.watchers.isNotEmpty) return;
    round.linger?.cancel();
    _close(round);
    _rounds.remove(round.id);
    if (_rounds.isEmpty) {
      _configTimer?.cancel();
      _configTimer = null;
    }
  }

  void _setAlive(_RoundSocket round, bool alive) {
    if (round.alive == alive) return;
    round.alive = alive;
    if (_disposed) return;
    for (final listener in aliveListeners.toList()) {
      listener(round.id, alive);
    }
  }

  void _planViewport(_RoundSocket round) {
    if (round.channel == null) return;
    round.viewport ??= Timer(_viewportPause, () {
      round.viewport = null;
      if (round.channel == null || round.watchers.isEmpty) return;
      final watched = round.watchers.keys.toSet();
      // More than the server takes: then all of them.
      final ids = watched.length > maxViewport ? null : watched;
      if (setEquals(ids, round.sent)) return;
      _send(round, jsonEncode({'t': 'vp', 'ids': ids?.toList()}));
      round.sent = ids;
      // Out of view nothing arrives, so what was known grows old.
      if (ids != null) round.boards.removeWhere((id, _) => !ids.contains(id));
    });
  }

  // The frames.

  void _take(_RoundSocket round, WebSocketChannel channel, String message) {
    if (!identical(round.channel, channel)) return;
    round.heardAt = clock.now();
    if (message == 'pong') return;
    try {
      final frame = jsonDecode(message) as Map<String, dynamic>;
      switch (frame['t']) {
        case 'snap':
          round.boards.clear();
          _deliver(round, frame, full: true);
        case 'd':
          _deliver(round, frame, full: false);
        case 'ready':
          round.failures = 0;
          _setAlive(round, true);
        case 'empty':
          // Nothing published yet. The socket waits, the other ways go on.
          round.failures = 0;
          _setAlive(round, false);
        case 'bye':
          _lost(round, channel);
          _askConfigNow();
      }
    } catch (error) {
      debugPrint('Live frame left out: $error');
    }
  }

  void _deliver(
    _RoundSocket round,
    Map<String, dynamic> frame, {
    required bool full,
  }) {
    final epoch = frame['epoch'] as String;
    final seq = (frame['seq'] as num).toInt();
    final pubAt = (frame['pubAt'] as num?)?.toInt();
    final doAt = (frame['doAt'] as num?)?.toInt();
    // A game that joins the viewport comes under a number already seen.
    final isNews = !full && epoch == round.epoch && seq > round.seq;
    round
      ..seq = epoch == round.epoch ? max(seq, round.seq) : seq
      ..epoch = epoch
      ..sentAt = doAt ?? pubAt ?? 0
      ..failures = 0;
    _setAlive(round, true);

    var shown = false, changed = false;
    for (final json in (frame['boards'] as List).cast<Map<String, dynamic>>()) {
      final id = json['id'];
      if (id is! String || json['ply'] is! num) continue;
      final held = round.boards[id]?.board;
      final said = WireBoard(json);
      // The position names its own ply. A game that starts from a set-up
      // position is counted from there, as its notation is.
      final ply = plyFromFen(said.fen) ?? said.ply;
      final board = WireBoard({...json, 'ply': ply});
      round.boards[id] = (board: held?.merge(board) ?? board, seq: seq);
      final listeners = round.watchers[id];
      if (listeners == null) continue;
      shown = true;
      final incoming = _incoming(round, board, seq: seq, full: full);
      for (final listener in listeners.toList()) {
        if (listener(incoming)) changed = true;
      }
    }
    if (!isNews || !shown || pubAt == null) return;
    if (doAt != null) relayed.add(doAt - pubAt);
    // A frame that changes nothing is not painted, and must not cost a frame.
    if (!changed) return;
    _afterPaint(() => painted.add(clock.now().millisecondsSinceEpoch - pubAt));
  }

  LiveIncoming _incoming(
    _RoundSocket round,
    WireBoard board, {
    required int seq,
    required bool full,
  }) => LiveIncoming(
    source: LiveSource.stream,
    board: board,
    at: round.sentAt,
    epoch: round.epoch,
    seq: seq,
    full: full,
    streamAlive: true,
  );
}

class _RoundSocket {
  _RoundSocket(this.id);

  final String id;
  final Map<String, Set<LiveFrameListener>> watchers = {};

  /// The latest of each game in view, for a second place that shows it.
  final Map<String, ({WireBoard board, int seq})> boards = {};

  WebSocketChannel? channel;
  StreamSubscription<dynamic>? messages;
  Timer? ping;
  Timer? opening;
  Timer? reconnect;
  Timer? viewport;
  Timer? linger;
  DateTime? heardAt;

  /// The viewport the server has; null for every game.
  Set<String>? sent;
  String? epoch;
  int seq = 0;
  int sentAt = 0;
  int failures = 0;
  bool alive = false;
}

const String _forceKey = 'live_ws_force';
const String _bucketKey = 'live_ws_bucket';

Future<({int bucket, LiveWsForce force})> _storedIdentity() async {
  final prefs = await SharedPreferences.getInstance();
  var bucket = prefs.getInt(_bucketKey);
  if (bucket == null) {
    bucket = Random().nextInt(100);
    await prefs.setInt(_bucketKey, bucket);
  }
  return (
    bucket: bucket,
    force: LiveWsForce.parse(
      _forceDefine.isNotEmpty ? _forceDefine : prefs.getString(_forceKey),
    ),
  );
}

/// Kept on this phone until it is set back to [LiveWsForce.server].
Future<void> setLiveWsForce(LiveWsClient client, LiveWsForce force) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_forceKey, force.name);
  await client.refresh();
}

final liveWsClientProvider = Provider<LiveWsClient>((ref) {
  final web = http.Client();
  final client = LiveWsClient(
    fetchConfig: () async {
      final response = await web.get(Uri.parse(_configUrl));
      if (response.statusCode != 200) throw http.ClientException('No config');
      return LiveWsConfig.parse(utf8.decode(response.bodyBytes));
    },
    open: WebSocketChannel.connect,
    identity: _storedIdentity,
    afterPaint: (painted) => SchedulerBinding.instance
      ..addPostFrameCallback((_) => painted())
      ..ensureVisualUpdate(),
  );
  bool visible(AppLifecycleState? state) => switch (state) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };
  client.foreground = visible(WidgetsBinding.instance.lifecycleState);
  final lifecycle = AppLifecycleListener(
    onStateChange: (state) => client.foreground = visible(state),
  );
  ref.onDispose(() {
    lifecycle.dispose();
    client.dispose();
    web.close();
  });
  return client;
});
