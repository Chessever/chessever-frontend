import 'package:chessever2/repository/supabase/tour/published_tiebreak.dart';
import 'package:chessever2/repository/supabase/tour/info64_source.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/utils/tour_names.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart';

class TournamentPlayer {
  final String? federation;
  final String name;
  final String? title;
  final int? fideId;
  final int played;
  final int? rating;
  final int? ratingDiff;
  final double? score;
  final int? performance;
  final String? team;

  /// Lichess-supplied 1-based standings position. Present whenever the
  /// broadcast feed has computed an official ranking (including custom
  /// scoring + official tiebreaks like DE/SB/KS that we cannot reproduce
  /// client-side). When every player in a tour has this, downstream code
  /// must trust the input order — see [PlayerTourScreenNotifier].
  final int? rank;
  final List<PublishedTiebreak> tiebreaks;

  /// Chess-Results starting-list number (SNo) and Club/City, published
  /// beside the official ranking.
  final int? startNumber;
  final String? club;

  TournamentPlayer({
    this.federation,
    required this.name,
    this.title,
    this.fideId,
    required this.played,
    this.rating,
    this.ratingDiff,
    this.score,
    this.performance,
    this.team,
    this.rank,
    this.tiebreaks = const [],
    this.startNumber,
    this.club,
  });

  /// Creates a TournamentPlayer from JSON map.
  ///
  /// Lichess broadcast standings nest per-time-control values:
  ///   "ratingDiff": absent at top level
  ///   "ratingDiffs": { "standard": 10 }      (or rapid / blitz)
  ///   "performances": { "standard": 3041 }
  /// chess-results / legacy payloads may instead emit flat
  /// `ratingDiff`/`performance` ints. We accept both, preferring the flat
  /// field when present and falling back to whichever time-control bucket
  /// is populated (Lichess only fills the bucket matching the tour TC).
  factory TournamentPlayer.fromJson(Map<String, dynamic> json) {
    return TournamentPlayer(
      federation: _text(json['fed']),
      name: _text(json['name']) ?? '',
      title: _text(json['title']),
      fideId: _parseInt(json['fideId']),
      played: _parseInt(json['played']) ?? 0,
      rating: _parseInt(json['rating']),
      ratingDiff:
          _parseInt(json['ratingDiff']) ?? _firstNumber(json['ratingDiffs']),
      score: _parseScore(json['score']), // Handle both int and double
      performance:
          _parseInt(json['performance']) ?? _firstNumber(json['performances']),
      team: _text(json['team']),
      rank: _parseInt(json['rank']),
      tiebreaks: PublishedTiebreak.parse(json['tiebreaks']),
      startNumber: _parseInt(json['startNumber']),
      club: _text(json['club']),
    );
  }

  /// Picks the first non-null numeric value out of a Lichess nested map keyed
  /// by time control (`standard`/`rapid`/`blitz`/`classical`). Lichess only
  /// populates the bucket matching the tour's actual time control, so any
  /// hit is the right one.
  static int? _firstNumber(dynamic value) {
    if (value is! Map) return null;
    for (final key in const ['standard', 'classical', 'rapid', 'blitz']) {
      final v = value[key];
      final parsed = _parseInt(v);
      if (parsed != null) return parsed;
    }
    for (final v in value.values) {
      final parsed = _parseInt(v);
      if (parsed != null) return parsed;
    }
    return null;
  }

  /// Helper method to parse score as double from various number types
  static double? _parseScore(dynamic score) {
    if (score == null) return null;
    if (score is double) return score;
    if (score is int) return score.toDouble();
    if (score is String) return double.tryParse(score);
    return null;
  }

  /// Converts TournamentPlayer to JSON map
  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = {'name': name, 'played': played};

    if (federation != null) data['fed'] = federation;
    if (title != null) data['title'] = title;
    if (fideId != null) data['fideId'] = fideId;
    if (rating != null) data['rating'] = rating;
    if (ratingDiff != null) data['ratingDiff'] = ratingDiff;
    if (score != null) data['score'] = score;
    if (performance != null) data['performance'] = performance;
    if (team != null) data['team'] = team;
    if (rank != null) data['rank'] = rank;
    if (tiebreaks.isNotEmpty) {
      data['tiebreaks'] = tiebreaks.map((t) => t.toJson()).toList();
    }
    if (startNumber != null) data['startNumber'] = startNumber;
    if (club != null) data['club'] = club;

