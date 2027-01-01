import 'dart:math' as math;

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart'
    show isDecidingStageOf;
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/tour_detail/about/event_plan.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/bracket/providers/knockout_bracket_provider.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart'
    show combinedRoundsKey, combinedRoundsProvider;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What the event page shows, for the category on screen.
class EventPageData {
  const EventPageData({
    required this.tour,
    required this.moment,
    this.plain = false,
    this.knockoutFormat = false,
    this.steps,
    this.progress = const EventProgress(done: 0, playing: false),
    this.event,
    this.players = const [],
    this.startsAt,
    this.race,
    this.boards,
    this.knockout,
    this.hidden = false,
    this.ranked = false,
    this.qualifies = false,
    this.plan,
  });

  const EventPageData.plain(this.tour)
    : plain = true,
      moment = EventMoment.live,
      knockoutFormat = false,
      steps = null,
      progress = const EventProgress(done: 0, playing: false),
      event = null,
      players = const [],
      startsAt = null,
      race = null,
      boards = null,
      knockout = null,
      hidden = false,
      ranked = false,
      qualifies = false,
      plan = null;

  final Tour? tour;
  final EventMoment moment;

  /// Nothing to draw a picture from: team events, archive events, several
  /// categories at once. The page lists the facts.
  final bool plain;
  final bool knockoutFormat;
  final EventSteps? steps;
  final EventProgress progress;
  final HeadToHeadEvent? event;

  /// Everyone known to play, highest rated first.
  final List<PlayerCard> players;
  final DateTime? startsAt;

  final EventRace? race;

  /// The games of a broadcast that shows only some boards.
  final List<GamesTourModel>? boards;
  final KnockoutStory? knockout;

  /// No Spoilers is on and there are results.
  final bool hidden;

  /// The table breaks ties the event's own way.
  final bool ranked;

  /// First place leads into a knockout, not to the title.
  final bool qualifies;

  /// How the event is played, stage by stage.
  final EventPlan? plan;

  bool get over => moment == EventMoment.after;
}

/// Whether two raw game rows carry the same About-tab story inputs (ignoring
/// move-only and clock-only ticks).
bool _sameStoryInputs(Games a, Games b) {
  if (identical(a, b)) return true;
  if (a.id != b.id ||
      a.roundId != b.roundId ||
      a.roundSlug != b.roundSlug ||
      a.boardNr != b.boardNr ||
      a.status != b.status ||
      (a.lastMove?.isNotEmpty == true) != (b.lastMove?.isNotEmpty == true)) {
    return false;
  }
  final pa = a.players ?? const <Player>[];
  final pb = b.players ?? const <Player>[];
  if (pa.length != pb.length) return false;
  for (var i = 0; i < pa.length; i++) {
    if (pa[i].fideId != pb[i].fideId ||
        pa[i].name != pb[i].name ||
        pa[i].customPoints != pb[i].customPoints) {
      return false;
    }
  }
  return true;
}

/// Incrementally caches `(Games, GamesTourModel)` per `gameId` so a single
/// finished game does not re-parse 1,900 rows synchronously.
final _aboutTourGamesProvider = StateNotifierProvider.autoDispose
    .family<_AboutTourGamesNotifier, AsyncValue<List<GamesTourModel>>, String>(
      (ref, tourId) => _AboutTourGamesNotifier(ref: ref, tourId: tourId),
    );

class _AboutTourGamesNotifier
    extends StateNotifier<AsyncValue<List<GamesTourModel>>> {
  _AboutTourGamesNotifier({required Ref ref, required String tourId})
    : super(const AsyncValue.loading()) {
    ref.listen<AsyncValue<List<Games>>>(
      completeGamesTourProvider(tourId),
      (_, next) => _apply(next),
      fireImmediately: true,
    );
  }

  final Map<String, (Games, GamesTourModel)> _cache = {};

  void _apply(AsyncValue<List<Games>> next) {
    if (!mounted) return;
    final games = next.valueOrNull;
    if (games == null) {
      if (next.hasError && !state.hasValue) {
        state = AsyncValue.error(
          next.error!,
          next.stackTrace ?? StackTrace.current,
        );
      }
      return;
    }
    final current = state.valueOrNull;
    var changed = current == null;
    final models = <GamesTourModel>[];
    final nextCache = <String, (Games, GamesTourModel)>{};
    for (final game in games) {
      final cached = _cache[game.id];
      final GamesTourModel model;
      if (cached != null && _sameStoryInputs(cached.$1, game)) {
        model = cached.$2;
      } else {
        try {
          model = GamesTourModel.fromGameIndex(game);
        } catch (_) {
          // A pairing without its two players yet.
          continue;
        }
        changed = true;
      }
      nextCache[game.id] = (game, model);
      models.add(model);
    }
    if (!changed && current != null) {
      changed = current.length != models.length;
      for (var i = 0; !changed && i < models.length; i++) {
        changed = !identical(current[i], models[i]);
      }
    }
    _cache
      ..clear()
      ..addAll(nextCache);
    if (changed) {
      state = AsyncValue.data(List<GamesTourModel>.unmodifiable(models));
    }
  }
}

