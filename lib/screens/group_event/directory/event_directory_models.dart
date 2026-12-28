import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// The desktop Events directory's scopes, in the same order and words.
enum EventDirectoryFilter {
  // Keep shared URLs compatible with existing /events links.
  all('Major Events'),
  fide('All Events'),
  chesscom('Chess.com');

  const EventDirectoryFilter(this.label);
  final String label;
}

/// The three lists every scope has.
enum EventPeriod {
  past('Past'),
  current('Current'),
  upcoming('Upcoming');

  const EventPeriod(this.label);
  final String label;
}

/// One read of the website's public Events directory
/// (`/api/events/directory?view=timeline`).
typedef EventDirectorySelection = ({
  EventPeriod period,
  String query,
  String? date,
  String? month,
  int page,
});

const EventDirectorySelection defaultEventDirectory = (
  period: EventPeriod.current,
  query: '',
  date: null,
  month: null,
  page: 0,
);

class EventCardData {
  EventCardData(Map<String, dynamic> json, {int? timelineRenderedAt})
    : raw = json,
      slug = json['slug'] as String,
      title = json['title'] as String,
      state = json['state'] as String,
      start = json['start'] as String?,
      startsAt = json['startsAt'] as String?,
      end = json['end'] as String?,
      location = json['location'] as String?,
      venue = json['venue'] as String?,
      edition = json['editionId'] as String?,
      image = json['image'] as String?,
      groupIds =
          (json['groupIds'] as List?)?.whereType<String>().toList() ?? const [],
      maxAvgElo = (json['maxAvgElo'] as num?)?.round() ?? 0,
      pinnedAt = DateTime.tryParse(json['pinnedAt'] as String? ?? ''),
      winner = switch (json['winner']) {
        {'name': final String name} && final Map winner => (
          name: name,
          title: winner['title'] as String?,
          federation: winner['federation'] as String?,
        ),
        _ => null,
      },
      section = json['section'] as String?,
      round = json['round'] as String?,
      nextRoundAt = json['nextRoundAt'] as String?,
      nextRoundDateOnly = json['nextRoundDateOnly'] == true;

  /// The card as the website sent it, kept for the offline cache.
  final Map<String, dynamic> raw;

  final String slug;
  final String title;
  final String state;
  final String? start;
  final String? startsAt;
  final String? round;
  final String? nextRoundAt;

  /// The next round's day is known, its time is not.
  final bool nextRoundDateOnly;
  final String? end;
  final String? location;

  /// Where an event without a picture is played, for its flag.
  final String? venue;
  final String? edition;
  final String? image;
  final List<String> groupIds;
  final int maxAvgElo;
  final DateTime? pinnedAt;

  /// Where the card opens its event, when not on the event's own first page.
  final String? section;

  /// Who won a finished edition, when its result is recorded.
  final ({String name, String? title, String? federation})? winner;

  /// The shared Live rule: the server's `live`, or one of its groups among
  /// [liveEventIds].
  bool isLiveAmong(Set<String> liveEventIds) =>
      state == 'live' || groupIds.any((id) => liveEventIds.contains(id));

  /// The id the app's favorites and event menu use for this card: a group
  /// broadcast id when it has one, the calendar card id for a calendar
  /// entry, else the event slug.
  String get appId {
    if (groupIds.isNotEmpty) return groupIds.first;
    // A website slug never matches a broadcast; the calendar alias is what
    // the app already remaps to the matching broadcast when one exists.
    return calendarEventFavoriteIdFromName(title);
  }

  /// The card as the app's shared event model, for favorites and the
  /// long-press menu.
  GroupEventCardModel toCardModel({bool? live}) {
    final startDate = eventDirectoryCalendarDay(start ?? startsAt);
    final endDate = eventDirectoryCalendarDay(end);
    final isLive = live ?? state == 'live';
    return GroupEventCardModel(
      id: appId,
      title: title,
      dates: TimeUtils.formatDateRange(startDate, endDate),
      maxAvgElo: maxAvgElo,
      timeUntilStart: '',
      tourEventCategory: isLive
          ? TourEventCategory.live
          : state == 'past'
          ? TourEventCategory.completed
          : state == 'upcoming'
          ? TourEventCategory.upcoming
          : TourEventCategory.ongoing,
      timeControl: '',
      endDate: endDate,
      startDate: startDate,
      location: location ?? venue,
      pinnedAt: pinnedAt,
      eventSource: groupIds.isEmpty
          ? EventSource.communityEvent
          : EventSource.lichessBroadcast,
    );
  }
}

