import 'dart:async';
import 'dart:convert';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// Public provider totals, never a count of games we have downloaded.
typedef OnlineRecord = ({int wins, int draws, int losses});

extension OnlineRecordTotals on OnlineRecord {
  int get total => wins + draws + losses;
  double? get score => total == 0 ? null : (wins + draws / 2) / total;
}

typedef OnlineSpeedStats = ({int? rating, int? peak, OnlineRecord? record});
typedef OnlineSpeedSummary = ({int? rating, int? games});

typedef PlayerOnlineSources = ({
  PrepProfile? profile,
  List<PrepAccount> accounts,
});

/// The Prep profile last opened for each FIDE id. Two profiles can share
/// one (a Players favourite keeps its FIDE id when an opponent takes its
/// ChessEver record); the one the reader opened is the one shown.
final Map<int, String> playerOpenedPrepProfiles = {};

PlayerOnlineSources resolvePlayerOnlineSources(
  int fideId,
  List<PrepProfile> profiles,
  List<(PrepSource, String)> curated, {
  String? preferredProfileId,
}) {
  // The id, never the display name, binds a saved workspace to this player.
  // The opened profile, then the reader's own or an opponent before a
  // Players favourite, so the choice never flips with a download.
  int rank(PrepProfile p) => p.id == preferredProfileId
      ? 0
      : p.kind == PrepKind.favorite
      ? 2
      : 1;
  final ranked = profiles.where((p) => p.fideId == '$fideId').toList()
    ..sort((a, b) {
      final first = rank(a).compareTo(rank(b));
      if (first != 0) return first;
      final games = b.gameCount.compareTo(a.gameCount);
      if (games != 0) return games;
      return a.id.compareTo(b.id);
    });
  final profile = ranked.firstOrNull;
  final accounts = <String, PrepAccount>{
    for (final account in profile?.accounts ?? const <PrepAccount>[])
      if (account.source.online) account.key: account,
  };
  for (final (source, handle) in curated) {
    if (!source.online || handle.trim().isEmpty) continue;
    final account = PrepAccount(source: source, username: handle.trim());
    accounts.putIfAbsent(account.key, () => account);
  }
  return (profile: profile, accounts: List.unmodifiable(accounts.values));
}

class PlayerOnlineProfileStatsClient {
  PlayerOnlineProfileStatsClient(this._http);

  final http.Client _http;
  Future<void> _lichessQueue = Future.value();
  static const chessComSpeeds = ['blitz', 'rapid', 'bullet', 'daily'];
  static const lichessSpeeds = [
    'blitz',
    'rapid',
    'bullet',
    'classical',
    'ultraBullet',
    'correspondence',
  ];

  Future<Map<String, OnlineSpeedStats>> chessCom(String username) async {
    final json = await _get(
      Uri(
        scheme: 'https',
        host: 'api.chess.com',
        pathSegments: ['pub', 'player', username.toLowerCase(), 'stats'],
      ),
    );
    return {
      for (final speed in chessComSpeeds)
        if (json['chess_$speed'] case final Map bucket)
          speed: (
            rating: _rating(_child(bucket, 'last')?['rating']),
            peak: _rating(_child(bucket, 'best')?['rating']),
            record: _record(_child(bucket, 'record')),
          ),
    };
  }

  Future<OnlineSpeedStats> lichess(String username, String speed) {
    if (!lichessSpeeds.contains(speed)) throw ArgumentError.value(speed);
    return _queueLichess(() async {
      final json = await _get(
        Uri(
          scheme: 'https',
          host: 'lichess.org',
          pathSegments: ['api', 'user', username.toLowerCase(), 'perf', speed],
        ),
      );
      final stat = _child(json, 'stat');
      return (
        rating: _rating(_child(_child(json, 'perf'), 'glicko')?['rating']),
        peak: _rating(_child(stat, 'highest')?['int']),
        record: _record(_child(stat, 'count')),
      );
    });
  }

  Future<Map<String, OnlineSpeedSummary>> lichessSummary(String username) =>
      _queueLichess(() async {
        final json = await _get(
          Uri(
            scheme: 'https',
            host: 'lichess.org',
            pathSegments: ['api', 'user', username.toLowerCase()],
          ),
        );
        final perfs = _child(json, 'perfs');
        return {
          for (final speed in lichessSpeeds)
            if (_child(perfs, speed) case final bucket?)
              speed: (
                rating: bucket['games'] == 0 ? null : _rating(bucket['rating']),
                games: _nonnegativeCount(bucket['games']),
              ),
        };
      });

  Future<T> _queueLichess<T>(Future<T> Function() work) {
    // Lichess asks API clients to make one request at a time.
    final next = _lichessQueue.then((_) => work());
    _lichessQueue = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return next;
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final response = await _http
        .get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'ChessEver (info@chessever.com)',
          },
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Account stats unavailable (${response.statusCode}).');
    }
    final json = jsonDecode(response.body);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Invalid stats');
    }
    return json;
  }
}

Map? _child(Map? data, String key) => switch (data?[key]) {
  final Map value => value,
  _ => null,
};

int? _rating(dynamic value) =>
    value is num && value.isFinite && value > 0 ? value.round() : null;

int? _nonnegativeCount(dynamic value) =>
    value is int && value >= 0 ? value : null;

OnlineRecord? _record(Map? data) {
  final wins = data?['win'];
  final draws = data?['draw'];
  final losses = data?['loss'];
  if (wins is! int ||
      draws is! int ||
      losses is! int ||
      wins < 0 ||
      draws < 0 ||
      losses < 0) {
    return null;
  }
  return (wins: wins, draws: draws, losses: losses);
}

final playerOnlineStatsClientProvider =
    Provider<PlayerOnlineProfileStatsClient>((ref) {
      final client = http.Client();
      ref.onDispose(client.close);
      return PlayerOnlineProfileStatsClient(client);
    });

void _cacheBriefly(Ref ref, KeepAliveLink link) {
  final timer = Timer(const Duration(minutes: 10), link.close);
  ref.onDispose(timer.cancel);
}

final playerChessComStatsProvider = FutureProvider.autoDispose
    .family<Map<String, OnlineSpeedStats>, String>((ref, username) async {
      _cacheBriefly(ref, ref.keepAlive());
      return ref.watch(playerOnlineStatsClientProvider).chessCom(username);
    });

final playerLichessStatsProvider = FutureProvider.autoDispose
    .family<OnlineSpeedStats, (String, String)>((ref, key) async {
      _cacheBriefly(ref, ref.keepAlive());
      return ref.watch(playerOnlineStatsClientProvider).lichess(key.$1, key.$2);
    });

final playerLichessSummaryProvider = FutureProvider.autoDispose
    .family<Map<String, OnlineSpeedSummary>, String>((ref, username) {
      _cacheBriefly(ref, ref.keepAlive());
      return ref
          .watch(playerOnlineStatsClientProvider)
          .lichessSummary(username);
    });