/// The games of the tours in a joined key, read once for everything here that
/// asks; null while they load.
final _gamesProvider = Provider.autoDispose
    .family<List<GamesTourModel>?, String>((ref, key) {
      final rows = <String, GamesTourModel>{};
      for (final id in key.split(',')) {
        final state = ref.watch(_aboutTourGamesProvider(id));
        final games = state.valueOrNull;
        if (games == null) {
          if (state.hasError) continue;
          return null;
        }
        for (final game in games) {
          rows[game.gameId] = game;
        }
      }
      return rows.values.toList();
    });

final _leadsOn = RegExp(
  r'knock-?\s?out|play-?\s?offs?\b|\bfinals?\b|semi-?final|quarter-?final',
  caseSensitive: false,
);

/// The event page of the selected category; null while it loads.
final eventPageProvider = Provider.autoDispose<EventPageData?>((ref) {
  final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
  if (detail == null) return null;
  final id = detail.aboutTourModel.id;
  final tour = detail.tours
      .where((model) => model.tour.id == id)
      .firstOrNull
      ?.tour;
  if (tour == null ||
      isVirtualGamebaseId(id) ||
      ref.watch(combinedCategorySelectedProvider)) {
    return EventPageData.plain(tour);
  }
  final (:knockout, :team, :pending) = ref.watch(
    knockoutTournamentStateProvider(id).select(
      (state) => (
        knockout: state.isKnockout,
        team: state.isTeamEvent,
        pending: state.isDetectionPending,
      ),
    ),
  );
  if (pending) return null;
  if (team) return EventPageData.plain(tour);

  final tours = [
    for (final model in standingsToursFor(
      detail.tours,
      tourId: id,
      tourName: tour.name,
    ))
      model.tour,
  ];
  final ids = [for (final tour in tours) tour.id];
  final games = ref.watch(_gamesProvider(ids.join(',')));
  final roundsState = ref.watch(combinedRoundsProvider(combinedRoundsKey(ids)));
  final spoilers = ref.watch(eventNoSpoilersProvider(id));
  if (games == null ||
      spoilers.isLoading ||
      (!roundsState.hasValue && !roundsState.hasError)) {
    return null;
  }
  final rounds = [
    for (final list in (roundsState.valueOrNull ?? const {}).values) ...list,
  ];
  // The clock moves the page on: looked at again with the start, which looks
  // at it every minute.
  final before = ref.watch(eventBeforeStartProvider);
  final now = DateTime.now();
  final listed = [for (final tour in tours) ...tour.players];
  final format = tour.info.format;
  final steps = EventSteps.of(
    rounds: rounds,
    games: games,
    format: format,
    players: listed.length,
  );
  final progress = EventProgress.of(steps, games, now: now);
  final event = HeadToHeadEvent(
    games,
    roundStarts: {for (final Round round in rounds) round.id: round.startsAt},
  );
  final cards = <String, PlayerCard>{
    for (final player in listed)
      if (player.name.trim().isNotEmpty)
        if (eventCardOf(player) case final card) eventPlayerKey(card): card,
    ...event.players,
  };
  final players = cards.values.toList()
    ..sort((a, b) {
      final byRating = b.rating.compareTo(a.rating);
      return byRating != 0 ? byRating : a.name.compareTo(b.name);
    });
  final firstRound = steps.timed
      .map((step) => step.startsAt!)
      .where((at) => at.add(kEventStartGrace).isAfter(now))
      .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
  final startsAt = firstRound ?? before?.startsAt ?? tour.dates.firstOrNull;
  final ahead =
      before != null ||
      startsAt != null && startsAt.add(kEventStartGrace).isAfter(now);

  final others = [
    for (final model in detail.tours)
      if (!ids.contains(model.tour.id)) model.tour,
  ];
  final stageGames = StageGames.of(
    roundsState.valueOrNull ?? const {},
    tourNames: {for (final tour in tours) tour.id: tour.name},
    now: now,
  );
  EventPlan plan({KnockoutStory? story, bool over = false}) => planOf(
    tour: tour,
    steps: steps,
    progress: progress,
    players: players.length,
    over: over,
    now: now,
    knockout: knockout,
    story: story,
    before: [
      for (final other in others)
        if (isDecidingStageOf(tour.name, other.name)) other,
    ],
    later: [
      for (final other in others)
        if (isDecidingStageOf(other.name, tour.name)) other,
    ],
    games: stageGames,
  );

  final scored = listed.any((player) => (player.score ?? 0) > 0);
  if (progress.reached == 0 && !scored) {
    if (players.isEmpty && !ahead) return EventPageData.plain(tour);
    if (players.isNotEmpty && games.isEmpty && !ahead) {
      return EventPageData.plain(tour);
    }
    KnockoutStory? story;
    if (knockout && games.isNotEmpty) {
      final bracket = ref.watch(knockoutBracketProvider);
      if (!bracket.hasValue && !bracket.hasError) return null;
      if (bracket.valueOrNull case final bracket?) {
        story = KnockoutStory.of(bracket);
      }
    }
    return EventPageData(
      tour: tour,
      moment: players.isEmpty ? EventMoment.soon : EventMoment.before,
      knockoutFormat: knockout,
      steps: steps,
      event: event,
      players: players,
      startsAt: startsAt,
      knockout: story,
      plan: plan(story: story),
    );
  }

  final lastDay = [
    ?tour.dates.lastOrNull,
    for (final step in steps.timed) step.startsAt!,
  ].fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
  final gone =
      lastDay != null && now.difference(lastDay) > const Duration(hours: 30);
  final toCome = steps.timed.any(
    (step) => step.number > progress.reached && step.startsAt!.isAfter(now),
  );
  final finished =
      !progress.playing &&
      !toCome &&
      (gone ||
          progress.done >= steps.total + (steps.hasPlayoff ? 1 : 0) &&
              steps.total > 0);

  EventPageData page({
    EventRace? race,
    List<GamesTourModel>? boards,
    KnockoutStory? story,
    bool? over,
  }) => EventPageData(
    tour: tour,
    moment: over ?? finished ? EventMoment.after : EventMoment.live,
    knockoutFormat: knockout,
    steps: steps,
    progress: progress,
    event: event,
    players: players,
    startsAt: firstRound,
    race: race,
    boards: boards,
    knockout: story,
    plan: plan(story: story, over: over ?? finished),
    hidden: spoilers.enabled,
    ranked:
        tour.usesExternalStandings ||
        tour.players.isNotEmpty &&
            tour.players.every((player) => player.rank != null),
    qualifies: detail.tours.any(
      (model) =>
          model.tour.id != id &&
          _leadsOn.hasMatch(model.tour.name.split('|').last) &&
          !_leadsOn.hasMatch(tour.name.split('|').last),
    ),
  );

  if (knockout) {
    final bracket = ref.watch(knockoutBracketProvider);
    if (!bracket.hasValue && !bracket.hasError) return null;
    final story = switch (bracket.valueOrNull) {
      final bracket? => KnockoutStory.of(bracket),
      null => null,
    };
    if (story != null) return page(story: story, over: story.over);
    return games.isEmpty ? EventPageData.plain(tour) : page(boards: games);
  }

  final whole =
      tours.length == 1 && tour.usesExternalStandings ||
      coversWholeEvent(
        steps: steps,
        games: games,
        reached: progress.reached,
        listed: listed.length,
        format: format,
      );
  if (!whole) {
    return games.isEmpty ? EventPageData.plain(tour) : page(boards: games);
  }
  final table = ref.watch(playerTourScreenProvider);
  if (!table.hasValue && !table.hasError) return null;
  final standings = table.valueOrNull ?? const [];
  if (standings.isEmpty) {
    return games.isEmpty ? EventPageData.plain(tour) : page(boards: games);
  }
  return page(
    race: EventRace.of(
      event: event,
      standings: standings,
      steps: steps,
      progress: progress,
    ),
  );
});