class EventDirectoryPage {
  EventDirectoryPage(Map<String, dynamic> json, {this.timelineRenderedAt})
    : groups = {
        for (final group in _objects(json['groups']))
          group['title'] as String: [
            for (final card in _objects(group['cards']))
              EventCardData(card, timelineRenderedAt: timelineRenderedAt),
          ],
      },
      nextPage = json['nextPage'] as int?,
      globe = json['globe'] != false;

  final Map<String, List<EventCardData>> groups;

  /// The globe's off switch, read from the list itself (not shown on mobile
  /// yet).
  final bool globe;
  final int? nextPage;
  final int? timelineRenderedAt;

  // Older deployments return a single combined page. Never leak Upcoming
  // into Current (or present an ongoing event as a future start) on rollout.
  factory EventDirectoryPage.forPeriod(
    Map<String, dynamic> json,
    EventPeriod period, {
    DateTime? now,
  }) {
    if (json['view'] == 'timeline' || period == EventPeriod.past) {
      return EventDirectoryPage(
        json,
        timelineRenderedAt:
            period == EventPeriod.current && json['renderedAt'] is int
            ? json['renderedAt'] as int
            : null,
      );
    }
    final instant = (now ?? DateTime.now()).toUtc();
    final today = instant.toIso8601String().substring(0, 10);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final group in _objects(json['groups'])) {
      for (final card in _objects(group['cards'])) {
        final start = (card['start'] as String?)?.split('T').first;
        final end = (card['end'] as String?)?.split('T').first;
        final opening = DateTime.tryParse(card['startsAt'] as String? ?? '');
        final live = card['state'] == 'live';
        final ongoing =
            live ||
            card['state'] == 'current' ||
            ((end == null || end.compareTo(today) >= 0) &&
                (opening != null
                    ? !opening.isAfter(instant)
                    : start != null && start.compareTo(today) <= 0));
        if (ongoing != (period == EventPeriod.current)) continue;
        final label = live
            ? 'Live now'
            : ongoing
            ? 'Between rounds'
            : 'Upcoming';
        (groups[label] ??= []).add({
          ...card,
          if (ongoing && !live) 'state': 'current',
        });
      }
    }
    return EventDirectoryPage({
      ...json,
      'groups': [
        for (final entry in groups.entries)
          {'title': entry.key, 'cards': entry.value},
      ],
    });
  }
}

List<Map<String, dynamic>> _objects(Object? json) =>
    (json as List? ?? const []).cast<Map<String, dynamic>>();

/// One page of every event, in the three baked groups the list shows:
/// Major Events, Chess.com and everything else (the FIDE calendar and
/// community entries).
class EventDirectoryMergedPage {
  const EventDirectoryMergedPage({
    required this.major,
    required this.chesscom,
    required this.other,
    this.nextPage,
  });

  final List<EventCardData> major;
  final List<EventCardData> chesscom;
  final List<EventCardData> other;
  final int? nextPage;

  factory EventDirectoryMergedPage.fromJson(Map<String, dynamic> json) {
    List<EventCardData> cards(String key) => [
      for (final card in _objects(json[key])) EventCardData(card),
    ];
    return EventDirectoryMergedPage(
      major: cards('major'),
      chesscom: cards('chesscom'),
      other: cards('other'),
      nextPage: json['nextPage'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
    'major': [for (final card in major) card.raw],
    'chesscom': [for (final card in chesscom) card.raw],
    'other': [for (final card in other) card.raw],
    if (nextPage case final next?) 'nextPage': next,
  };
}

/// Reads the calendar date part of an event timestamp, so a UTC instant
/// never shifts an event's day in the Americas.
DateTime? eventDirectoryCalendarDay(String? raw) =>
    raw == null ? null : DateTime.tryParse(raw.split('T').first);

/// The server clock is UTC. Regroup after combining pages, using the device's
/// calendar boundaries (including 23- and 25-hour days).
Map<String, List<EventCardData>> currentEventGroups(
  Iterable<EventCardData> cards,
  DateTime now, {
  Set<String> liveEventIds = const {},
}) {
  final local = now.toLocal();
  final tomorrow = DateTime(local.year, local.month, local.day + 1);
  final afterTomorrow = DateTime(local.year, local.month, local.day + 2);
  final pinned = <EventCardData>[];
  final live = <EventCardData>[];
  final today = <EventCardData>[];
  final nextDay = <EventCardData>[];
  final rest = <EventCardData>[];
  for (final card in cards) {
    if (card.pinnedAt != null) {
      pinned.add(card);
      continue;
    }
    if (card.isLiveAmong(liveEventIds)) {
      live.add(card);
      continue;
    }
    final next = DateTime.tryParse(card.nextRoundAt ?? '');
    if (next == null || !next.isAfter(now) || !next.isBefore(afterTomorrow)) {
      rest.add(card);
    } else if (next.isBefore(tomorrow)) {
      today.add(card);
    } else {
      nextDay.add(card);
    }
  }
  pinned.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : a.slug.compareTo(b.slug);
  });
  return {
    if (pinned.isNotEmpty) 'Pinned': pinned,
    if (live.isNotEmpty) 'Live now': live,
    if (today.isNotEmpty) 'Playing later today': today,
    if (nextDay.isNotEmpty) 'Playing tomorrow': nextDay,
    if (rest.isNotEmpty) 'Between rounds': rest,
  };
}

