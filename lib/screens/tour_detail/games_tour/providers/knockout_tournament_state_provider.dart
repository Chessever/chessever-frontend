import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/standings/official_team_standings.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String kKnockoutStagePrefix = 'knockout-stage';

@immutable
class KnockoutTournamentState {
  final bool isKnockout;

  /// True when this tour is a team event. Primary signal is the explicit
  /// lichess `tours.info.teamTable` flag; when absent, format-token and
  /// roster/game heuristics decide. See [resolveIsTeamEvent]. Drives the
  /// 4-tab layout.
  final bool isTeamEvent;
  final bool isDetectionPending;
  final String? stageName;
  final List<GamesTourModel> allGames;

  const KnockoutTournamentState({
    required this.isKnockout,
    required this.isTeamEvent,
    this.isDetectionPending = false,
    required this.stageName,
    required this.allGames,
  });

  const KnockoutTournamentState.empty()
    : isKnockout = false,
      isTeamEvent = false,
      isDetectionPending = false,
      stageName = null,
      allGames = const <GamesTourModel>[];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KnockoutTournamentState &&
          other.isKnockout == isKnockout &&
          other.isTeamEvent == isTeamEvent &&
          other.isDetectionPending == isDetectionPending &&
          other.stageName == stageName &&
          listEquals(other.allGames, allGames);

  @override
  int get hashCode => Object.hash(
    isKnockout,
    isTeamEvent,
    isDetectionPending,
    stageName,
    Object.hashAll(allGames),
  );
}

final knockoutTournamentStateProvider = Provider.autoDispose
    .family<KnockoutTournamentState, String?>((ref, tourId) {
      if (tourId == null || tourId.isEmpty) {
        return const KnockoutTournamentState.empty();
      }

      final tourDetailAsync = ref.watch(tourDetailScreenProvider);
      final tourDetail = tourDetailAsync.valueOrNull;
      final Tour? tourMetadata = _findTourById(tourDetail, tourId);
      final formatString = tourMetadata?.info.format;
      final metadataRequest = resolveKnockoutRoundMetadataRequest(
        tourDetail: tourDetail,
        tourId: tourId,
      );
      final tourName = metadataRequest.tourName;
      final roundEvidenceAsync = ref.watch(
        knockoutRoundMetadataEvidenceProvider(metadataRequest),
      );
      final hasExplicitNonKnockoutFormat = formatRulesOutKnockout(formatString);
      final hasTourNameStageEvidence = hasTrustworthyKnockoutStageMetadata(
        rounds: const <Round>[],
        tourName: tourName,
      );
      final hasRoundMetadataEvidence =
          !hasExplicitNonKnockoutFormat &&
          (hasTourNameStageEvidence ||
              (roundEvidenceAsync.valueOrNull ?? false));

      final gamesAsync = ref.watch(gamesTourProvider(tourId));
      final rawGames = gamesAsync.valueOrNull ?? const <Games>[];

      // Team brackets (e.g. "16-team Knockout") must NEVER use the player
      // knockout view: that view groups games by 1v1 player matchups, which
      // shatters a team-vs-team round (many boards) into meaningless
      // single-game "matches". Route these to the group-event (team) view.
      //
      // Evaluate team signals directly on raw [Games] rows so non-knockout events
      // skip O(G) [GamesTourModel.fromGameIndex] parsing on every live poll.
      final teamPlayers = (tourMetadata?.players.isNotEmpty ?? false)
          ? tourMetadata!.players
          : (tourDetail?.aboutTourModel.players ?? const <TournamentPlayer>[]);
      final isTeamEvent = _resolveIsTeamEventFromRawGames(
        teamTable: tourMetadata?.info.teamTable,
        formatString: formatString,
        players: teamPlayers,
        rawGames: rawGames,
        hasOfficialTeamTable:
            buildOfficialTeamStandings(
              info: tourMetadata?.info,
              players: const <PlayerStandingModel>[],
            ) !=
            null,
      );

      // Check format string first (fast), only parse display models when knockout
      // is known or still possible to infer from games.
      final explicitKnockout =
          !isTeamEvent && _formatSuggestsKnockout(formatString);
      final needsParsedModels =
          !isTeamEvent && !hasExplicitNonKnockoutFormat && rawGames.isNotEmpty;
      final models = <GamesTourModel>[];
      if (needsParsedModels) {
        for (final game in rawGames) {
          try {
            models.add(GamesTourModel.fromGameIndex(game));
          } catch (_) {
            // Ignore games that fail to parse into display models
          }
        }
      }

      final inferredKnockout =
          !isTeamEvent &&
          !explicitKnockout &&
          !hasExplicitNonKnockoutFormat &&
          !hasRoundMetadataEvidence &&
          models.isNotEmpty &&
          KnockoutMatchDetector.isKnockoutMatchFormat(models);
      final isKnockout = isIndividualKnockoutFromEvidence(
        isTeamEvent: isTeamEvent,
        explicitFormat: explicitKnockout,
        explicitNonKnockoutFormat: hasExplicitNonKnockoutFormat,
        roundMetadata: hasRoundMetadataEvidence,
        inferredFromGames: inferredKnockout,
      );
      final metadataDetectionIsLoading =
          !hasTourNameStageEvidence && roundEvidenceAsync.isLoading;
      final gamesDetectionIsLoading =
          !gamesAsync.hasValue && !gamesAsync.hasError;
      // A team verdict reached before the games load can still be overturned by
      // them ([gamesOnlyPairTeammates]: a Combined section flagged teamTable).
      // Keep it pending until then so the layout tracker does not lock it in.
      final isDetectionPending =
          (isTeamEvent && gamesDetectionIsLoading) ||
          (!isTeamEvent &&
              !hasExplicitNonKnockoutFormat &&
              !isKnockout &&
              (metadataDetectionIsLoading || gamesDetectionIsLoading));

      if (!isKnockout) {
        return KnockoutTournamentState(
          isKnockout: false,
          isTeamEvent: isTeamEvent,
          isDetectionPending: isDetectionPending,
          stageName: null,
          allGames: const <GamesTourModel>[],
        );
      }

      final stageName = _resolveStageName(
        tourName: tourName,
        formatString: formatString,
      );

      return KnockoutTournamentState(
        isKnockout: true,
        isTeamEvent: false,
        isDetectionPending: false,
        stageName: stageName,
        allGames: models,
      );
    });

