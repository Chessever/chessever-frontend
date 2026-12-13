import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';

typedef RoundDateResolver = DateTime? Function(GamesAppBarModel model);
typedef RoundHasGames = bool Function(GamesAppBarModel model);
typedef RoundIsFullyPlayed = bool Function(GamesAppBarModel model);
typedef RoundHasStartedActivity = bool Function(GamesAppBarModel model);

/// How far ahead the Games tab fetches a scheduled round's pairings straight
/// from Lichess while the database has none yet. Promotion itself has no
/// window; see [pickUpcomingRoundForPromotion].
const Duration upcomingRoundPromotionWindow = Duration(hours: 2);

/// Orders an event's rounds (or knockout stage rows) for the Games tab, the
/// round picker and Combined. The contract:
///
/// * The live, or else the most recent, round is on top: started rounds
///   newest first by their real time. The next round is pinned above them
///   once every started round is played out ([pickUpcomingRoundForPromotion]).
/// * Rounds that have not started follow, soonest first.
/// * A round with no games and no time never moves a real round: with
///   [hasGames] given, it goes last whatever its status says (a stray round
///   a feed left behind, Turkish Championship 2026). A live round keeps its
///   place even before its boards load.
/// * Names never decide the order between dated rounds; only plain
///   "Round N" names break a tie or a jump in dates.
List<GamesAppBarModel> sortRoundsForDisplay(
  List<GamesAppBarModel> models, {
  required RoundDateResolver resolveDate,
  RoundHasGames? hasGames,
  RoundIsFullyPlayed? isRoundFullyPlayed,
  RoundHasStartedActivity? hasStartedActivity,
  DateTime? now,
}) {
  if (models.length <= 1) return List<GamesAppBarModel>.from(models);

  if (hasGames != null) {
    bool isVoid(GamesAppBarModel model) =>
        model.roundStatus != RoundStatus.live &&
        !hasGames(model) &&
        !(hasStartedActivity?.call(model) ?? false) &&
        resolveDate(model) == null;
    final voids = models.where(isVoid).toList();
    if (voids.isNotEmpty && voids.length < models.length) {
      return <GamesAppBarModel>[
        ...sortRoundsForDisplay(
          models.where((model) => !isVoid(model)).toList(),
          resolveDate: resolveDate,
          hasGames: hasGames,
          isRoundFullyPlayed: isRoundFullyPlayed,
          hasStartedActivity: hasStartedActivity,
          now: now,
        ),
        ...voids,
      ];
    }
  }

  final effectiveNow = now ?? DateTime.now();
  final allHaveStartTimes = models.every((m) => resolveDate(m) != null);
  final useGenericRoundOrder = _shouldUseGenericRoundOrder(models);
  bool isStarted(GamesAppBarModel model) => _isStartedRound(
    model,
    effectiveNow,
    resolveDate,
    hasStartedActivity: hasStartedActivity,
  );

  if (!allHaveStartTimes) {
    final started =
        models.where(isStarted).toList()..sort((a, b) {
          if (useGenericRoundOrder) {
            final roundCompare = _compareByGenericRoundNumber(a, b);
            if (roundCompare != 0) return roundCompare;
          }
          return _compareByStart(a, b, false, resolveDate);
        });
    final future =
        models.where((model) => !isStarted(model)).toList()
          ..sort((a, b) => _compareByStart(a, b, true, resolveDate));
    final promoted = pickUpcomingRoundForPromotion(
      models,
      resolveDate: resolveDate,
      hasGames: hasGames,
      isRoundFullyPlayed: isRoundFullyPlayed,
      hasStartedActivity: hasStartedActivity,
      now: effectiveNow,
    );
    return <GamesAppBarModel>[
      if (promoted != null) promoted,
      ...started.where((round) => round.id != promoted?.id),
      ...future.where((round) => round.id != promoted?.id),
    ];
  }

  final started =
      models.where(isStarted).toList()..sort((a, b) {
        if (useGenericRoundOrder) {
          final roundCompare = _compareByGenericRoundNumber(a, b);
          if (roundCompare != 0) return roundCompare;
        }
        return _compareByStart(a, b, false, resolveDate);
      });
  final future =
      models.where((model) => !isStarted(model)).toList()
        ..sort((a, b) => _compareByStart(a, b, true, resolveDate));
  final promoted = pickUpcomingRoundForPromotion(
    models,
    resolveDate: resolveDate,
    hasGames: hasGames,
    isRoundFullyPlayed: isRoundFullyPlayed,
    hasStartedActivity: hasStartedActivity,
    now: effectiveNow,
  );

  return <GamesAppBarModel>[
    if (promoted != null) promoted,
    ...started.where((round) => round.id != promoted?.id),
    ...future.where((round) => round.id != promoted?.id),
  ];
}