    return data;
  }

  /// Creates an empty TournamentPlayer with default values
  factory TournamentPlayer.empty() {
    return TournamentPlayer(name: '', played: 0);
  }

  /// Checks if this is an empty/default player
  bool get isEmpty => name.isEmpty && played == 0;

  /// Gets display name with title if available
  String get displayName {
    if (title != null && title!.isNotEmpty) {
      return '$title $name';
    }
    return name;
  }

  /// Gets rating change as a formatted string with + or - sign
  String get ratingChangeString {
    if (ratingDiff == null) return '';
    if (ratingDiff! > 0) return '+$ratingDiff';
    return ratingDiff.toString();
  }

  /// Gets score as a formatted string (e.g., "2.0", "1.5")
  String get scoreString {
    if (score == null) return '';
    // Show one decimal place if not a whole number, otherwise show as integer
    return score! % 1 == 0
        ? score!.toInt().toString()
        : score!.toStringAsFixed(1);
  }

  /// Gets score percentage (score/played * 100)
  double? get scorePercentage {
    if (score == null || played == 0) return null;
    return (score! / played) * 100;
  }

  /// Gets score percentage as formatted string
  String get scorePercentageString {
    final percentage = scorePercentage;
    if (percentage == null) return '';
    return '${percentage.toStringAsFixed(1)}%';
  }

  /// Checks if player has a FIDE rating
  bool get hasRating => rating != null && rating! > 0;

  /// Checks if player has a title
  bool get hasTitle => title != null && title!.isNotEmpty;

  /// Checks if player has a score
  bool get hasScore => score != null;

  /// Checks if player has a performance rating
  bool get hasPerformance => performance != null && performance! > 0;

  /// Gets performance rating difference from current rating
  int? get performanceRatingDiff {
    if (performance == null || rating == null) return null;
    return performance! - rating!;
  }

  /// Gets performance rating difference as formatted string
  String get performanceRatingDiffString {
    final diff = performanceRatingDiff;
    if (diff == null) return '';
    if (diff > 0) return '+$diff';
    return diff.toString();
  }

  @override
  String toString() {
    return 'TournamentPlayer(name: $name, federation: $federation, title: $title, '
        'fideId: $fideId, played: $played, rating: $rating, ratingDiff: $ratingDiff, '
        'score: $score, performance: $performance)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TournamentPlayer &&
        other.federation == federation &&
        other.name == name &&
        other.title == title &&
        other.fideId == fideId &&
        other.played == played &&
        other.rating == rating &&
        other.ratingDiff == ratingDiff &&
        other.score == score &&
        other.performance == performance &&
        other.rank == rank &&
        other.team == team &&
        other.startNumber == startNumber &&
        other.club == club &&
        PublishedTiebreak.same(other.tiebreaks, tiebreaks);
  }

  @override
  int get hashCode {
    return federation.hashCode ^
        name.hashCode ^
        title.hashCode ^
        fideId.hashCode ^
        played.hashCode ^
        rating.hashCode ^
        ratingDiff.hashCode ^
        score.hashCode ^
        performance.hashCode ^
        team.hashCode ^
        rank.hashCode ^
        startNumber.hashCode ^
        club.hashCode ^
        Object.hashAll(tiebreaks);
  }

  /// Creates a copy of this player with updated fields
  TournamentPlayer copyWith({
    String? federation,
    String? name,
    String? title,
    int? fideId,
    int? played,
    int? rating,
    int? ratingDiff,
    double? score,
    int? performance,
    String? team,
    int? rank,
    List<PublishedTiebreak>? tiebreaks,
    int? startNumber,
    String? club,
  }) {
    return TournamentPlayer(
      federation: federation ?? this.federation,
      name: name ?? this.name,
      title: title ?? this.title,
      fideId: fideId ?? this.fideId,
      played: played ?? this.played,
      rating: rating ?? this.rating,
      ratingDiff: ratingDiff ?? this.ratingDiff,
      score: score ?? this.score,
      performance: performance ?? this.performance,
      team: team ?? this.team,
      rank: rank ?? this.rank,
      tiebreaks: tiebreaks ?? this.tiebreaks,
      startNumber: startNumber ?? this.startNumber,
      club: club ?? this.club,
    );
  }
}