typedef KnockoutRoundMetadataRequest = ({String tourId, String tourName});

/// Sibling categories are not automatically knockout stages. In particular,
/// opening Olympiad Open must not download the entire Women's section for pins.
final relatedKnockoutStageIdsProvider = Provider.autoDispose
    .family<List<String>, String>((ref, tourId) {
      final isKnockout = ref.watch(
        knockoutTournamentStateProvider(tourId).select((s) => s.isKnockout),
      );
      if (!isKnockout) return const [];
      final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
      final groupId = _findTourById(detail, tourId)?.groupBroadcastId;
      if (groupId == null || groupId.isEmpty) return const [];
      return [
        for (final model in detail!.tours)
          if (model.tour.id != tourId && model.tour.groupBroadcastId == groupId)
            model.tour.id,
      ];
    });

KnockoutRoundMetadataRequest resolveKnockoutRoundMetadataRequest({
  required TourDetailViewModel? tourDetail,
  required String tourId,
}) => (
  tourId: tourId,
  tourName:
      _findTourById(tourDetail, tourId)?.name ??
      tourDetail?.aboutTourModel.name ??
      '',
);

final knockoutRoundMetadataEvidenceProvider = FutureProvider.autoDispose
    .family<bool, KnockoutRoundMetadataRequest>((ref, request) async {
      final rounds = await ref
          .watch(roundRepositoryProvider)
          .getRoundsByTourId(request.tourId);
      return hasTrustworthyKnockoutStageMetadata(
        rounds: rounds,
        tourName: request.tourName,
      );
    });

bool isIndividualKnockoutFromEvidence({
  required bool isTeamEvent,
  required bool explicitFormat,
  bool explicitNonKnockoutFormat = false,
  required bool roundMetadata,
  required bool inferredFromGames,
}) =>
    !isTeamEvent &&
    !explicitNonKnockoutFormat &&
    (explicitFormat || roundMetadata || inferredFromGames);

