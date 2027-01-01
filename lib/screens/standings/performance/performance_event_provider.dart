import 'dart:async';

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/screens/standings/official_team_standings.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/standings_builder.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/providers/knockout_bracket_provider.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_online_ratings.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_games.dart'
    show isChessComGame;
import 'package:chessever2/utils/online_ratings.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// An event opened from Home, Favorites or a link is not loaded as a page:
/// its own row says how it is played and who stands where.
final _performanceTourProvider = FutureProvider.autoDispose
    .family<Tour?, String>((ref, tourId) async {
      final repository = ref.watch(tourRepositoryProvider);
      return (await repository.getToursByIds([tourId])).firstOrNull;
    });

final _performanceRoundsProvider = FutureProvider.autoDispose
    .family<List<Round>, String>((ref, tourId) {
      return ref.watch(roundRepositoryProvider).getRoundsByTourId(tourId);
    });

final _performanceStandingsProvider = FutureProvider.autoDispose
    .family<List<PlayerStandingModel>, String>((ref, tourId) async {
      final tour = await ref.watch(_performanceTourProvider(tourId).future);
      if (tour == null) return const [];
      return buildRankedStandingsForTours(
        ref,
        relatedTours: [TourModel(tour: tour, roundStatus: RoundStatus.ongoing)],
        sectionTourId: tourId,
        onResultsOnly: true,
      );
    });

/// The names of all sections of an event that is not open as a page.
final _performanceSectionsProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, id) async {
      return ref.watch(tourRepositoryProvider).getTourNamesByGroupId(id);
    });

final _saysKnockoutFormatRegex = RegExp(
  r'knock\s*-?out|elimination|\bk\.?o\.?\b',
  caseSensitive: false,
);

void _keepEventAliveBriefly(Ref ref) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() {
    timer?.cancel();
    timer = Timer(const Duration(minutes: 2), link.close);
  });
  ref.onResume(() {
    timer?.cancel();
    timer = null;
  });
  ref.onDispose(() {
    timer?.cancel();
  });
}

/// What the performance card says about its event, once for all players in
/// it. The key is a tour ID, or several joined by commas for the stages of
/// one knockout shown together. Null when the event cannot be read: the card
/// then shows the games alone.
///
/// Runs again when a result changes, not on every move.
final performanceEventProvider = Provider.autoDispose
    .family<AsyncValue<PerformanceEvent?>, String>((ref, key) {
      final ids = key.split(',').where((id) => id.isNotEmpty).toList();
      if (ids.isEmpty) return const AsyncData(null);
      _keepEventAliveBriefly(ref);
      final open = ref.watch(
        tourDetailScreenProvider.select((state) => state.valueOrNull?.tours),
      );
      final tours = <TourModel>[];
      for (final id in ids) {
        final model = open?.where((t) => t.tour.id == id).firstOrNull;
        if (model != null) {
          tours.add(model);
          continue;
        }
        final read = ref.watch(_performanceTourProvider(id));
        if (read.isLoading && !read.hasValue) return const AsyncLoading();
        final tour = read.valueOrNull;
        if (tour == null) return const AsyncData(null);
        tours.add(TourModel(tour: tour, roundStatus: RoundStatus.ongoing));
      }
      final first = tours.first;
      final isOpen = open?.contains(first) ?? false;
      // Another stage of the event may settle the title: then first place here
      // is not the win. Asked for beside the games, not after them; stages
      // shown together have no table to say it of.
      final group = first.tour.groupBroadcastId ?? '';
      final sections = isOpen
          ? AsyncData([for (final t in open!) t.tour.name])
          : tours.length > 1 || group.isEmpty
          ? const AsyncData(<String>[])
          : ref.watch(_performanceSectionsProvider(group));
      // The pages of a tournament split by boards are one tournament.
      final related = isOpen && tours.length == 1
          ? standingsToursFor(
              open!,
              tourId: first.tour.id,
              tourName: first.tour.name,
            )
          : tours;

      final rounds = <String, List<Round>>{};
      final games = <String, List<Games>>{};
      for (final model in related) {
        final id = model.tour.id;
        final listed = ref.watch(_performanceRoundsProvider(id));
        if (listed.isLoading && !listed.hasValue) return const AsyncLoading();
        rounds[id] = listed.valueOrNull ?? const [];
        ref.watch(
          completeGamesTourProvider(id).select(standingsGamesSignature),
        );
        final all = ref.read(completeGamesTourProvider(id));
        if (all.hasError && !all.hasValue) return const AsyncData(null);
        if (!all.hasValue) return const AsyncLoading();
        games[id] = all.requireValue;
      }

      var standings = const <PlayerStandingModel>[];
      if (tours.length == 1) {
        final table = isOpen
            ? ref.watch(categoryStandingsProvider(first.tour.id))
            : ref.watch(_performanceStandingsProvider(first.tour.id));
        if (table.isLoading && !table.hasValue) return const AsyncLoading();
        standings = table.valueOrNull ?? const [];
      }

      // The open event's own bracket knows every stage, so it can tell the
      // final from the match for third place. It is the selected category's:
      // another one's card (Combined) builds its own.
      final wholeBracket =
          isOpen &&
              tours.length == 1 &&
              ref.watch(
                    tourDetailScreenProvider.select(
                      (state) => state.valueOrNull?.aboutTourModel.id,
                    ),
                  ) ==
                  first.tour.id &&
              hasTrustworthyKnockoutStageMetadata(
                rounds: const [],
                tourName: first.tour.name,
              )
          ? ref.watch(knockoutBracketProvider).valueOrNull
          : null;

      if (sections.isLoading && !sections.hasValue) return const AsyncLoading();

      try {
        return AsyncData(
          buildPerformanceEvent(
            wholeBracket: wholeBracket,
            tours: related,
            isStages: tours.length > 1,
            rounds: rounds,
            games: games,
            standings: standings,
            online:
                related.length == 1 &&
                    isChessComGame(
                      games[first.tour.id]?.firstOrNull?.id ?? '',
                    )
                ? ref.watch(eventOnlineRatingsProvider(first.tour.id))
                : null,
            sections: sections.valueOrNull ?? const [],
            now: DateTime.now(),
          ),
        );
      } catch (error, stack) {
        // One odd event must not take the player's games away.
        debugPrint('[PerformanceEvent] $key: $error\n$stack');
        return const AsyncData(null);
      }
    });