// Example usage and helper functions:

/// Parses a list of tournament players from JSON
List<TournamentPlayer> parsePlayersFromJson(List<dynamic> jsonList) {
  return [
    for (final json in jsonList)
      if (json is Map)
        TournamentPlayer.fromJson(Map<String, dynamic>.from(json)),
  ];
}

String? _text(dynamic value) {
  if (value is String) return value;
  if (value is num) return value.toString();
  return null;
}

int? _parseInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// Filters players by minimum rating
List<TournamentPlayer> filterByMinRating(
  List<TournamentPlayer> players,
  int minRating,
) {
  return players
      .where((player) => player.hasRating && player.rating! >= minRating)
      .toList();
}

/// Filters players by minimum score
List<TournamentPlayer> filterByMinScore(
  List<TournamentPlayer> players,
  double minScore,
) {
  return players
      .where((player) => player.hasScore && player.score! >= minScore)
      .toList();
}

/// Groups players by federation
Map<String, List<TournamentPlayer>> groupByFederation(
  List<TournamentPlayer> players,
) {
  final Map<String, List<TournamentPlayer>> grouped = {};

  for (final player in players) {
    final fed = player.federation ?? 'Unknown';
    grouped.putIfAbsent(fed, () => []).add(player);
  }

  return grouped;
}

/// Sorts players by rating (highest first)
List<TournamentPlayer> sortByRating(List<TournamentPlayer> players) {
  final List<TournamentPlayer> sorted = List.from(players);
  sorted.sort((a, b) {
    // Players without ratings go to the end
    if (a.rating == null && b.rating == null) return 0;
    if (a.rating == null) return 1;
    if (b.rating == null) return -1;
    return b.rating!.compareTo(a.rating!);
  });
  return sorted;
}

/// Sorts players by score (highest first)
List<TournamentPlayer> sortByScore(List<TournamentPlayer> players) {
  final List<TournamentPlayer> sorted = List.from(players);
  sorted.sort((a, b) {
    // Players without scores go to the end
    if (a.score == null && b.score == null) return 0;
    if (a.score == null) return 1;
    if (b.score == null) return -1;
    return b.score!.compareTo(a.score!);
  });
  return sorted;
}

/// Sorts players by performance rating (highest first)
List<TournamentPlayer> sortByPerformance(List<TournamentPlayer> players) {
  final List<TournamentPlayer> sorted = List.from(players);
  sorted.sort((a, b) {
    // Players without performance ratings go to the end
    if (a.performance == null && b.performance == null) return 0;
    if (a.performance == null) return 1;
    if (b.performance == null) return -1;
    return b.performance!.compareTo(a.performance!);
  });
  return sorted;
}

