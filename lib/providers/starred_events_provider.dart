import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:collection/collection.dart';

/// A star on a real event.
bool isEventStar(FavoriteEvent star) =>
    !isNonEventFavoriteId(star.eventId) &&
    !const {'collection', 'smart_event'}.contains(star.metadata['kind']) &&
    star.metadata['type'] != 'smart_event';

/// The star on the event [id] called [name], also when it was starred from
/// the calendar, before the event had its own id.
FavoriteEvent? eventStarFor(
  Iterable<FavoriteEvent> stars, {
  required String id,
  String? name,
}) {
  final ids = [
    id,
    if (name != null && name.isNotEmpty) calendarEventFavoriteIdFromName(name),
  ];
  return stars.firstWhereOrNull(
    (star) => ids.any(
      (candidate) => favoriteEventMatchesId(
        storedEventId: star.eventId,
        candidateId: candidate,
        eventName: star.eventName,
        metadata: star.metadata,
      ),
    ),
  );
}

/// What the event [star] chose for itself; null while the account's choices
/// hold. An event with alerts of its own in the database only has its bell.
EventAlerts? ownEventAlerts(FavoriteEvent star) =>
    kBellOnlyEvents.contains(star.eventId)
    ? null
    : EventAlerts.ownOf(star.metadata);

/// What the event [star] sends while its bell is on.
EventAlerts eventAlertsOf(FavoriteEvent star, NotificationPreferences? prefs) =>
    kBellOnlyEvents.contains(star.eventId)
    ? const EventAlerts()
    : ownEventAlerts(star) ?? prefs?.eventAlerts ?? const EventAlerts();

/// The choice an event needs for itself so that a yes to it rings although
/// the account's choices send nothing for it: all of them off, or alerts of
/// its [timeControl] off. Null when the account's are enough.
EventAlerts? eventAlertsForYes(
  NotificationPreferences prefs, {
  required String eventId,
  String? timeControl,
}) {
  if (kBellOnlyEvents.contains(eventId)) return null;
  final base = prefs.eventAlerts;
  if (base.isQuiet) return const EventAlerts();
  return prefs.eventSpeedOn(timeControl) ? null : base;
}