/// How the event is played, and what follows from it.
PerformanceEvent buildPerformanceEvent({
  required List<TourModel> tours,
  required Map<String, List<Round>> rounds,
  required Map<String, List<Games>> games,
  required List<PlayerStandingModel> standings,
  required DateTime now,

  KnockoutBracket? wholeBracket,

  /// The chess.com ratings of a chess.com event.
  EventOnlineRatings? online,

  /// Several stages of one event, shown together.
  bool isStages = false,

  /// The names of all sections of the event.
  List<String> sections = const [],
}) {
  final tour = tours.first.tour;
  final format = tour.info.format;
  final allRounds = [for (final list in rounds.values) ...list];
  final models = <GamesTourModel>[];
  for (final game in games.values.expand((list) => list)) {
    try {
      models.add(GamesTourModel.fromGameIndex(game));
    } catch (_) {
      // A row without two players is no game.
    }
  }

  final starts = [
    for (final round in allRounds)
      if (round.startsAt?.isAfter(now) ?? false) round.startsAt!,
  ]..sort();
  // The last day is over, by a wide margin: every game has its result.
  final lastDay = tours
      .expand((t) => t.tour.dates)
      .fold<DateTime?>(
        null,
        (last, day) => last == null || day.isAfter(last) ? day : last,
      );
  final completed =
      starts.isEmpty &&
      (tours.every((t) => t.roundStatus == RoundStatus.completed) ||
          (lastDay != null && now.difference(lastDay).inHours > 36)) &&
      !models.any(
        (g) =>
            !g.gameStatus.isFinished &&
            g.hasStarted &&
            (g.lastMoveTime == null ||
                now.difference(g.lastMoveTime!).inHours < 6),
      );

  final isTeams = resolveIsTeamEvent(
    teamTable: tour.info.teamTable,
    formatString: format,
    players: tour.players,
    games: models,
    hasOfficialTeamTable:
        buildOfficialTeamStandings(info: tour.info, players: const []) != null,
  );
  final name = isStages && tour.name.contains('|')
      ? tour.name.substring(0, tour.name.lastIndexOf('|')).trim()
      : tour.name;
  if (isTeams) {
    return PerformanceEvent(
      kind: PerformanceEventKind.teams,
      name: name,
      format: format,
      finished: completed,
    );
  }

  final notKnockout = formatRulesOutKnockout(format);
  final saysKnockout = _saysKnockoutFormatRegex.hasMatch(format ?? '');
  final isKnockout = isIndividualKnockoutFromEvidence(
    isTeamEvent: false,
    explicitFormat: saysKnockout,
    explicitNonKnockoutFormat: notKnockout,
    roundMetadata: hasTrustworthyKnockoutStageMetadata(
      rounds: allRounds,
      tourName: tour.name,
    ),
    inferredFromGames:
        !saysKnockout &&
        !notKnockout &&
        models.isNotEmpty &&
        KnockoutMatchDetector.isKnockoutMatchFormat(models),
  );
  if (isKnockout) {
    return PerformanceEvent(
      kind: PerformanceEventKind.knockout,
      name: name,
      format: format,
      finished: completed,
      readAt: now,
      nextRoundStart: starts.firstOrNull,
      bracket:
          wholeBracket ??
          buildKnockoutBracket(
            selectedTour: tour,
            siblingTours: [for (final t in tours) t.tour],
            roundsByTourId: rounds,
            gamesByTourId: games,
            now: now,
          ),
    );
  }
  if (isStages) {
    // Groups or sections side by side have no place in common.
    return PerformanceEvent(
      kind: PerformanceEventKind.places,
      name: name,
      format: format,
      finished: completed,
    );
  }

  final numbers = <String, int>{
    for (final round in allRounds)
      round.id:
          ?PerformanceEvent.roundNumber(round.name) ??
          PerformanceEvent.roundNumber(round.slug),
  };
  final listed = numbers.values.fold(0, (a, b) => a > b ? a : b);
  return PerformanceEvent.withPlaces(
    name: name,
    format: format,
    standings: standings,
    games: models,
    roundNumbers: numbers,
    totalRounds: PerformanceEvent.roundsIn(format, listed: listed),
    roundsMayGrow: PerformanceEvent.roundsIn(format, listed: 0) == null,
    completed: completed,
    nextRoundStart: starts.firstOrNull,
    decidedIn: performanceDecidedIn(tour.name, sections),
    online: online,
  );
}