/// Conservative evidence that a feed is an elimination event before enough
/// games exist for repeated-matchup detection.
///
/// Plain `Round 3` metadata is intentionally insufficient because Swiss and
/// round-robin feeds use it too. Decimal/tiebreak legs, named elimination
/// stages, stage-bearing slugs, and stage-scoped tour names are trustworthy.
bool hasTrustworthyKnockoutStageMetadata({
  required Iterable<Round> rounds,
  required String tourName,
}) {
  final tourDescriptor = parseKnockoutTourStageDescriptor(tourName);
  final tourHasStage = tourDescriptor.stage != null;
  if (tourHasStage &&
      (tourName.contains('|') || _containsNamedEliminationStage(tourName))) {
    return true;
  }

  for (final round in rounds) {
    final name = round.name.trim();
    final slug = round.slug.trim().toLowerCase();
    final resolved = resolveLogicalKnockoutStage(
      name,
      slug,
      tourName: tourName,
    );
    if (resolved == null) continue;

    if (_decimalRoundRe.hasMatch(name) ||
        _tiebreakRoundRe.hasMatch(name) ||
        _containsNamedEliminationStage(name) ||
        slug.contains('--') ||
        slug.startsWith('stage-') ||
        (tourHasStage && _isGenericKnockoutLeg(name, slug))) {
      return true;
    }
  }

  return false;
}

final RegExp _decimalRoundRe = RegExp(
  r'^round\s+\d+[._]\d+',
  caseSensitive: false,
);
final RegExp _tiebreakRoundRe = RegExp(
  r'\b(?:tie[ -]?breaks?|rapid|blitz|armageddon)\b',
  caseSensitive: false,
);
final RegExp _namedEliminationStageRe = RegExp(
  r'\b(?:round\s+of\s+\d+|last\s+\d+|quarter[ -]?finals?|semi[ -]?finals?|finals?|third[ -]?place|bronze)\b',
  caseSensitive: false,
);
final RegExp _genericKnockoutLegNameRe = RegExp(
  r'^(?:game|leg|tie[ -]?breaks?|rapid|blitz|armageddon)\b',
  caseSensitive: false,
);
final RegExp _genericKnockoutLegSlugRe = RegExp(
  r'^(?:game|leg|tie-?breaks?|rapid|blitz|armageddon)(?:-|$)',
);
final RegExp _arenaFormatRe = RegExp(r'\barenas?\b');
final RegExp _teamFormatRe = RegExp(r'\bteams?\b');
final RegExp _playerFormatRe = RegExp(r'\bplayers?\b');
final List<RegExp> _stageNamePatterns = <RegExp>[
  RegExp(r'(quarterfinals?)'),
  RegExp(r'(semifinals?)'),
  RegExp(r'(finals?)'),
  RegExp(r'(round\s+\d+)'),
];

bool _containsNamedEliminationStage(String value) =>
    _namedEliminationStageRe.hasMatch(value);

bool _isGenericKnockoutLeg(String name, String slug) {
  final normalizedName = name.trim().toLowerCase();
  final normalizedSlug = slug.replaceAll('_', '-');
  return _genericKnockoutLegNameRe.hasMatch(normalizedName) ||
      _genericKnockoutLegSlugRe.hasMatch(normalizedSlug);
}

