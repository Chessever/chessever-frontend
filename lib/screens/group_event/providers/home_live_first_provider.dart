import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';

/// Whether [event] is live, by the test its card uses for the LIVE label:
/// its own category, or the strict live-ids stream, which can lead the
/// category by a refresh as a round starts.
bool isLiveEvent(GroupEventCardModel event, Set<String> liveIds) =>
    event.tourEventCategory == TourEventCategory.live ||
    liveIds.contains(event.id);

/// [events] with the live ones ([isLiveEvent]) first, keeping the given order
/// on both sides of the split. Returns the same list when nothing (or
/// everything) is live.
List<GroupEventCardModel> liveEventsFirst(
  List<GroupEventCardModel> events,
  Set<String> liveIds,
) {
  final live = <GroupEventCardModel>[];
  final rest = <GroupEventCardModel>[];
  for (final event in events) {
    (isLiveEvent(event, liveIds) ? live : rest).add(event);
  }
  if (live.isEmpty || rest.isEmpty) return events;
  return [...live, ...rest];
}

/// Today's and Current's order: starred events (live first), hearted events
/// (live first), admin pins (newest pin first, as `prioritizePinnedTours`
/// orders them), other live events, then the rest. An event belongs to the
/// first group that fits; the order inside a group is the one given. Returns
/// the same list when nothing moves.
List<GroupEventCardModel> homeEventsOrder(
  List<GroupEventCardModel> events, {
  Set<String> liveIds = const <String>{},
  Set<String> starredIds = const <String>{},
  Set<String> heartedIds = const <String>{},
}) {
  final starred = <GroupEventCardModel>[];
  final pins = <GroupEventCardModel>[];
  final hearted = <GroupEventCardModel>[];
  final live = <GroupEventCardModel>[];
  final rest = <GroupEventCardModel>[];
  for (final event in events) {
    if (starredIds.contains(event.id)) {
      starred.add(event);
    } else if (heartedIds.contains(event.id)) {
      hearted.add(event);
    } else if (event.pinnedAt != null) {
      pins.add(event);
    } else if (isLiveEvent(event, liveIds)) {
      live.add(event);
    } else {
      rest.add(event);
    }
  }
  pins.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : a.id.compareTo(b.id);
  });
  final ordered = [
    ...liveEventsFirst(starred, liveIds),
    ...liveEventsFirst(hearted, liveIds),
    ...pins,
    ...live,
    ...rest,
  ];
  var same = ordered.length == events.length;
  if (same) {
    for (var i = 0; i < events.length; i++) {
      if (!identical(ordered[i], events[i])) {
        same = false;
        break;
      }
    }
  }
  return same ? events : ordered;
}

/// The ids of the events in play: the strict live-ids stream once it has a
/// value ([strict]), else the copy the events list keeps of it ([mirror]).
Set<String> homeLiveEventIds({
  required List<String>? strict,
  required List<String> mirror,
}) => (strict ?? mirror).toSet();