GamesAppBarModel? pickPreferredRoundForSelection(
  List<GamesAppBarModel> models, {
  required RoundDateResolver resolveDate,
  RoundHasGames? hasGames,
  RoundIsFullyPlayed? isRoundFullyPlayed,
  RoundHasStartedActivity? hasStartedActivity,
  DateTime? now,
}) {
  if (models.isEmpty) return null;

  final effectiveNow = now ?? DateTime.now();
  final allHaveStartTimes = models.every((m) => resolveDate(m) != null);
  final useGenericRoundOrder = _shouldUseGenericRoundOrder(models);

  bool include(GamesAppBarModel model) => hasGames?.call(model) ?? true;

  final liveRounds =
      models
          .where((m) => m.roundStatus == RoundStatus.live && include(m))
          .toList()
        ..sort((a, b) => _compareByStart(a, b, false, resolveDate));
  if (liveRounds.isNotEmpty) {
    return liveRounds.first;
  }

  // The display order pins this round on top, so selection lands on it too,
  // with or without start times.
  final promoted = pickUpcomingRoundForPromotion(
    models,
    resolveDate: resolveDate,
    hasGames: hasGames,
    isRoundFullyPlayed: isRoundFullyPlayed,
    hasStartedActivity: hasStartedActivity,
    now: effectiveNow,
  );
  if (promoted != null) {
    return promoted;
  }

  if (allHaveStartTimes) {
    final startedRounds =
        models
            .where(
              (m) =>
                  _isStartedRound(m, effectiveNow, resolveDate) && include(m),
            )
            .toList()
          ..sort((a, b) {
            if (useGenericRoundOrder) {
              final roundCompare = _compareByGenericRoundNumber(a, b);
              if (roundCompare != 0) return roundCompare;
            }
            return _compareByStart(a, b, false, resolveDate);
          });
    if (startedRounds.isNotEmpty) {
      return startedRounds.first;
    }

    final upcomingRounds =
        models
            .where((m) => m.roundStatus == RoundStatus.upcoming && include(m))
            .toList()
          ..sort((a, b) => _compareByStart(a, b, true, resolveDate));
    if (upcomingRounds.isNotEmpty) {
      return upcomingRounds.first;
    }
  }

  for (final status in const [
    RoundStatus.live,
    RoundStatus.ongoing,
    RoundStatus.completed,
    RoundStatus.upcoming,
  ]) {
    final candidates =
        models.where((m) => m.roundStatus == status && include(m)).toList();
    if (candidates.isEmpty) continue;
    candidates.sort((a, b) {
      if (status == RoundStatus.upcoming) {
        return _compareByStart(a, b, true, resolveDate);
      }
      if (useGenericRoundOrder) {
        final roundCompare = _compareByGenericRoundNumber(a, b);
        if (roundCompare != 0) return roundCompare;
      }
      return _compareByStart(a, b, false, resolveDate);
    });
    return candidates.first;
  }

  final fallback = models.where(include);
  if (fallback.isEmpty) return null;
  return fallback.first;
}

/// The round pinned above every other one: the next round, as soon as its
/// boards are published and every round that has started is played out.
///
/// There is no start-time window. Rounds set to "start after previous" have
/// no start time at all (Khelo Chess India 94.0, round 9), and pairings out
/// the evening before are still the next thing to watch. A live round always
/// keeps the top slot.
///
/// [hasStartedActivity], when the caller has it, decides which rounds have
/// started: published pairings are not play, whatever the round's date says.
GamesAppBarModel? pickUpcomingRoundForPromotion(
  List<GamesAppBarModel> models, {
  required RoundDateResolver resolveDate,
  RoundHasGames? hasGames,
  RoundIsFullyPlayed? isRoundFullyPlayed,
  RoundHasStartedActivity? hasStartedActivity,
  DateTime? now,
}) {
  final effectiveNow = now ?? DateTime.now();
  bool include(GamesAppBarModel model) => hasGames?.call(model) ?? true;
  bool fullyPlayed(GamesAppBarModel model) =>
      isRoundFullyPlayed?.call(model) ??
      model.roundStatus == RoundStatus.completed;
  bool started(GamesAppBarModel model) =>
      hasStartedActivity != null
          ? hasStartedActivity(model)
          : _isStartedRound(model, effectiveNow, resolveDate);

  // A live round always owns the top slot. Check this before (and independently
  // of) the fully-played gate below, which is not a reliable live signal: a
  // blitz round can have every currently loaded game report `isFinished`
  // between pairings, and a live round with no games loaded yet is filtered out
  // of `startedRounds` by `include` entirely. Both would otherwise let an
  // upcoming round bubble above a round that is still being played.
  if (models.any((model) => model.roundStatus == RoundStatus.live)) {
    return null;
  }

  final startedRounds = models.where(
    (model) => include(model) && started(model),
  );
  if (startedRounds.isEmpty || !startedRounds.every(fullyPlayed)) {
    return null;
  }

  final nextRounds =
      models.where((model) => include(model) && !started(model)).toList()
        ..sort((a, b) => _compareByStart(a, b, true, resolveDate));

  return nextRounds.isEmpty ? null : nextRounds.first;
}