/// Independently ranked organizer section. Its rank is local to this table.
class OfficialPlayerSection {
  const OfficialPlayerSection({
    required this.id,
    required this.name,
    required this.sourceUrl,
    required this.players,
  });
  final String id;
  final String name;
  final String sourceUrl;
  final List<TournamentPlayer> players;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sourceUrl': sourceUrl,
    'players': players.map((p) => p.toJson()).toList(),
  };

  static List<OfficialPlayerSection> parse(dynamic raw, String? standingsUrl) {
    if (raw is! Map ||
        raw['source'] != 'chess-results' ||
        raw['sourceUrl'] != standingsUrl ||
        DateTime.tryParse('${raw['fetchedAt']}') == null) {
      return const [];
    }
    final sections = raw['sections'];
    if (sections is! List || sections.length < 2 || sections.length > 32) {
      return const [];
    }
    final ids = <String>{};
    final result = <OfficialPlayerSection>[];
    for (final section in sections) {
      if (section is! Map ||
          section['id'] is! String ||
          section['name'] is! String ||
          section['sourceUrl'] is! String ||
          section['players'] is! List) {
        return const [];
      }
      final id = section['id'] as String;
      final name = section['name'] as String;
      final url = section['sourceUrl'] as String;
      final uri = Uri.tryParse(url);
      if (name.trim().isEmpty ||
          !ids.add(id) ||
          uri == null ||
          uri.scheme != 'https' ||
          !(uri.host == 'chess-results.com' ||
              RegExp(r'^s\d+\.chess-results\.com$').hasMatch(uri.host)) ||
          uri.path != '/tnr$id.aspx') {
        return const [];
      }
      final players = <TournamentPlayer>[];
      // An official section owns its ranks, including skipped knockout places.
      var previousRank = 0;
      final identities = <String>{};
      for (final row in section['players'] as List) {
        if (row is! Map ||
            row['name'] is! String ||
            (row['name'] as String).trim().isEmpty ||
            row['rank'] is! int ||
            row['score'] is! num ||
            row['played'] is! int) {
          return const [];
        }
        final rank = row['rank'] as int;
        if (rank < 1 ||
            rank < previousRank ||
            (players.isEmpty && rank != 1) ||
            rank > (section['players'] as List).length ||
            !(row['score'] as num).isFinite ||
            (row['score'] as num) < 0 ||
            (row['played'] as int) < 0) {
          return const [];
        }
        final player = TournamentPlayer.fromJson(
          Map<String, dynamic>.from(row),
        );
        final identity = player.fideId == null
            ? player.name.toLowerCase().trim()
            : '${player.fideId}';
        if (!identities.add(identity)) {
          return const [];
        }
        previousRank = rank;
        players.add(player);
      }
      if (players.isEmpty) {
        return const [];
      }
      result.add(
        OfficialPlayerSection(
          id: id,
          name: name,
          sourceUrl: url,
          players: List.unmodifiable(players),
        ),
      );
    }
    return List.unmodifiable(result);
  }
}

class TourInfo {
  final String? tc; // Time control (e.g., "90 min + 30 sec / move")
  final String? fideTc; // FIDE time control category (standard, rapid, blitz)
  final String? format; // Tournament format (e.g., "9-round Swiss")
  final String? players; // Notable players (comma-separated string)
  final String? website; // Tournament website

  /// Where ChessEver takes the games from when it writes the event itself
  /// ("Chess.com live PGN"). Null for an event relayed from Lichess.
  final String? source;
  final String? location; // Tournament location
  final String? timeZone; // Time zone
  final String? standings; // Standings URL
  // Set by the data hub when it reorders [Tour.players] from an external
  // source (currently 'chess-results'). Absent => Lichess-feed order, and
  // consumers should compute their own standings.
  final String? standingsSource;
  final DateTime? standingsUpdatedAt;
  // Lichess `BroadcastTour.teamTable` ("Show a team leaderboard"), copied
  // verbatim by the data hub into `tours.info.teamTable`. Older tours were
  // ingested before the hub started stamping it, so ABSENT means unknown —
  // never false. Kept nullable to preserve that distinction.
  final bool? teamTable;

  /// Lichess `BroadcastTour.customScoring` — `{ white: {win, draw}, black: … }`.
  final Map<String, dynamic>? customScoring;

  /// ChessEver `tours.info.teamScoring` — board points plus match points.
  final Map<String, dynamic>? teamScoring;

  /// Complete organizer table with source, round and fetch timestamp.
  final Map<String, dynamic>? officialTeamStandings;
  final Map<String, dynamic>? officialPlayerStandingsSections;

  /// Organizer-authored kickoffs for individual matches in a shared round.
  final List<Map<String, dynamic>> matchSchedule;

  /// Confirmed match finals and organizer seed order for shared-round knockouts.
  final Map<String, dynamic>? matchPlayBracket;

  /// Sides played by two or more people together (`info.consultationPairs`),
  /// keyed by the exact side string. Empty for every other tour. See
  /// `lib/utils/consultation_pairs.dart`.
  final ConsultationPairs consultationPairs;

  List<OfficialPlayerSection> get playerStandingSections =>
      OfficialPlayerSection.parse(officialPlayerStandingsSections, standings);

  const TourInfo({
    this.tc,
    this.fideTc,
    this.format,
    this.players,
    this.website,
    this.source,
    this.location,
    this.timeZone,
    this.standings,
    this.standingsSource,
    this.standingsUpdatedAt,
    this.teamTable,
    this.customScoring,
    this.teamScoring,
    this.officialTeamStandings,
    this.officialPlayerStandingsSections,
    this.matchSchedule = const [],
    this.matchPlayBracket,
    this.consultationPairs = ConsultationPairs.none,
  });

