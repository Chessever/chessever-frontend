// Canonical event-id helpers shared by Calendar, For You, Current, and
// notification dispatch.
//
// Notification outbox / onesignal-dispatch match recipients with exact
// equality on `user_favorite_events.event_id == group_broadcasts.id`.
// Calendar community cards historically stored synthetic `cal_event_*` ids.
// These helpers keep star state and dispatch aligned across surfaces.

import 'package:chessever2/repository/favorites/models/favorite_event.dart';

final _notIdCharacter = RegExp(r'[^\w\-]');

/// Sanitize an event display name the same way calendar cards build their id.
String sanitizeEventNameForFavoriteId(String name) {
  return name
      .replaceAll(' ', '_')
      .replaceAll(_notIdCharacter, '')
      .toLowerCase();
}

/// Synthetic calendar / community favorite id: `cal_event_<sanitized_name>`.
String calendarEventFavoriteIdFromName(String name) {
  return 'cal_event_${sanitizeEventNameForFavoriteId(name)}';
}

/// True when [eventId] is a synthetic calendar (or legacy TWIC) id that will
/// never match `notification_outbox.group_broadcast_id` unless remapped.
bool isSyntheticFavoriteEventId(String eventId) {
  return eventId.startsWith('cal_event_') || eventId.startsWith('twic_event_');
}

/// True when [eventId] names a starred row that is not a tournament: a
/// collection (`collection:<slug>`), a collection author
/// (`collection_author:<catalog id>`) or a smart event (`smart_event:…`).
///
/// These share the favorites table but never the tournament aliasing: a
/// collection titled like the event it covers must not be read as that
/// event's star, nor the other way round. They match by exact id only.
bool isNonEventFavoriteId(String eventId) {
  return eventId.startsWith('collection:') ||
      eventId.startsWith('collection_author:') ||
      eventId.startsWith('smart_event:');
}

/// All id strings that should be treated as "this event" for star UI and
/// recipient resolution, given a stored or card [eventId] and optional
/// display [eventName].
///
/// Always includes [eventId]. When [eventName] is non-empty also includes the
/// calendar alias so a Lichess broadcast star and a calendar card for the same
/// tournament share one favorite state.
Set<String> favoriteEventIdCandidates(
  String eventId, {
  String? eventName,
}) {
  final ids = <String>{eventId};
  if (isNonEventFavoriteId(eventId)) return ids;
  final name = eventName?.trim();
  if (name != null && name.isNotEmpty) {
    ids.add(calendarEventFavoriteIdFromName(name));
  }
  return ids;
}

/// Whether a stored favorite row matches a card / outbox id.
///
/// Checks:
/// 1. exact `eventId`
/// 2. metadata aliases written on star (`cal_event_alias`, `source_event_id`)
/// 3. calendar alias of the favorite's display name vs the card id
bool favoriteEventMatchesId({
  required String storedEventId,
  required String candidateId,
  String? eventName,
  Map<String, dynamic>? metadata,
}) {
  if (storedEventId == candidateId) return true;
  if (isNonEventFavoriteId(storedEventId) ||
      isNonEventFavoriteId(candidateId)) {
    return false;
  }

  final meta = metadata ?? const <String, dynamic>{};
  final calAlias = meta['cal_event_alias'] as String?;
  if (calAlias != null && calAlias == candidateId) return true;
  final sourceId = meta['source_event_id'] as String?;
  if (sourceId != null && sourceId == candidateId) return true;

  final name = eventName?.trim();
  if (name != null && name.isNotEmpty) {
    if (calendarEventFavoriteIdFromName(name) == candidateId) return true;
  }

  // Card is a real GBID, favorite is still a cal_event_* with same name alias.
  if (isSyntheticFavoriteEventId(storedEventId) &&
      !isSyntheticFavoriteEventId(candidateId) &&
      name != null &&
      name.isNotEmpty) {
    // Cannot prove GBID equality without a lookup; name alias is the bridge
    // only when the card is the calendar form. Leave GBID→cal to metadata.
  }

  return false;
}

/// When an event was starred, looked up by its ids and its name the way a
/// card's own star is (`eventIsFavorited`): the stored id, the aliases written
/// with the star, the calendar alias of its name, or the name. The newest star
/// wins, null is not starred. Indexed once, for lists that ask for every event
/// they hold.
DateTime? Function(Iterable<String> eventIds, String eventName)
favoriteEventStars(Iterable<FavoriteEvent> favorites) {
  final byId = <String, DateTime>{};
  final byName = <String, DateTime>{};
  void add(Map<String, DateTime> index, String? key, DateTime at) {
    if (key == null || key.isEmpty) return;
    final known = index[key];
    if (known == null || at.isAfter(known)) index[key] = at;
  }

  for (final favorite in favorites) {
    final at = favorite.createdAt;
    add(byId, favorite.eventId, at);
    // A starred collection titled like an event is not its star.
    if (isNonEventFavoriteId(favorite.eventId)) continue;
    final name = favorite.eventName.trim();
    add(byId, favorite.metadata['cal_event_alias'] as String?, at);
    add(byId, favorite.metadata['source_event_id'] as String?, at);
    if (name.isEmpty) continue;
    add(byId, calendarEventFavoriteIdFromName(name), at);
    add(byName, name.toLowerCase(), at);
  }
  return (eventIds, eventName) {
    if (byId.isEmpty) return null;
    var newest = byName[eventName.trim().toLowerCase()];
    for (final id in eventIds) {
      final at = byId[id];
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }
    return newest;
  };
}