/// Decides whether a tour is a board-vs-board team event.
///
/// Signal precedence:
///  1. `teamTable == true` — the explicit lichess `BroadcastTour.teamTable`
///     flag ("Show a team leaderboard"), copied by the data hub into
///     `tours.info.teamTable`. Authoritative positive: short-circuits.
///  2. `teamTable == false` — a strong negative HINT, not a veto (the flag
///     is organizer-set and occasionally wrong): the roster/game heuristics
///     are skipped, but an explicit `team` token in the curated format still
///     wins.
///  3. `teamTable == null` (older ingests never stamped the key — absence
///     means unknown, not false) — heuristics:
///     - "team battle" / "arena" formats are excluded outright: lichess
///       arena team battles are pairing pools, not board-vs-board matches.
///     - `team` must appear as a whole word ("7-round Swiss (team)",
///       "16-team Knockout"), never as a substring ("Steam").
///     - An explicit `player` format token ("206-player Knockout") vetoes
///       the inferred signals: individual events like the FIDE World Cup
///       club-tag every player and must stay non-team.
///     - Otherwise a tour is team when its games show real team matches
///       ([gamesShowTeamMatches]) or most of the roster (>= 80%) carries a
///       non-empty team tag.
///
/// Every signal above yields to the games themselves: a tour whose loaded,
/// team-tagged boards never pair two DIFFERENT teams is not a team event
/// ([gamesOnlyPairTeammates]). Total Chess published a "Combined" section
/// with `teamTable` on whose every board was "Group A" vs "Group A".
bool resolveIsTeamEvent({
  required bool? teamTable,
  required String? formatString,
  required List<TournamentPlayer> players,
  required List<GamesTourModel> games,
  bool hasOfficialTeamTable = false,
}) {
  if (gamesOnlyPairTeammates(games)) return false;

  // A validated organizer team table (Chess-Results/Info64) is proof on its
  // own: the 2026 Russian Rapid Teams feeds carry no teamTable flag, a
  // "9-round Swiss" format and no team labels, yet the event is a team one.
  if (teamTable == true || hasOfficialTeamTable) return true;

  // Normalize like [formatRulesOutKnockout]: separators become spaces so
  // "team-battle" / "team_battle" and "N-team" all tokenize cleanly.
  final normalized = (formatString ?? '')
      .toLowerCase()
      .replaceAll('_', ' ')
      .replaceAll('-', ' ');
  final isTeamBattle =
      normalized.contains('team battle') || _arenaFormatRe.hasMatch(normalized);
  if (isTeamBattle) return false;

  final formatSaysTeam = _teamFormatRe.hasMatch(normalized);
  if (teamTable == false) return formatSaysTeam;

  final formatSaysPlayer = _playerFormatRe.hasMatch(normalized);
  return formatSaysTeam ||
      (!formatSaysPlayer &&
          (gamesShowTeamMatches(games) || _mostPlayersHaveTeam(players)));
}

bool _resolveIsTeamEventFromRawGames({
  required bool? teamTable,
  required String? formatString,
  required List<TournamentPlayer> players,
  required List<Games> rawGames,
  bool hasOfficialTeamTable = false,
}) {
  if (_rawGamesOnlyPairTeammates(rawGames)) return false;
  if (teamTable == true || hasOfficialTeamTable) return true;

  final normalized = (formatString ?? '')
      .toLowerCase()
      .replaceAll('_', ' ')
      .replaceAll('-', ' ');
  final isTeamBattle =
      normalized.contains('team battle') || _arenaFormatRe.hasMatch(normalized);
  if (isTeamBattle) return false;

  final formatSaysTeam = _teamFormatRe.hasMatch(normalized);
  if (teamTable == false) return formatSaysTeam;

  final formatSaysPlayer = _playerFormatRe.hasMatch(normalized);
  return formatSaysTeam ||
      (!formatSaysPlayer &&
          (_rawGamesShowTeamMatches(rawGames) ||
              _mostPlayersHaveTeam(players)));
}

bool _rawGamesShowTeamMatches(List<Games> rawGames) {
  final boardsPerMatch = <String, int>{};
  for (final g in rawGames) {
    final players = g.players;
    if (players == null || players.length < 2) continue;
    final wTeam = players[0].team.trim();
    final bTeam = players[1].team.trim();
    if (wTeam.isEmpty || bTeam.isEmpty) continue;
    if (wTeam == bTeam) continue;
    final pair = wTeam.compareTo(bTeam) <= 0
        ? '$wTeam\u0001$bTeam'
        : '$bTeam\u0001$wTeam';
    final key = '${g.roundId}\u0001$pair';
    final boards = (boardsPerMatch[key] ?? 0) + 1;
    if (boards >= 2) return true;
    boardsPerMatch[key] = boards;
  }
  return false;
}

bool _rawGamesOnlyPairTeammates(List<Games> rawGames) {
  var teammateBoards = 0;
  for (final g in rawGames) {
    final players = g.players;
    if (players == null || players.length < 2) continue;
    final wTeam = players[0].team.trim();
    final bTeam = players[1].team.trim();
    if (wTeam.isEmpty || bTeam.isEmpty) continue;
    if (wTeam != bTeam) return false;
    teammateBoards++;
  }
  return teammateBoards >= 2;
}

/// True when at least 80% of a non-empty roster carries a non-empty
/// (trimmed) team tag. The old `every((p) => p.team != null)` test broke on
/// a single untagged substitute; a handful of gaps must not flip the layout.
bool _mostPlayersHaveTeam(List<TournamentPlayer> players) {
  if (players.isEmpty) return false;
  final teamed = players
      .where((p) => p.team?.trim().isNotEmpty ?? false)
      .length;
  return teamed * 5 >= players.length * 4;
}