/// Match the directory's UTC date fields. An event spanning two months
/// belongs once, under the month it finishes in Past or starts in Upcoming.
/// Events pinned by admins lead Upcoming in their own section, newest pin
/// first.
Map<String, List<EventCardData>> monthSections(
  EventPeriod period,
  Iterable<EventCardData> cards,
) {
  final past = period == EventPeriod.past;
  final dated = <DateTime, List<EventCardData>>{};
  final undated = <EventCardData>[];
  final pinned = <EventCardData>[];
  for (final card in cards) {
    if (!past && card.pinnedAt != null) {
      pinned.add(card);
      continue;
    }
    final start = card.start ?? card.startsAt;
    final raw = past ? card.end ?? start : start ?? card.end;
    final day = raw == null ? null : DateTime.tryParse(raw.split('T').first);
    if (day == null) {
      undated.add(card);
    } else {
      (dated[DateTime.utc(day.year, day.month)] ??= []).add(card);
    }
  }
  pinned.sort((a, b) => b.pinnedAt!.compareTo(a.pinnedAt!));
  final months = dated.keys.toList()..sort();
  final label = DateFormat.yMMMM('en_US');
  return {
    if (pinned.isNotEmpty) 'Pinned': pinned,
    for (final month in past ? months.reversed : months)
      label.format(month): dated[month]!,
    if (undated.isNotEmpty) 'Dates to be confirmed': undated,
  };
}

/// Use the same ranking as the phone's Current list. A directory card can
/// combine several sections, so match all their group IDs to local favorites.
List<EventCardData> rankCurrent(
  WidgetRef ref,
  Iterable<EventCardData> cards,
  Set<String> liveIds,
) {
  final players = ref.watch(eventFavoritePlayersCacheProvider);
  final stars = <String, DateTime>{};
  if (cards.any((card) => card.groupIds.isNotEmpty)) {
    final favorites = ref.watch(favoriteEventsProvider).valueOrNull;
    if (favorites != null) {
      for (final favorite in favorites) {
        stars[favorite.eventId] = favorite.createdAt;
      }
    }
  }
  final broadcasts = Map<GroupEventCardModel, EventCardData>.identity();
  final calendar = <EventCardData>[];
  for (final card in cards) {
    if (card.groupIds.isEmpty) {
      calendar.add(card);
      continue;
    }
    final id = card.groupIds.reduce((a, b) {
      final starred = stars[b];
      if (starred != null) {
        return stars[a] == null || starred.isAfter(stars[a]!) ? b : a;
      }
      if (stars.containsKey(a)) return a;
      return (players[b]?.count ?? 0) > (players[a]?.count ?? 0) ? b : a;
    });
    final event = GroupEventCardModel(
      id: id,
      title: card.title,
      dates: '',
      maxAvgElo: card.maxAvgElo,
      pinnedAt: card.pinnedAt,
      timeUntilStart: '',
      tourEventCategory: card.isLiveAmong(liveIds)
          ? TourEventCategory.live
          : TourEventCategory.ongoing,
      timeControl: '',
      startDate: DateTime.tryParse(card.start ?? card.startsAt ?? ''),
      endDate: DateTime.tryParse(card.end ?? ''),
    );
    broadcasts[event] = card;
  }
  final ranked = ref
      .watch(tournamentSortingServiceProvider)
      .sortBasedOnFavorite(
        tours: broadcasts.keys.toList(),
        favorites: stars.keys.toList(),
        favoriteTimestamps: stars,
        eventFavoritePlayersMap: players,
        prioritizePins: true,
      );
  return [for (final event in ranked) broadcasts[event]!, ...calendar];
}
