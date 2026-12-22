import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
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
}

/// Null once the selected category has started, and for an event without
/// dates.
EventBeforeStart? resolveEventBeforeStart(
  TourDetailViewModel detail,
  DateTime now,
) {
  final selectedId = detail.aboutTourModel.id;
  if (isVirtualGamebaseId(selectedId)) return null;
  final categories = visibleEventCategories(detail.tours);
  DateTime? startOf(TourModel model) => model.tour.dates.firstOrNull;
  bool ahead(TourModel model) =>
      startOf(model)?.add(kEventStartGrace).isAfter(now) ?? false;

  final selected = categories
      .where((model) => model.tour.id == selectedId)
      .firstOrNull;
  if (selected == null || !ahead(selected)) return null;
  final wholeEvent = categories.every(ahead);
  final shown = wholeEvent ? categories : [selected];
  return EventBeforeStart(
    categories: shown,
    selectedTourId: selectedId,
    startsAt: shown
        .map((model) => startOf(model)!)
        .reduce((a, b) => a.isBefore(b) ? a : b),
    wholeEvent: wholeEvent,
  );
}

final eventBeforeStartProvider = Provider.autoDispose<EventBeforeStart?>((ref) {
  final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
  if (detail == null) return null;
  return resolveEventBeforeStart(detail, DateTime.now());
});

/// The Games tab has nothing to list because play has not begun: the header
/// names the event and there is nothing to search. False as soon as the first
/// pairings are in.
final eventAwaitsGamesProvider = Provider.autoDispose<bool>((ref) {
  if (ref.watch(eventBeforeStartProvider) == null) return false;
  final nothingListed = ref.watch(
    gamesTourScreenProvider.select((games) {
      final data = games.valueOrNull;
      return data == null ||
          (!data.isSearchMode && data.gamesTourModels.isEmpty);
    }),
  );
  if (!nothingListed) return false;
  return !ref.watch(
    gamesTourGroupedProvider.select(
      (grouped) => grouped.gamesByRound.values.any((games) => games.isNotEmpty),
    ),
  );
});