/// Structural team signal from the games themselves: true when at least one
/// (round, unordered team pair) group holds two or more boards — i.e. two
/// different games in the same round between the same two (distinct) teams.
///
/// Mirrors the match grouping in `team_standings_builder.dart`. Individual
/// events that merely club-tag players (FIDE-World-Cup-style) pair each
/// player against a different opponent, so their (round, pair) groups stay
/// at one board and this returns false.
bool gamesShowTeamMatches(List<GamesTourModel> games) {
  final boardsPerMatch = <String, int>{};
  for (final g in games) {
    final wTeam = g.whitePlayer.team?.trim();
    final bTeam = g.blackPlayer.team?.trim();
    if (wTeam == null || wTeam.isEmpty || bTeam == null || bTeam.isEmpty) {
      continue;
    }
    if (wTeam == bTeam) continue; // clubmates paired 1v1: no team match
    final pair = ([wTeam, bTeam]..sort()).join('\u0001');
    final key = '${g.roundId}\u0001$pair';
    final boards = (boardsPerMatch[key] ?? 0) + 1;
    if (boards >= 2) return true;
    boardsPerMatch[key] = boards;
  }
  return false;
}

/// True when at least two boards carry a team tag on both sides and every one
/// of them pairs two players of the SAME team: a tour that groups players
/// ("Group A") rather than one where teams meet. One board between two
/// different teams clears it, as do games without tags (team events whose
/// roster labels never reach the games, such as the official-table Russian
/// Rapid Teams feeds).
bool gamesOnlyPairTeammates(List<GamesTourModel> games) {
  var teammateBoards = 0;
  for (final g in games) {
    final wTeam = g.whitePlayer.team?.trim();
    final bTeam = g.blackPlayer.team?.trim();
    if (wTeam == null || wTeam.isEmpty || bTeam == null || bTeam.isEmpty) {
      continue;
    }
    if (wTeam != bTeam) return false;
    teammateBoards++;
  }
  return teammateBoards >= 2;
}

/// True when the current tour is a team event (drives the 4-tab layout).
final isTeamEventProvider = Provider.autoDispose.family<bool, String?>((
  ref,
  tourId,
) {
  if (tourId == null || tourId.isEmpty) return false;
  return ref.watch(knockoutTournamentStateProvider(tourId)).isTeamEvent;
});

Tour? _findTourById(TourDetailViewModel? viewModel, String tourId) {
  if (viewModel == null) return null;
  for (final TourModel tourModel in viewModel.tours) {
    if (tourModel.tour.id == tourId) {
      return tourModel.tour;
    }
  }
  return null;
}

bool _formatSuggestsKnockout(String? format) {
  if (format == null || format.isEmpty) return false;
  final lower = format.toLowerCase();
  return lower.contains('knockout') ||
      lower.contains('single-elimination') ||
      lower.contains('elimination');
}

final _gamesOfOneMatch = RegExp(r'^\s*\d+ game match\s*$');

bool formatRulesOutKnockout(String? format) {
  if (format == null || format.isEmpty) return false;
  final lower = format.toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');
  return lower.contains('swiss') ||
      lower.contains('round robin') ||
      lower.contains('all play all') ||
      lower.contains('league') ||
      // "12-game Match": two players, whatever its rounds are called.
      _gamesOfOneMatch.hasMatch(lower);
}

String? _resolveStageName({
  required String tourName,
  required String? formatString,
}) {
  if (tourName.isNotEmpty) {
    final extracted = KnockoutMatchDetector.extractTournamentRoundName(
      tourName,
    );
    if (extracted.isNotEmpty) {
      return extracted;
    }
  }

  if (formatString == null || formatString.isEmpty) {
    return null;
  }

  final lower = formatString.toLowerCase();
  for (final pattern in _stageNamePatterns) {
    final match = pattern.firstMatch(lower);
    if (match != null) {
      final value = match.group(0);
      if (value != null && value.isNotEmpty) {
        return value
            .split(' ')
            .map(
              (word) => word.isEmpty
                  ? word
                  : word[0].toUpperCase() + word.substring(1),
            )
            .join(' ');
      }
    }
  }

  return null;
}
