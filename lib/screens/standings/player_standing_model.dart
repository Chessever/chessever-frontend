import 'package:chessever2/repository/supabase/tour/published_tiebreak.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';

class PlayerStandingModel {
  final String countryCode;
  final String? title;
  final String name;
  final int score;
  final int scoreChange;
  final bool hasRatingDiff;

  /// The player's chess.com rating at the start of a chess.com event and what
  /// the event changed, shown there instead of [score] and [scoreChange].
  /// Those stay FIDE's: a profile or a favorite made from the row reads them.
  final int? onlineRating;
  final int? onlineRatingChange;

  /// The rating the event's own pages show; null when there is none.
  int? get shownRating => onlineRating ?? (hasRating ? score : null);
  int? get shownRatingChange => onlineRating != null
      ? onlineRatingChange
      : hasRatingDiff
      ? scoreChange
      : null;

  /// False when the source had no rating at all. [score] then holds 0 only so
  /// sorting keeps treating the player as lowest; the row leaves the rating
  /// blank, like Chess-Results, instead of printing a rating of 0.
  final bool hasRating;
  final String? matchScore;
  final int? fideId;
  final String? gamebasePlayerId;
  final String? memorialSourceIdentity;
  final String? memorialRouteId;

  /// Team name for team events; null for individual events. Carried so team
  /// standings can group individual rows under their club.
  final String? team;

  /// 1-based position in the *unfiltered* sorted standings. Preserved across
  /// search so filtered results still display the player's overall standing
  /// (e.g. "#42") instead of re-numbering the filtered list from 1.
  final int? overallRank;
  final List<PublishedTiebreak> tiebreaks;

  /// Chess-Results start number (SNo) and Club/City.
  final int? startNumber;
  final String? club;

  const PlayerStandingModel({
    required this.countryCode,
    this.title,
    required this.name,
    required this.score,
    required this.scoreChange,
    this.hasRatingDiff = true,
    this.hasRating = true,
    required this.matchScore,
    this.fideId,
    this.gamebasePlayerId,
    this.memorialSourceIdentity,
    this.memorialRouteId,
    this.team,
    this.overallRank,
    this.tiebreaks = const [],
    this.startNumber,
    this.club,
    this.onlineRating,
    this.onlineRatingChange,
  });

  factory PlayerStandingModel.fromPlayer(TournamentPlayer player) {
    return PlayerStandingModel(
      countryCode: player.federation ?? '',
      title: player.title,
      name: player.name,
      score: player.rating ?? 0, // ELO rating for display
      scoreChange: player.ratingDiff ?? 0,
      hasRatingDiff: player.ratingDiff != null,
      hasRating: player.rating != null,
      matchScore: _formatTournamentScore(player.score, player.played),
      fideId: player.fideId,
      gamebasePlayerId: null,
      team: player.team,
      tiebreaks: player.tiebreaks,
      startNumber: player.startNumber,
      club: player.club,
    );
  }

  /// Formats tournament score as "score / games_played" or null if no score.
  ///
  /// A published table can rank a player without a games count (Chess-Results
  /// rows the broadcast never paired). Show the score alone rather than
  /// "4.5 / 0".
  static String? _formatTournamentScore(double? score, int played) {
    if (score == null) {
      return played > 0 ? '0.0 / $played' : null;
    }

    // Format score with 1 decimal place if needed, otherwise as integer
    final scoreStr = score % 1 == 0
        ? score.toInt().toString()
        : score.toStringAsFixed(1);
    return played > 0 ? '$scoreStr / $played' : scoreStr;
  }