PlayerCard eventCardOf(TournamentPlayer player) => PlayerCard(
  name: player.name.trim(),
  federation: player.federation ?? '',
  title: player.title ?? '',
  rating: player.rating ?? 0,
  countryCode: player.federation ?? '',
  team: player.team,
  fideId: player.fideId,
);

/// Structural summary of [gamesTourProvider] for [standingsAreOnlyPlayersProvider].
///
/// Move-only and clock-only ticks do not alter game count, begun count, or
/// distinct rounds, so value equality prevents O(G) raw round/player scans on
/// every live poll.
typedef _OnlyPlayersGamesSummary = ({
  bool hasGames,
  int gameCount,
  int begunCount,
  int distinctRounds,
});

bool _rawGameHasBegun(Games game) =>
    GameStatus.fromString(game.status).isFinished ||
    (game.lastMove?.isNotEmpty == true);

_OnlyPlayersGamesSummary _summarizeRawGamesForOnlyPlayers(
  AsyncValue<List<Games>> state,
) {
  final games = state.valueOrNull;
  if (games == null) {
    return (hasGames: false, gameCount: 0, begunCount: 0, distinctRounds: 0);
  }
  var begunCount = 0;
  final roundIds = <String>{};
  for (final game in games) {
    if (_rawGameHasBegun(game)) begunCount++;
    roundIds.add(game.roundId);
  }
  return (
    hasGames: true,
    gameCount: games.length,
    begunCount: begunCount,
    distinctRounds: roundIds.length,
  );
}