  /// Every field is read leniently: `tours.info` is free-form JSON written by
  /// several tools, and one wrongly-typed value (e.g. `players: 171` on the
  /// 2026 Russian Rapid/Blitz tours) must never make the whole event fail to
  /// load. Wrong types degrade to a string or null instead of throwing.
  factory TourInfo.fromJson(Map<String, dynamic> json) {
    return TourInfo(
      tc: _asText(json['tc']),
      // Lichess writes `fideTC`; rows from before 2026 carry `fideTc`.
      fideTc: _asText(json['fideTC']) ?? _asText(json['fideTc']),
      format: _asText(json['format']),
      players: _asText(json['players']),
      website: _asText(json['website']),
      source: _asText(json['source']),
      location: _asText(json['location']),
      timeZone: _asText(json['timeZone']),
      standings: _asText(json['standings']),
      standingsSource: _asText(json['standingsSource']),
      standingsUpdatedAt: _parseTimestamp(json['standingsUpdatedAt']),
      teamTable: json['teamTable'] is bool ? json['teamTable'] as bool : null,
      customScoring: _asStringKeyMap(json['customScoring']),
      teamScoring: _asStringKeyMap(json['teamScoring']),
      matchPlayBracket: _asStringKeyMap(json['matchPlayBracket']),
      officialTeamStandings: _asStringKeyMap(json['officialTeamStandings']),
      officialPlayerStandingsSections: _asStringKeyMap(
        json['officialPlayerStandingsSections'],
      ),
      matchSchedule: json['matchSchedule'] is List
          ? [
              for (final row in (json['matchSchedule'] as List).take(256))
                if (row is Map<String, dynamic>) row,
            ]
          : const [],
      consultationPairs: ConsultationPairs.parse(json['consultationPairs']),
    );
  }

  static String? _asText(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    if (value is List) {
      final parts = value
          .where((e) => e is String || e is num)
          .map((e) => e.toString())
          .toList();
      return parts.isEmpty ? null : parts.join(', ');
    }
    return null;
  }

  static Map<String, dynamic>? _asStringKeyMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  static DateTime? _parseTimestamp(dynamic v) {
    if (v is String && v.isNotEmpty) return DateTime.tryParse(v);
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      if (tc != null) 'tc': tc,
      if (fideTc != null) 'fideTc': fideTc,
      if (format != null) 'format': format,
      if (players != null) 'players': players,
      if (website != null) 'website': website,
      if (source != null) 'source': source,
      if (location != null) 'location': location,
      if (timeZone != null) 'timeZone': timeZone,
      if (standings != null) 'standings': standings,
      if (standingsSource != null) 'standingsSource': standingsSource,
      if (standingsUpdatedAt != null)
        'standingsUpdatedAt': standingsUpdatedAt!.toIso8601String(),
      if (teamTable != null) 'teamTable': teamTable,
      if (customScoring != null) 'customScoring': customScoring,
      if (teamScoring != null) 'teamScoring': teamScoring,
      if (officialTeamStandings != null)
        'officialTeamStandings': officialTeamStandings,
      if (officialPlayerStandingsSections != null)
        'officialPlayerStandingsSections': officialPlayerStandingsSections,
      if (matchSchedule.isNotEmpty) 'matchSchedule': matchSchedule,
      if (matchPlayBracket != null) 'matchPlayBracket': matchPlayBracket,
      if (consultationPairs.isNotEmpty)
        'consultationPairs': consultationPairs.toJson(),
    };
  }

  // Helper method to get players as a list
  List<String> get playersList {
    if (players == null || players!.isEmpty) return [];
    return players!.split(', ').map((p) => p.trim()).toList();
  }

  @override
  String toString() {
    return 'TourInfo(format: $format, tc: $tc, location: $location)';
  }
}

class TourModel {
  final Tour tour;
  final RoundStatus roundStatus;

  TourModel({required this.tour, required this.roundStatus});
}

class Tour {
  final String id;
  final String name;
  final String slug;
  final TourInfo info;
  final DateTime createdAt;
  final String url;
  final int tier;
  final List<DateTime> dates;
  final String? image;
  final List<TournamentPlayer> players;
  final List<String>? search;
  final String? groupBroadcastId;
  final int? avgElo;