  // Copy with method to create a new instance with some changes
  PlayerStandingModel copyWith({
    String? countryCode,
    String? title,
    String? name,
    int? score,
    int? scoreChange,
    bool? hasRatingDiff,
    bool? hasRating,
    String? matchScore,
    int? fideId,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
    String? team,
    int? overallRank,
    List<PublishedTiebreak>? tiebreaks,
    int? startNumber,
    String? club,
    int? onlineRating,
    int? onlineRatingChange,
  }) {
    return PlayerStandingModel(
      countryCode: countryCode ?? this.countryCode,
      title: title ?? this.title,
      name: name ?? this.name,
      score: score ?? this.score,
      scoreChange: scoreChange ?? this.scoreChange,
      hasRatingDiff: hasRatingDiff ?? this.hasRatingDiff,
      hasRating: hasRating ?? this.hasRating,
      matchScore: matchScore ?? this.matchScore,
      fideId: fideId ?? this.fideId,
      gamebasePlayerId: gamebasePlayerId ?? this.gamebasePlayerId,
      memorialSourceIdentity:
          memorialSourceIdentity ?? this.memorialSourceIdentity,
      memorialRouteId: memorialRouteId ?? this.memorialRouteId,
      team: team ?? this.team,
      overallRank: overallRank ?? this.overallRank,
      tiebreaks: tiebreaks ?? this.tiebreaks,
      startNumber: startNumber ?? this.startNumber,
      club: club ?? this.club,
      onlineRating: onlineRating ?? this.onlineRating,
      onlineRatingChange: onlineRatingChange ?? this.onlineRatingChange,
    );
  }

  factory PlayerStandingModel.fromJson(Map<String, dynamic> json) {
    return PlayerStandingModel(
      countryCode: (json['countryCode'] as String?) ?? '',
      title: json['title'] as String?,
      name: (json['name'] as String?) ?? 'Unknown',
      score: (json['score'] as int?) ?? 0,
      scoreChange: (json['scoreChange'] as int?) ?? 0,
      hasRatingDiff:
          json['hasRatingDiff'] as bool? ?? json['scoreChange'] != null,
      hasRating: json['hasRating'] as bool? ?? true,
      matchScore: json['matchScore'] as String?,
      fideId: json['fideId'] as int?,
      gamebasePlayerId: json['gamebasePlayerId'] as String?,
      memorialSourceIdentity: json['memorialSourceIdentity'] as String?,
      memorialRouteId: json['memorialRouteId'] as String?,
      team: json['team'] as String?,
      overallRank: json['overallRank'] as int?,
      tiebreaks: PublishedTiebreak.parse(json['tiebreaks']),
      startNumber: (json['startNumber'] as num?)?.toInt(),
      club: json['club'] as String?,
    );
  }

  // Method to convert PlayerStanding object to JSON
  Map<String, dynamic> toJson() {
    return {
      'countryCode': countryCode,
      'title': title,
      'name': name,
      'score': score,
      'scoreChange': scoreChange,
      'hasRatingDiff': hasRatingDiff,
      if (!hasRating) 'hasRating': false,
      'matchScore': matchScore,
      'fideId': fideId,
      'gamebasePlayerId': gamebasePlayerId,
      'memorialSourceIdentity': memorialSourceIdentity,
      'memorialRouteId': memorialRouteId,
      'team': team,
      'overallRank': overallRank,
      if (tiebreaks.isNotEmpty)
        'tiebreaks': tiebreaks.map((t) => t.toJson()).toList(),
      if (startNumber != null) 'startNumber': startNumber,
      if (club != null) 'club': club,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlayerStandingModel &&
        other.countryCode == countryCode &&
        other.title == title &&
        other.name == name &&
        other.score == score &&
        other.scoreChange == scoreChange &&
        other.hasRatingDiff == hasRatingDiff &&
        other.hasRating == hasRating &&
        other.matchScore == matchScore &&
        other.fideId == fideId &&
        other.gamebasePlayerId == gamebasePlayerId &&
        other.memorialSourceIdentity == memorialSourceIdentity &&
        other.memorialRouteId == memorialRouteId &&
        other.team == team &&
        other.overallRank == overallRank &&
        other.startNumber == startNumber &&
        other.club == club &&
        other.onlineRating == onlineRating &&
        other.onlineRatingChange == onlineRatingChange &&
        PublishedTiebreak.same(other.tiebreaks, tiebreaks);
  }

  @override
  int get hashCode {
    return Object.hash(
      countryCode,
      title,
      name,
      score,
      scoreChange,
      hasRatingDiff,
      hasRating,
      matchScore,
      fideId,
      gamebasePlayerId,
      memorialSourceIdentity,
      memorialRouteId,
      team,
      overallRank,
      startNumber,
      club,
      onlineRating,
      onlineRatingChange,
      Object.hashAll(tiebreaks),
    );
  }
}
