import 'dart:async';

import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Rounds often begin a little late, and their games are published later
/// still. Until this long after the start the page keeps waiting for them.
const Duration kEventStartGrace = Duration(hours: 1);

/// What the Games tab can say while there is no game to list yet.
@immutable
class EventBeforeStart {
  const EventBeforeStart({
    required this.categories,
    required this.selectedTourId,
    required this.startsAt,
    required this.wholeEvent,
  });

  /// The categories the schedule covers: all of them before the event, else
  /// only the selected one, whose stage is still to come.
  final List<TourModel> categories;
  final String selectedTourId;

  /// The first of [categories] to start.
  final DateTime startsAt;

  /// Nothing in the event has started.
  final bool wholeEvent;

  List<String> get tourIds => [for (final model in categories) model.tour.id];

  // Value-equal, so looking at the clock again rebuilds nothing until the
  // answer changes.
  @override
  bool operator ==(Object other) =>
      other is EventBeforeStart &&
      other.selectedTourId == selectedTourId &&
      other.startsAt == startsAt &&
      other.wholeEvent == wholeEvent &&
      listEquals(other.categories, categories);

  @override
  int get hashCode => Object.hash(
    selectedTourId,
    startsAt,
    wholeEvent,
    Object.hashAll(categories),
  );
}

/// Null once the selected category has started, and for an event without
/// dates. A category in play before its planned start has started too: its
/// date is wrong, or was moved forward.
///
/// [firstRound] is the start of the selected category's first round where it
/// is known. Later than the category's date (an opening ceremony, a delay),
/// it is the start.
EventBeforeStart? resolveEventBeforeStart(
  TourDetailViewModel detail,
  DateTime now, {
  DateTime? firstRound,
}) {
  final selectedId = detail.aboutTourModel.id;
  if (isVirtualGamebaseId(selectedId)) return null;
  final categories = visibleEventCategories(detail.tours);
  DateTime? startOf(TourModel model) {
    final date = model.tour.dates.firstOrNull;
    return date != null &&
            firstRound != null &&
            model.tour.id == selectedId &&
            firstRound.isAfter(date)
        ? firstRound
        : date;
  }

  bool live(TourModel model) => detail.liveTourIds.contains(model.tour.id);
  bool ahead(TourModel model) {
    final start = startOf(model);
    if (start == null || !start.add(kEventStartGrace).isAfter(now)) {
      return false;
    }
    return !(live(model) && start.isAfter(now));
  }

  final selected = categories
      .where((model) => model.tour.id == selectedId)
      .firstOrNull;
  if (selected == null || !ahead(selected)) return null;
  // A stage nobody has timed yet (a final) has not started either.
  final wholeEvent =
      categories.every((model) => startOf(model) == null || ahead(model)) &&
      !categories.any(live);
  final shown = wholeEvent ? categories : [selected];
  return EventBeforeStart(
    categories: shown,
    selectedTourId: selectedId,
    startsAt: shown
        .map(startOf)
        .nonNulls
        .reduce((a, b) => a.isBefore(b) ? a : b),
    wholeEvent: wholeEvent,
  );
}

/// How often the page looks at the clock again. Short, because a phone's
/// timers rest while it sleeps.
const Duration _clockCheckInterval = Duration(minutes: 1);

final eventBeforeStartProvider = Provider.autoDispose<EventBeforeStart?>((ref) {
  final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
  if (detail == null) return null;
  final now = DateTime.now();
  final before =
      resolveEventBeforeStart(detail, now) ??
      switch (_lateFirstRound(ref, detail)) {
        final firstRound? => resolveEventBeforeStart(
          detail,
          now,
          firstRound: firstRound,
        ),
        null => null,
      };
  if (before != null) {
    // Nothing else says that the wait is over when no pairings ever come.
    final timer = Timer(_clockCheckInterval, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return before;
});

/// What an empty standings table says: before the start, when it will come.
/// Combined goes by the whole event, a table of one category by its own start.
String watchStandingsEmptyTitle(WidgetRef ref, {bool combined = false}) {
  final before = ref.watch(eventBeforeStartProvider);
  return before != null && (!combined || before.wholeEvent)
      ? 'Standings appear after the first round.'
      : 'No data available';
}

/// The selected category's first round, for a category whose date has passed.
/// Read from the rounds the header has loaded anyway, so an event in play or
/// finished costs nothing more: its first round is in the past.
DateTime? _lateFirstRound(Ref ref, TourDetailViewModel detail) {
  if (detail.tours.isEmpty || ref.watch(combinedCategorySelectedProvider)) {
    return null;
  }
  return ref.watch(
    gamesAppBarProvider.select(
      (rounds) => rounds.valueOrNull?.gamesAppBarModels
          .map((round) => round.startsAt)
          .nonNulls
          .fold<DateTime?>(
            null,
            (first, start) =>
                first == null || start.isBefore(first) ? start : first,
          ),
    ),
  );
}

/// The Games tab has nothing to list because play has not begun: the header
/// names the event and there is nothing to search. False as soon as the first
/// pairings are in, and until it is known that there are none.
final eventAwaitsGamesProvider =
    NotifierProvider.autoDispose<_EventAwaitsGames, bool>(
      _EventAwaitsGames.new,
    );

class _EventAwaitsGames extends AutoDisposeNotifier<bool> {
  /// The event last seen without games. Its header keeps still while another
  /// of its groups loads; any other event opens with its usual header.
  String? _awaiting;

  @override
  bool build() {
    final before = ref.watch(eventBeforeStartProvider);
    if (before == null) {
      _awaiting = null;
      return false;
    }
    final eventId = ref.watch(
      selectedBroadcastModelProvider.select((broadcast) => broadcast?.id),
    );
    final empty = ref.watch(combinedCategorySelectedProvider)
        ? _combinedIsEmpty(before)
        : _categoryIsEmpty();
    if (empty == null) return _awaiting != null && _awaiting == eventId;
    _awaiting = empty ? eventId : null;
    return empty;
  }

  /// Null while the category's games are loading.
  bool? _categoryIsEmpty() {
    final screen = ref.watch(
      gamesTourScreenProvider.select((games) {
        if (games.hasError) return false;
        final data = games.valueOrNull;
        if (data == null) return null;
        return !data.isSearchMode && data.gamesTourModels.isEmpty;
      }),
    );
    if (screen != true) return screen;
    return ref.watch(
      gamesTourGroupedProvider.select((grouped) {
        if (grouped.gamesByRound.values.any((games) => games.isNotEmpty)) {
          return false;
        }
        return grouped.isLoading || grouped.isFetchingPairings ? null : true;
      }),
    );
  }

  /// Combined lists every category, so one of them being empty says nothing.
  /// Null while they are loading.
  bool? _combinedIsEmpty(EventBeforeStart before) {
    if (!before.wholeEvent) return false;
    return ref.watch(
      combinedGamesPresentationProvider.select((games) {
        if (games.isLoading) return null;
        return games.error == null &&
            !games.isSearchMode &&
            games.layout.itemCount == 0;
      }),
    );
  }
}