  /// The database's `tours.is_mirror`: an organizer section that repeats the
  /// boards of the real sections beside it (a "Combined" section). Its games
  /// are copies, so a view spanning several sections must leave it out.
  final bool isMirror;

  Tour({
    required this.id,
    required this.name,
    required this.slug,
    required this.info,
    required this.createdAt,
    required this.url,
    required this.tier,
    required this.dates,
    this.image,
    required this.players,
    this.search,
    this.groupBroadcastId,
    this.avgElo,
    this.isMirror = false,
  });

  /// Build a synthetic Tour for a gamebase-only event so it can render in the
  /// real tournament detail screen. [TourInfo] is the only way to construct
  /// one outside this file.
  factory Tour.virtual({
    required String id,
    required String name,
    required String slug,
    required List<DateTime> dates,
    required List<TournamentPlayer> players,
    String? format,
    String? timeControl,
    String? location,
    String? image,
    int? avgElo,
  }) {
    return Tour(
      id: id,
      name: name,
      slug: slug,
      info: TourInfo(format: format, fideTc: timeControl, location: location),
      createdAt: DateTime.now(),
      url: '',
      tier: 0,
      dates: dates,
      image: image,
      players: players,
      groupBroadcastId: id,
      avgElo: avgElo,
    );
  }

  factory Tour.fromJson(Map<String, dynamic> json) {
    final playersRaw = json['players'];
    final playersList = playersRaw is List ? playersRaw : const <dynamic>[];

    final tour = Tour(
      id: json['id'] as String,
      name: json['name'] as String,
      slug: json['slug'] as String,
      info: TourInfo.fromJson(
        TourInfo._asStringKeyMap(json['info']) ?? const <String, dynamic>{},
      ),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      url: json['url']?.toString() ?? '',
      tier: _parseInt(json['tier']) ?? 0,
      dates: [
        for (final date in json['dates'] is List ? json['dates'] as List : [])
          ?DateTime.tryParse(date?.toString() ?? ''),
      ],
      image: json['image'] is String ? json['image'] as String : null,
      players: parsePlayersFromJson(playersList),
      search: json['search'] is List
          ? [
              for (final e in json['search'] as List)
                if (e is String) e,
            ]
          : null,
      groupBroadcastId: json['group_broadcast_id'] is String
          ? json['group_broadcast_id'] as String
          : null,
      avgElo: _parseInt(json['avg_elo']),
      isMirror: json['is_mirror'] == true,
    );
    // Lets a surface that only holds one of its games print the event's name.
    TourNames.record(tour.id, tour.name);
    // Lets any surface holding one of this tour's games find a side's pair.
    // A tour without pairs records nothing (or drops pairs it used to have).
    ConsultationPairRegistry.instance.record(
      tour.id,
      tour.info.consultationPairs,
    );
    return tour;
  }

  /// Parses a PostgREST row list, skipping (and logging) any row that still
  /// cannot be read, so one malformed tour never blanks a whole event.
  static List<Tour> listFromJson(dynamic rows) {
    if (rows is! List) return const [];
    final tours = <Tour>[];
    for (final row in rows) {
      final tour = tryFromJson(row);
      if (tour != null) tours.add(tour);
    }
    return tours;
  }

  static Tour? tryFromJson(dynamic row) {
    if (row is! Map) return null;
    try {
      return Tour.fromJson(Map<String, dynamic>.from(row));
    } catch (e, st) {
      debugPrint('Tour.fromJson skipped ${row['id']}: $e\n$st');
      return null;
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'slug': slug,
      'info': info.toJson(),
      'created_at': createdAt.toIso8601String(),
      'url': url,
      'tier': tier,
      'dates': dates.map((date) => date.toIso8601String()).toList(),
      'image': image,
      'players': players.map((player) => player.toJson()).toList(),
      'search': search,
      'group_broadcast_id': groupBroadcastId,
      'avg_elo': avgElo,
      'is_mirror': isMirror,
    };
  }

