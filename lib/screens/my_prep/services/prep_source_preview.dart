import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/services/import_jobs/import_progress_copy.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// What a source holds before anything is downloaded (import contract 13):
/// how many games, since when, how they split by clock, the peak rating and
/// the most played openings, when the source can say so cheaply.
@immutable
class PrepSourcePreview {
  const PrepSourcePreview({
    this.games,
    this.estimate = true,
    this.sinceYear,
    this.byTimeControl = const [],
    this.peak,
    this.peakTimeControl,
    this.openings = const [],
  });

  /// Lichess and Chess.com counts are estimates (a download can differ by
  /// its filters and dedupe); ChessEver's is the download's own count.
  final int? games;
  final bool estimate;
  final int? sinceYear;
  final List<(String, int)> byTimeControl;
  final int? peak;
  final String? peakTimeControl;
  final List<(String, int)> openings;

  /// `About 1,842 games available · since 2009`.
  String? get headline =>
      importPreviewHeadline(games, estimate: estimate, sinceYear: sinceYear);

  /// The one extra fact worth a line: the peak (Chess.com), the openings
  /// (ChessEver), or the split by clock.
  String? get detail {
    if (peak case final rating? when peakTimeControl != null) {
      return importPreviewPeak(rating, peakTimeControl!);
    }
    return importPreviewOpenings(openings) ??
        importPreviewBreakdown(byTimeControl);
  }

  /// `Lichess · @handle · ~12,000 games` for a known account not yet added.
  String knownAccountLine(PrepSource source, String handle) =>
      importKnownAccountLine(source.label, handle, games: games);
}

String _clockLabel(String key) => switch (key) {
  'ultraBullet' => 'UltraBullet',
  'correspondence' || 'daily' => 'Daily',
  _ => key.isEmpty ? key : '${key[0].toUpperCase()}${key.substring(1)}',
};

int? _year(Object? ms) => ms is num && ms > 0
    ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true).year
    : null;

/// Lichess `/api/user/{name}`: `count.all`, `createdAt`, and the rated
/// games of each standard perf.
PrepSourcePreview? prepPreviewFromLichess(Object? json) {
  if (json is! Map || json['closed'] == true || json['disabled'] == true) {
    return null;
  }
  final count = json['count'];
  final all = count is Map && count['all'] is num
      ? (count['all'] as num).toInt()
      : null;
  final perfs = json['perfs'];
  final split = <(String, int)>[
    if (perfs is Map)
      for (final key in const [
        'ultraBullet',
        'bullet',
        'blitz',
        'rapid',
        'classical',
        'correspondence',
      ])
        if (perfs[key] case final Map perf
            when perf['games'] is num && (perf['games'] as num) > 0)
          (_clockLabel(key), (perf['games'] as num).toInt()),
  ];
  if (all == null && split.isEmpty) return null;
  return PrepSourcePreview(
    games: all,
    sinceYear: _year(json['createdAt']),
    byTimeControl: split,
  );
}

/// Chess.com `/pub/player/{name}` (its `joined`, in seconds) and
/// `/stats`: wins, draws and losses summed per standard time class
/// (variants left out), and the best rating.
PrepSourcePreview? prepPreviewFromChessCom(Object? profile, Object? stats) {
  if (stats is! Map) return null;
  final split = <(String, int)>[];
  int? peak;
  String? peakClock;
  for (final key in const [
    'chess_bullet',
    'chess_blitz',
    'chess_rapid',
    'chess_daily',
  ]) {
    final bucket = stats[key];
    if (bucket is! Map) continue;
    final record = bucket['record'];
    if (record is Map) {
      var games = 0;
      for (final field in const ['win', 'loss', 'draw']) {
        if (record[field] is num) games += (record[field] as num).toInt();
      }
      if (games > 0) split.add((_clockLabel(key.substring(6)), games));
    }
    final best = bucket['best'];
    final rating = best is Map ? best['rating'] : null;
    if (rating is num && (peak == null || rating > peak)) {
      peak = rating.toInt();
      peakClock = key.substring(6);
    }
  }
  if (split.isEmpty && peak == null) return null;
  final joined = profile is Map ? profile['joined'] : null;
  return PrepSourcePreview(
    games: split.isEmpty ? null : split.fold<int>(0, (n, e) => n + e.$2),
    sinceYear: joined is num ? _year(joined * 1000) : null,
    byTimeControl: split,
    peak: peak,
    peakTimeControl: peakClock,
  );
}