/// Evaluates whether the event should display "Players" instead of "Standings"
/// directly from raw [Games] rows (zero `GamesTourModel` parsing).
bool _onlyPlayersFromRawGames(
  List<Games>? games, {
  required Map<String, DateTime?> roundStarts,
  required bool knockout,
  required bool usesExternalStandings,
  required int listed,
  required String? format,
  required bool hasBefore,
}) {
  if (games == null) return hasBefore;
  final steps = EventSteps.ofRawRounds(
    roundStarts: roundStarts,
    games: [
      for (final g in games) (roundId: g.roundId, roundSlug: g.roundSlug),
    ],
    format: format,
  );
  final byStep = <int, List<Games>>{};
  for (final game in games) {
    final step = steps.ofRoundId(game.roundId);
    if (step != null) (byStep[step] ??= []).add(game);
  }
  final started = [
    for (final entry in byStep.entries)
      if (entry.value.any(_rawGameHasBegun)) entry.key,
  ];
  final int reached = started.isEmpty ? 0 : started.reduce(math.max);
  if (reached == 0) return hasBefore || games.isNotEmpty;
  if (knockout || usesExternalStandings) return false;
  final playerRounds = <String, Set<int>>{};
  final maxStep = math.max(1, reached);
  for (final game in games) {
    final step = steps.ofRoundId(game.roundId);
    if (step == null || step > steps.total || step > maxStep) continue;
    for (final player in game.players ?? const <Player>[]) {
      final key = player.fideId > 0
          ? '${player.fideId}'
          : player.name.trim().toLowerCase();
      if (key.isNotEmpty) (playerRounds[key] ??= {}).add(step);
    }
  }
  return !coversWholeEventFromPlayerRounds(
    playerRounds: playerRounds,
    reached: reached,
    listed: listed,
    format: format,
  );
}