  /// True when the data hub has populated [players] in canonical ranking
  /// order from an external source (currently chess-results.com). Standings
  /// consumers should skip their own re-sort and trust the array order.
  /// False for past tours that pre-date the data hub PR, future tours, and
  /// tours mid-round-1 where no game has finished + 20 min yet.
  bool get usesExternalStandings =>
      (info.standingsSource == 'chess-results' ||
          (info.standingsSource == 'info64' &&
              info64EventUrl(info.standings) != null)) &&
      info.standingsUpdatedAt != null;

  /// Human-readable name of the standings source, or null when standings are
  /// computed client-side.
  String? get standingsSourceLabel => usesExternalStandings
      ? (info.standingsSource == 'info64' ? 'info64.org' : 'chess-results.com')
      : null;

  // Format time until start
  static String timeUntilStart(List<DateTime> dates) {
    if (dates.isEmpty) {
      return "Starts in 3 days"; // Fallback
    }

    final startDateTime = dates.first;
    final now = DateTime.now();

    // If the start time has already passed
    if (startDateTime.isBefore(now)) {
      return "Started";
    }

    final difference = startDateTime.difference(now);
    final days = difference.inDays;

    if (days < 30) {
      // Less than 30 days - show in days
      if (days == 0) {
        final hours = difference.inHours;
        if (hours == 0) {
          final minutes = difference.inMinutes;
          return "Starts in $minutes minute${minutes == 1 ? '' : 's'}";
        }
        return "Starts in $hours hour${hours == 1 ? '' : 's'}";
      } else if (days == 1) {
        return "Starts in 1 day";
      } else {
        return "Starts in $days days";
      }
    } else if (days < 365) {
      // Between 30 days and 365 days - show in months
      final months = (days / 30).round();
      return "Starts in $months month${months == 1 ? '' : 's'}";
    } else {
      // More than 365 days - show in years
      final years = (days / 365).round();
      return "Starts in $years year${years == 1 ? '' : 's'}";
    }
  }

  // Get time until start for this tournament
  String get timeUntilStartString => timeUntilStart(dates);

  // Format start date as "Jun 21"
  String get startDateFormatted {
    if (dates.isEmpty) return '';
    return DateFormat('MMM d').format(dates.first);
  }

  String get dateRangeFormatted {
    if (dates.isEmpty) return '';
    if (dates.length == 1) {
      return DateFormat('MMM d, yyyy').format(dates.first);
    }

    final startDate = dates.first;
    final endDate = dates.last;

    // Same year
    if (startDate.year == endDate.year) {
      // Same month
      if (startDate.month == endDate.month) {
        if (startDate.day == endDate.day) {
          return DateFormat('MMM d, yyyy').format(startDate);
        }
        final startDay = DateFormat('MMM d').format(startDate);
        final endDay = DateFormat('d').format(endDate);
        final year = DateFormat('yyyy').format(startDate);
        return '$startDay - $endDay, $year';
      }
      // Different month, same year
      else {
        final start = DateFormat('MMM d').format(startDate);
        final end = DateFormat('MMM d').format(endDate);
        final year = DateFormat('yyyy').format(startDate);
        return '$start - $end, $year';
      }
    }
    // Different year
    else {
      final start = DateFormat('MMM d, yyyy').format(startDate);
      final end = DateFormat('MMM d, yyyy').format(endDate);
      return '$start - $end';
    }
  }

  // Get tournament duration in days
  int get durationInDays {
    if (dates.length < 2) return 1;
    return dates.last.difference(dates.first).inDays + 1;
  }

  // Check if tournament is single day
  bool get isSingleDay => dates.length == 1 || durationInDays == 1;

  // Get notable players list from info
  List<String> get notablePlayers => info.playersList;

  // PLAYER-RELATED METHODS

  /// Get players sorted by rating (highest first)
  List<TournamentPlayer> get playersByRating => sortByRating(players);

  /// Get players sorted by score (highest first)
  List<TournamentPlayer> get playersByScore => sortByScore(players);

  /// Get players sorted by performance (highest first)
  List<TournamentPlayer> get playersByPerformance => sortByPerformance(players);

  /// Get players grouped by federation
  Map<String, List<TournamentPlayer>> get playersByFederation =>
      groupByFederation(players);

  /// Get total number of players
  int get totalPlayers => players.length;

