import 'dart:async';

import 'package:chessever2/repository/supabase/supabase.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/standings_builder.dart';
import 'package:chessever2/screens/standings/team_standing_model.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:chessever2/utils/fide_time_control_pool.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Maps event / broadcast time-control labels to the FIDE rating bucket used
/// by `chess_players` (`standard` | `rapid` | `blitz`).
///
/// Accepts both the compact group_broadcast value (`"rapid"`) and free-form
/// clock strings (`"45 min + 10 sec"`, `"90min/40moves+…"`). When the string
/// is ambiguous we default to classical/standard — the majority of team
/// events.
String normalizeEventTimeControlBucket(String? raw) {
  final lower = (raw ?? '').trim().toLowerCase();
  if (lower.isEmpty) return 'standard';
  if (lower.contains('blitz') || lower.contains('bullet')) return 'blitz';
  if (lower.contains('rapid')) return 'rapid';
  if (lower.contains('classic') ||
      lower.contains('standard') ||
      lower.contains('classical')) {
    return 'standard';
  }
  // Bare enum from group_broadcasts.time_control.
  if (lower == 'blitz' || lower == 'bullet') return 'blitz';
  if (lower == 'rapid') return 'rapid';
  return 'standard';
}

/// The FIDE list a team's average is taken from: the section's own clock and
/// label first ([resolveTourFidePool]), the event's label only when the
/// section says nothing. The Croatian Team Championship 2026 is classical
/// under an event labelled rapid, which averaged rapid ratings.
String teamRatingPool({
  String? declared,
  String? clockText,
  String? eventTimeControl,
  String? sectionName,
}) {
  final label = eventTimeControl?.trim() ?? '';
  return resolveTourFidePool(
    declared: declared,
    clockText: clockText,
    eventLabel: label.isEmpty ? null : normalizeEventTimeControlBucket(label),
    sectionName: sectionName,
  );
}

/// Mean of strictly positive Elo values, rounded to the nearest integer.
/// Returns null when nothing usable is present.
int? averagePositiveRatings(Iterable<int> ratings) {
  var sum = 0;
  var count = 0;
  for (final r in ratings) {
    if (r > 0) {
      sum += r;
      count += 1;
    }
  }
  if (count == 0) return null;
  return (sum / count).round();
}

/// Synchronous roster average using the standings [PlayerStandingModel.score]
/// field (the tour feed's event-time-control rating). Instant UI fallback
/// while the FIDE batch is in flight.
int? teamAverageEloFromStandings(TeamStandingModel team) =>
    averagePositiveRatings(team.players.map((p) => p.score));

/// Formats an average Elo for compact UI (e.g. app bar): `"2654"` or `"—"`.
String formatTeamAvgElo(int? avg) => avg == null ? '—' : avg.toString();

int? _ratingFromChessPlayerRow(
  Map<String, dynamic> row,
  String timeControlBucket,
) {
  final raw = switch (timeControlBucket) {
    'rapid' => row['rapid_rating'],
    'blitz' => row['blitz_rating'],
    _ => row['rating'],
  };
  if (raw is int && raw > 0) return raw;
  if (raw is num && raw > 0) return raw.round();
  if (raw is String) {
    final parsed = int.tryParse(raw) ?? double.tryParse(raw)?.round();
    if (parsed != null && parsed > 0) return parsed;
  }
  return null;
}

/// Average Elo of a team's roster for the event's time control.
///
/// 1. Resolve the rating list of the team's section ([teamRatingPool])
/// 2. Batch-load `chess_players` ratings (standard / rapid / blitz) by FIDE id
/// 3. Per player: TC rating from FIDE → else standings score
/// 4. Mean of positive ratings
final teamAvgEloProvider = FutureProvider.autoDispose.family<int?, String>((
  ref,
  teamName,
) async {
  final trimmed = teamName.trim();
  if (trimmed.isEmpty) return null;

  TeamStandingModel? team = ref.watch(selectedTeamStandingProvider);
  if (team == null || team.teamName != trimmed) {
    final standings =
        ref.watch(selectedTeamStandingsProvider).valueOrNull;
    if (standings != null) {
      for (final t in standings) {
        if (t.teamName == trimmed) {
          team = t;
          break;
        }
      }
    }
  }
  if (team == null) return null;

  final fallback = teamAverageEloFromStandings(team);
  final broadcastTc = ref.watch(selectedBroadcastModelProvider)?.timeControl;
  // The section the open team card describes: another category of a Combined
  // event when it was opened from one, else the selected category.
  final otherTourId = ref.watch(selectedTeamTourIdProvider);
  // A record, so a reload of the same event does not refetch the ratings.
  final section = ref.watch(
    tourDetailScreenProvider.select((state) {
      final detail = state.valueOrNull;
      if (detail == null) return null;
      final tourId = otherTourId ?? detail.aboutTourModel.id;
      for (final tour in detail.tours) {
        if (tour.tour.id == tourId) {
          return (
            declared: tour.tour.info.fideTc,
            clock: tour.tour.info.tc,
            name: tour.tour.name,
          );
        }
      }
      return null;
    }),
  );
  final bucket = teamRatingPool(
    declared: section?.declared,
    clockText: section?.clock,
    eventTimeControl: broadcastTc,
    sectionName: section?.name,
  );

  final fideIds = <int>[
    for (final p in team.players)
      if (p.fideId != null && p.fideId! > 0) p.fideId!,
  ];
  if (fideIds.isEmpty) return fallback;

  try {
    final supabase = ref.read(supabaseProvider);
    // Same chunk/timeout policy as standings FIDE enrichment — a single large
    // inFilter can stall release HTTP without throwing.
    final byFide = <int, Map<String, dynamic>>{};
    final unique = fideIds.toSet().toList(growable: false);
    const chunkSize = kStandingsFideEloInFilterChunkSize;

    Future<void> loadChunks() async {
      for (var i = 0; i < unique.length; i += chunkSize) {
        final end =
            (i + chunkSize < unique.length) ? i + chunkSize : unique.length;
        final chunk = unique.sublist(i, end);
        final rows = await supabase
            .from('chess_players')
            .select('fideid, rating, rapid_rating, blitz_rating')
            .inFilter('fideid', chunk);
        for (final row in rows as List) {
          final map = Map<String, dynamic>.from(row as Map);
          final id = map['fideid'];
          final fideId =
              id is int
                  ? id
                  : id is num
                  ? id.toInt()
                  : int.tryParse('$id');
          if (fideId == null) continue;
          byFide[fideId] = map;
        }
      }
    }

    await loadChunks().timeout(kStandingsFideEloFetchTimeout);

    final ratings = <int>[];
    for (final p in team.players) {
      int? elo;
      final fid = p.fideId;
      if (fid != null && byFide.containsKey(fid)) {
        elo = _ratingFromChessPlayerRow(byFide[fid]!, bucket);
      }
      elo ??= p.score > 0 ? p.score : null;
      if (elo != null && elo > 0) ratings.add(elo);
    }
    return averagePositiveRatings(ratings) ?? fallback;
  } catch (_) {
    return fallback;
  }
});