/// Whether the event's table is a list of players and not standings yet:
/// before the first result, and for as long as ChessEver has only some of
/// the games and no official table.
final standingsAreOnlyPlayersProvider = Provider.autoDispose<bool>((ref) {
  final before = ref.watch(eventBeforeStartProvider);
  if (ref.watch(combinedCategorySelectedProvider)) {
    return before?.wholeEvent ?? false;
  }
  final (id, tours) = ref.watch(
    tourDetailScreenProvider.select(
      (state) =>
          (state.valueOrNull?.aboutTourModel.id, state.valueOrNull?.tours),
    ),
  );
  final tour = tours?.where((model) => model.tour.id == id).firstOrNull?.tour;
  if (tour == null || isVirtualGamebaseId(tour.id)) return false;
  final (:knockout, :team) = ref.watch(
    knockoutTournamentStateProvider(
      tour.id,
    ).select((state) => (knockout: state.isKnockout, team: state.isTeamEvent)),
  );
  // A team event has a tab of players beside its table already.
  if (team) return false;
  final related = standingsToursFor(
    tours!,
    tourId: tour.id,
    tourName: tour.name,
  );
  if (tour.players.any((player) => (player.score ?? 0) > 0) &&
      (tour.usesExternalStandings || knockout || related.length > 1)) {
    return false;
  }
  // Memoize on structural summary of gamesTourProvider so live move/clock
  // ticks do not re-scan raw games and the initial round preview resolves
  // the label without waiting for completeGamesTourProvider.
  final summary = ref.watch(
    gamesTourProvider(tour.id).select(_summarizeRawGamesForOnlyPlayers),
  );
  if (!summary.hasGames) return before != null;
  if (summary.begunCount == 0) {
    return before != null || summary.gameCount > 0;
  }
  // Do not eagerly hydrate sibling board-pagination tours while on Games.
  if (related.length > 1 || knockout || tour.usesExternalStandings) {
    return false;
  }
  final roundStarts = ref.watch(eventRoundStartsProvider(tour.id));
  final games = ref.read(gamesTourProvider(tour.id)).valueOrNull;
  return _onlyPlayersFromRawGames(
    games,
    roundStarts: roundStarts,
    knockout: knockout,
    usesExternalStandings: tour.usesExternalStandings,
    listed: tour.players.length,
    format: tour.info.format,
    hasBefore: before != null,
  );
});

/// What is known of an event's play while its page is open.
enum EventPlay {
  /// Its games are not in yet.
  loading,

  /// Nothing has begun in this phone's copy or in the opening round, which
  /// the whole event may still correct.
  unsure,

  /// The server's own word that nothing has begun.
  notBegun,

  /// It has begun, and only the opening round is in yet: one round cannot
  /// tell whether ChessEver has the whole event.
  openingRound,
  begun,
}

final eventPlayProvider = Provider.autoDispose.family<EventPlay, String>((
  ref,
  tourId,
) {
  final tours = ref.watch(
    tourDetailScreenProvider.select((state) => state.valueOrNull?.tours),
  );
  if (ref.watch(combinedCategorySelectedProvider)) {
    // Straight from the server: the page's own list starts out empty.
    final live = ref.watch(liveTourIdProvider).valueOrNull;
    if (live == null || tours == null) return EventPlay.unsure;
    return tours.any((model) => live.contains(model.tour.id))
        ? EventPlay.begun
        : EventPlay.notBegun;
  }
  if (tourId.isEmpty) return EventPlay.loading;
  // Taken before the selector, which must not read providers itself.
  final loader = ref.watch(gamesTourProvider(tourId).notifier);
  final games = ref.watch(
    gamesTourProvider(tourId).select(
      (state) => (
        loading: !state.hasValue && !state.hasError,
        begun: state.valueOrNull?.any(_rawGameHasBegun) ?? false,
        listed: loader.isCatalogComplete,
        whole: state.hasValue && loader.hasReadWholeEvent,
      ),
    ),
  );
  if (games.loading) return EventPlay.loading;
  final scored =
      tours?.any(
        (model) =>
            model.tour.id == tourId &&
            model.tour.players.any((player) => (player.score ?? 0) > 0),
      ) ??
      false;
  if (games.begun || scored) {
    return games.listed ? EventPlay.begun : EventPlay.openingRound;
  }
  return games.whole ? EventPlay.notBegun : EventPlay.unsure;
});

/// Whether the table's tab is called Players and not Standings. The name is
/// fixed once the games are in, so that it never jumps while the page loads.
/// It changes once more only when the event begins while the page is open:
/// after the server said that nothing had, and with the table itself.
final standingsTabSaysPlayersProvider = NotifierProvider.autoDispose
    .family<StandingsTabSaysPlayers, bool, String>(StandingsTabSaysPlayers.new);

class StandingsTabSaysPlayers extends AutoDisposeFamilyNotifier<bool, String> {
  bool? _settled;
  bool _awaitsStart = false;

  @override
  bool build(String tourId) {
    if (_settled == false) return false;
    final onlyPlayers = ref.watch(standingsAreOnlyPlayersProvider);
    final play = ref.watch(eventPlayProvider(tourId));
    if (_settled == null) {
      if (play == EventPlay.loading) return onlyPlayers;
      if (play == EventPlay.openingRound) return false;
      _settled = onlyPlayers;
    }
    if (play == EventPlay.notBegun) _awaitsStart = true;
    if (_awaitsStart && play == EventPlay.begun && !onlyPlayers) {
      _settled = false;
    }
    return _settled!;
  }
}