/// Gamebase `/api/player/{id}/download-preview` (gamebase 1.36.0): the
/// unfiltered download's exact count, the first year, per clock, the peak
/// game rating and the top openings.
PrepSourcePreview? prepPreviewFromGamebase(Object? data) {
  if (data is! Map) return null;
  final total = data['totalGames'];
  if (total is! num) return null;
  final clocks = data['timeControls'];
  final openings = data['topOpenings'];
  return PrepSourcePreview(
    games: total.toInt(),
    estimate: false,
    sinceYear: data['firstYear'] is num
        ? (data['firstYear'] as num).toInt()
        : null,
    byTimeControl: [
      if (clocks is Map)
        for (final entry in clocks.entries)
          if (entry.value is num && (entry.value as num) > 0)
            (_clockLabel('${entry.key}'), (entry.value as num).toInt()),
    ],
    openings: [
      if (openings is List)
        for (final o in openings)
          if (o is Map && o['games'] is num)
            (
              (o['name'] as String?)?.trim().isNotEmpty == true
                  ? (o['name'] as String).trim()
                  : '${o['eco'] ?? ''}',
              (o['games'] as num).toInt(),
            ),
    ],
  );
}

/// One source to preview: an online handle, or a ChessEver player id.
typedef PrepPreviewKey = ({PrepSource source, String id});

const _userAgent =
    'ChessEverMobile/1.0 (https://chessever.com; support@chessever.com)';

/// Reads one source's preview. Tests replace it; under `flutter test`
/// the default reads nothing, so no widget test reaches the network.
typedef PrepPreviewFetcher =
    Future<PrepSourcePreview?> Function(Ref ref, PrepPreviewKey key);

final prepPreviewFetcherProvider = Provider<PrepPreviewFetcher>(
  (ref) => _fetchPreview,
);

Future<PrepSourcePreview?> _fetchPreview(Ref ref, PrepPreviewKey key) async {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  Future<Object?> read(Uri uri) async {
    final response = await http.get(
      uri,
      headers: const {'Accept': 'application/json', 'User-Agent': _userAgent},
    );
    return response.statusCode == 200 ? jsonDecode(response.body) : null;
  }

  switch (key.source) {
    case PrepSource.lichess:
      return prepPreviewFromLichess(
        await read(Uri.https('lichess.org', '/api/user/${key.id}')),
      );
    case PrepSource.chesscom:
      final name = key.id.toLowerCase();
      final results = await Future.wait([
        read(Uri.https('api.chess.com', '/pub/player/$name')),
        read(Uri.https('api.chess.com', '/pub/player/$name/stats')),
      ]);
      return prepPreviewFromChessCom(results[0], results[1]);
    case PrepSource.chessever:
      return prepPreviewFromGamebase(
        await ref
            .read(gamebaseRepositoryProvider)
            .getPlayerDownloadPreview(key.id),
      );
    case PrepSource.manual:
      return null;
  }
}

/// Previews by source, kept for the session (Gamebase caches its own an
/// hour). A source that cannot say reads as null: the screens keep their
/// own words then.
final prepSourcePreviewProvider =
    FutureProvider.family<PrepSourcePreview?, PrepPreviewKey>((ref, key) async {
      try {
        return await ref.read(prepPreviewFetcherProvider)(ref, key);
      } catch (error) {
        debugPrint('[MyPrep] preview unavailable: $error');
        return null;
      }
    });

/// The preview key of [account], or null for an imported PGN.
PrepPreviewKey? prepPreviewKeyOf(PrepAccount account) =>
    switch (account.source) {
      PrepSource.lichess ||
      PrepSource.chesscom => (source: account.source, id: account.username),
      PrepSource.chessever when account.externalId != null => (
        source: PrepSource.chessever,
        id: account.externalId!,
      ),
      _ => null,
    };