  /// Get number of rated players
  int get ratedPlayersCount => players.where((p) => p.hasRating).length;

  /// Get number of titled players
  int get titledPlayersCount => players.where((p) => p.hasTitle).length;

  /// Get number of players with scores
  int get playersWithScoreCount => players.where((p) => p.hasScore).length;

  /// Get number of players with performance ratings
  int get playersWithPerformanceCount =>
      players.where((p) => p.hasPerformance).length;

  /// Calculate average rating of all rated players
  double? get averageRating {
    final ratedPlayers = players.where((p) => p.hasRating).toList();
    if (ratedPlayers.isEmpty) return null;

    final sum = ratedPlayers.fold<int>(0, (sum, p) => sum + p.rating!);
    return sum / ratedPlayers.length;
  }

  /// Calculate average score of all players with scores
  double? get averageScore {
    final scoredPlayers = players.where((p) => p.hasScore).toList();
    if (scoredPlayers.isEmpty) return null;

    final sum = scoredPlayers.fold<double>(0, (sum, p) => sum + p.score!);
    return sum / scoredPlayers.length;
  }

  /// Calculate average performance rating of all players with performance
  double? get averagePerformance {
    final performancePlayers = players.where((p) => p.hasPerformance).toList();
    if (performancePlayers.isEmpty) return null;

    final sum = performancePlayers.fold<int>(
      0,
      (sum, p) => sum + p.performance!,
    );
    return sum / performancePlayers.length;
  }

  /// Get highest rated player
  TournamentPlayer? get highestRatedPlayer {
    final ratedPlayers = players.where((p) => p.hasRating).toList();
    if (ratedPlayers.isEmpty) return null;

    return ratedPlayers.reduce((a, b) => a.rating! > b.rating! ? a : b);
  }

  /// Get highest scoring player
  TournamentPlayer? get highestScoringPlayer {
    final scoredPlayers = players.where((p) => p.hasScore).toList();
    if (scoredPlayers.isEmpty) return null;

    return scoredPlayers.reduce((a, b) => a.score! > b.score! ? a : b);
  }

  /// Get player with highest performance
  TournamentPlayer? get bestPerformancePlayer {
    final performancePlayers = players.where((p) => p.hasPerformance).toList();
    if (performancePlayers.isEmpty) return null;

    return performancePlayers.reduce(
      (a, b) => a.performance! > b.performance! ? a : b,
    );
  }

  /// Get players from a specific federation
  List<TournamentPlayer> playersFromFederation(String federation) {
    return players.where((p) => p.federation == federation).toList();
  }

  /// Get players with specific title
  List<TournamentPlayer> playersWithTitle(String title) {
    return players.where((p) => p.title == title).toList();
  }

  /// Get players with rating in range
  List<TournamentPlayer> playersInRatingRange(int minRating, int maxRating) {
    return players
        .where(
          (p) =>
              p.hasRating && p.rating! >= minRating && p.rating! <= maxRating,
        )
        .toList();
  }

  /// Get players with score in range
  List<TournamentPlayer> playersInScoreRange(double minScore, double maxScore) {
    return players
        .where(
          (p) => p.hasScore && p.score! >= minScore && p.score! <= maxScore,
        )
        .toList();
  }

  /// Get federation statistics
  Map<String, int> get federationStats {
    final Map<String, int> stats = {};
    for (final player in players) {
      final fed = player.federation ?? 'Unknown';
      stats[fed] = (stats[fed] ?? 0) + 1;
    }
    return stats;
  }

  /// Get title statistics
  Map<String, int> get titleStats {
    final Map<String, int> stats = {};
    for (final player in players) {
      if (player.hasTitle) {
        final title = player.title!;
        stats[title] = (stats[title] ?? 0) + 1;
      }
    }
    return stats;
  }

  /// Search players by name (case insensitive)
  List<TournamentPlayer> searchPlayers(String query) {
    if (query.isEmpty) return players;

    final lowerQuery = query.toLowerCase();
    return players
        .where((p) => p.name.toLowerCase().contains(lowerQuery))
        .toList();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Tour && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}

// Extension for better date comparison
extension DateTimeExtension on DateTime {
  bool isSameDay(DateTime other) {
    return year == other.year && month == other.month && day == other.day;
  }
}