bool _isStartedRound(
  GamesAppBarModel model,
  DateTime now,
  RoundDateResolver resolveDate, {
  RoundHasStartedActivity? hasStartedActivity,
}) {
  // Renderable game activity is stronger evidence than coarse synthetic
  // stage metadata. Sibling knockout stages can briefly retain `upcoming`
  // (or a later tour-level timestamp) after their first boards are underway.
  if (hasStartedActivity?.call(model) ?? false) {
    return true;
  }
  if (model.roundStatus == RoundStatus.live ||
      model.roundStatus == RoundStatus.ongoing ||
      model.roundStatus == RoundStatus.completed) {
    return true;
  }
  final startsAt = resolveDate(model);
  if (startsAt == null) return false;
  return !startsAt.isAfter(now);
}

int _compareByStart(
  GamesAppBarModel a,
  GamesAppBarModel b,
  bool ascending,
  RoundDateResolver resolveDate,
) => compareRoundsByStart(
  a,
  b,
  ascending: ascending,
  resolveDate: resolveDate,
);

/// Compares two rounds of an event by start, for every round list of the
/// phone (Games tab, round picker, For You). Same rule as desktop.
///
/// A live round leads. A round with no time goes last whichever way the list
/// runs: flipping the whole comparison for newest-first used to lift every
/// undated round to the top (2026 Turkish Championship's four stray rounds,
/// "Armageddon" and "Tiebreak 1 | Game 2", above the Final). Ties, and rounds
/// that both lack a time, fall back to the "Round N" number in the list's
/// direction, then the name.
int compareRoundsByStart(
  GamesAppBarModel a,
  GamesAppBarModel b, {
  required bool ascending,
  required RoundDateResolver resolveDate,
}) {
  final aLive = a.roundStatus == RoundStatus.live;
  final bLive = b.roundStatus == RoundStatus.live;
  if (aLive != bLive) return aLive ? -1 : 1;

  final aStart = resolveDate(a);
  final bStart = resolveDate(b);
  if (aStart == null || bStart == null) {
    if (aStart != null) return -1;
    if (bStart != null) return 1;
    return _compareByGenericRoundNumber(a, b, ascending: ascending);
  }
  final compare = aStart.compareTo(bStart);
  if (compare != 0) return ascending ? compare : -compare;
  return _compareByGenericRoundNumber(a, b, ascending: ascending);
}

bool _shouldUseGenericRoundOrder(List<GamesAppBarModel> models) {
  if (models.every((model) => model.roundStatus == RoundStatus.upcoming)) {
    return false;
  }

  return models.every((model) => _genericRoundNumber(model.name) != null);
}

int _compareByGenericRoundNumber(
  GamesAppBarModel a,
  GamesAppBarModel b, {
  bool ascending = false,
}) {
  final aNumber = _genericRoundNumber(a.name);
  final bNumber = _genericRoundNumber(b.name);
  if (aNumber == null && bNumber == null) return a.name.compareTo(b.name);
  if (aNumber == null) return 1;
  if (bNumber == null) return -1;

  final numberCompare =
      ascending ? aNumber.compareTo(bNumber) : bNumber.compareTo(aNumber);
  if (numberCompare != 0) return numberCompare;
  return a.name.compareTo(b.name);
}

int? _genericRoundNumber(String name) {
  final match = RegExp(
    r'^round\s+(\d+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// One source round of a synthetic knockout stage row, as its time reads it.
typedef StageSourceRoundTime = ({DateTime? startsAt, bool hasGames});

/// The time a synthetic knockout stage row is ordered by.
///
/// A stage is as recent as the latest of its rounds that has games. A slot
/// scheduled for later with no boards yet never lifts it: Turkish
/// Championship 2026 put a row of old tiebreaks above the final being played
/// because that row also held the final's 16:00 tiebreak slot. A stage with
/// no games yet is as far off as its first scheduled round. Rounds that have
/// games but no time give null; callers fill it from the games themselves.
DateTime? knockoutStageSortTime(Iterable<StageSourceRoundTime> rounds) {
  DateTime? latestPlayed;
  DateTime? earliestScheduled;
  var anyGames = false;
  for (final round in rounds) {
    final startsAt = round.startsAt;
    if (round.hasGames) {
      anyGames = true;
      if (startsAt != null &&
          (latestPlayed == null || startsAt.isAfter(latestPlayed))) {
        latestPlayed = startsAt;
      }
    }
    if (startsAt != null &&
        (earliestScheduled == null || startsAt.isBefore(earliestScheduled))) {
      earliestScheduled = startsAt;
    }
  }
  return anyGames ? latestPlayed : earliestScheduled;
}
