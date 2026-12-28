import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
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
    this.completeUntil,
  });

  final List<EventCardData> major;
  final List<EventCardData> chesscom;
  final List<EventCardData> other;
  final int? nextPage;

  /// The calendar day every feed with more pages has reached. Cards past it
  /// wait for the next page so nothing lands above what is already shown.
  final DateTime? completeUntil;

  factory EventDirectoryMergedPage.fromJson(Map<String, dynamic> json) {
    List<EventCardData> cards(String key) => [
      for (final card in _objects(json[key])) EventCardData(card),
    ];
    return EventDirectoryMergedPage(
      major: cards('major'),
      chesscom: cards('chesscom'),
      other: cards('other'),
      nextPage: json['nextPage'] as int?,
      completeUntil: eventDirectoryCalendarDay(
        json['completeUntil'] as String?,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'major': [for (final card in major) card.raw],
    'chesscom': [for (final card in chesscom) card.raw],
    'other': [for (final card in other) card.raw],
    if (nextPage case final next?) 'nextPage': next,
    if (completeUntil case final day?)
      'completeUntil': _dayOnly(day).toIso8601String(),
  };
}

/// Reads the calendar date part of an event timestamp, so a UTC instant
/// never shifts an event's day in the Americas.
DateTime? eventDirectoryCalendarDay(String? raw) =>
    raw == null ? null : DateTime.tryParse(raw.split('T').first);

DateTime _dayOnly(DateTime day) => DateTime(day.year, day.month, day.day);

int _compareTitleSlugEdition(EventCardData a, EventCardData b) {
  final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
  if (byTitle != 0) return byTitle;
  final bySlug = a.slug.compareTo(b.slug);
  if (bySlug != 0) return bySlug;
  return (a.edition ?? '').compareTo(b.edition ?? '');
}

int _compareRating(EventCardData a, EventCardData b) {
  final engineA = a.maxAvgElo > 3200;
  final engineB = b.maxAvgElo > 3200;
  if (engineA != engineB) return engineA ? 1 : -1;
  return b.maxAvgElo.compareTo(a.maxAvgElo);
}

int _heartCount(EventCardData card, int Function(EventCardData)? hearts) =>
    hearts?.call(card) ?? 0;

/// The directory's date key for Past (finish) or Upcoming (start).
DateTime? _dateKey(EventCardData card, {required bool past}) =>
    eventDirectoryCalendarDay(
      past
          ? (card.end ?? card.start ?? card.startsAt)
          : (card.start ?? card.startsAt ?? card.end),
    );

/// Inside a month: Past newest finish first, Upcoming soonest start first,
/// then title.
List<EventCardData> orderEventDirectoryCardsByDate(
  Iterable<EventCardData> cards, {
  required bool past,
}) {
  DateTime? day(EventCardData card) => _dateKey(card, past: past);
  final ordered = [...cards];
  ordered.sort((a, b) {
    final da = day(a);
    final db = day(b);
    if (da == null && db == null) return _compareTitleSlugEdition(a, b);
    if (da == null) return 1;
    if (db == null) return -1;
    final byDate = past ? db.compareTo(da) : da.compareTo(db);
    if (byDate != 0) return byDate;
    return _compareTitleSlugEdition(a, b);
  });
  return ordered;
}

/// Cards past [completeUntil] wait for the next page so a later page never
/// lands above what is already shown. Admin pins on Upcoming always show.
List<EventCardData> shownDirectoryCards(
  EventPeriod period,
  Iterable<EventCardData> cards,
  DateTime? completeUntil,
) {
  if (completeUntil == null) return [...cards];
  final past = period == EventPeriod.past;
  final upcoming = period == EventPeriod.upcoming;
  final until = _dayOnly(completeUntil);
  final shown = <EventCardData>[];
  for (final card in cards) {
    if (upcoming && card.pinnedAt != null) {
      shown.add(card);
      continue;
    }
    if (!past && !upcoming) {
      shown.add(card);
      continue;
    }
    final day = _dateKey(card, past: past);
    if (day == null) continue;
    final calendarDay = _dayOnly(day);
    if (past ? calendarDay.isAfter(until) : calendarDay.isBefore(until)) {
      shown.add(card);
    }
  }
  return shown;
}

/// The server clock is UTC. Regroup after combining pages, using the device's
/// calendar boundaries (including 23- and 25-hour days).
Map<String, List<EventCardData>> currentEventGroups(
  Iterable<EventCardData> cards,
  DateTime now, {
  Set<String> liveEventIds = const {},
  DateTime? Function(EventCardData card)? starredAt,
  int Function(EventCardData card)? hearts,
}) {
  final local = now.toLocal();
  final tomorrow = DateTime(local.year, local.month, local.day + 1);
  final afterTomorrow = DateTime(local.year, local.month, local.day + 2);
  final starred = <EventCardData>[];
  final pinned = <EventCardData>[];
  final live = <EventCardData>[];
  final today = <EventCardData>[];
  final nextDay = <EventCardData>[];
  final between = <EventCardData>[];
  final comingUp = <EventCardData>[];
  final latest = <EventCardData>[];
  DateTime? starredOf(EventCardData card) => starredAt?.call(card);

  for (final card in cards) {
    final isLive = card.isLiveAmong(liveEventIds);
    final isStarred = starredOf(card) != null;
    if (isLive) {
      if (isStarred) {
        starred.add(card);
      } else if (card.pinnedAt != null) {
        pinned.add(card);
      } else {
        live.add(card);
      }
      continue;
    }
    if (card.state == 'upcoming') {
      comingUp.add(card);
      continue;
    }
    if (card.state == 'past') {
      latest.add(card);
      continue;
    }
    if (isStarred) {
      starred.add(card);
      continue;
    }
    if (card.pinnedAt != null) {
      pinned.add(card);
      continue;
    }
    final next = DateTime.tryParse(card.nextRoundAt ?? '');
    final late =
        card.state == 'current' &&
        !card.nextRoundDateOnly &&
        next != null &&
        !next.isAfter(now) &&
        now.difference(next) <= lateRoundGrace;
    if (late) {
      today.add(card);
    } else if (next != null &&
        next.isAfter(now) &&
        next.isBefore(afterTomorrow)) {
      (next.isBefore(tomorrow) ? today : nextDay).add(card);
    } else {
      between.add(card);
    }
  }

  starred.sort((a, b) {
    final liveA = a.isLiveAmong(liveEventIds);
    final liveB = b.isLiveAmong(liveEventIds);
    if (liveA != liveB) return liveA ? -1 : 1;
    final byStar = starredOf(b)!.compareTo(starredOf(a)!);
    if (byStar != 0) return byStar;
    return _compareTitleSlugEdition(a, b);
  });
  pinned.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : _compareTitleSlugEdition(a, b);
  });
  live.sort((a, b) {
    final countA = _heartCount(a, hearts);
    final countB = _heartCount(b, hearts);
    final heartedA = countA > 0;
    final heartedB = countB > 0;
    if (heartedA != heartedB) return heartedA ? -1 : 1;
    if (heartedA && countA != countB) return countB.compareTo(countA);
    final byRating = _compareRating(a, b);
    if (byRating != 0) return byRating;
    return _compareTitleSlugEdition(a, b);
  });
  int compareScheduled(EventCardData a, EventCardData b) {
    final countA = _heartCount(a, hearts);
    final countB = _heartCount(b, hearts);
    final heartedA = countA > 0;
    final heartedB = countB > 0;
    if (heartedA != heartedB) return heartedA ? -1 : 1;
    if (heartedA && countA != countB) return countB.compareTo(countA);
    final nextA = DateTime.tryParse(a.nextRoundAt ?? '');
    final nextB = DateTime.tryParse(b.nextRoundAt ?? '');
    if (nextA == null && nextB != null) return 1;
    if (nextA != null && nextB == null) return -1;
    if (nextA != null && nextB != null) {
      final byNext = nextA.compareTo(nextB);
      if (byNext != 0) return byNext;
    }
    final byRating = _compareRating(a, b);
    if (byRating != 0) return byRating;
    return _compareTitleSlugEdition(a, b);
  }

  today.sort(compareScheduled);
  nextDay.sort(compareScheduled);
  between.sort(compareScheduled);
  comingUp.sort((a, b) {
    final startA = DateTime.tryParse(a.start ?? a.startsAt ?? a.end ?? '');
    final startB = DateTime.tryParse(b.start ?? b.startsAt ?? b.end ?? '');
    if (startA == null && startB != null) return 1;
    if (startA != null && startB == null) return -1;
    if (startA != null && startB != null) {
      final byStart = startA.compareTo(startB);
      if (byStart != 0) return byStart;
    }
    return _compareTitleSlugEdition(a, b);
  });
  return {
    if (starred.isNotEmpty || pinned.isNotEmpty)
      'Pinned': [...starred, ...pinned],
    if (live.isNotEmpty) 'Live now': live,
    if (today.isNotEmpty) 'Playing later today': today,
    if (nextDay.isNotEmpty) 'Playing tomorrow': nextDay,
    if (between.isNotEmpty) 'Between rounds': between,
    if (comingUp.isNotEmpty) 'Coming up': comingUp,
    if (latest.isNotEmpty) 'Latest results': latest,
  };
}

/// Match the directory's UTC date fields. An event spanning two months
/// belongs once, under the month it finishes in Past or starts in Upcoming.
/// Upcoming leads with starred events (soonest start first), then admin pins
/// (newest pin first).
Map<String, List<EventCardData>> monthSections(
  EventPeriod period,
  Iterable<EventCardData> cards, {
  DateTime? Function(EventCardData card)? starredAt,
}) {
  final past = period == EventPeriod.past;
  final dated = <DateTime, List<EventCardData>>{};
  final undated = <EventCardData>[];
  final starred = <EventCardData>[];
  final pinned = <EventCardData>[];
  for (final card in cards) {
    if (!past) {
      if (starredAt?.call(card) != null) {
        starred.add(card);
        continue;
      }
      if (card.pinnedAt != null) {
        pinned.add(card);
        continue;
      }
    }
    final day = _dateKey(card, past: past);
    if (day == null) {
      undated.add(card);
    } else {
      (dated[DateTime.utc(day.year, day.month)] ??= []).add(card);
    }
  }
  starred.sort((a, b) {
    final startA = _dateKey(a, past: false);
    final startB = _dateKey(b, past: false);
    if (startA == null && startB != null) return 1;
    if (startA != null && startB == null) return -1;
    if (startA != null && startB != null) {
      final byStart = startA.compareTo(startB);
      if (byStart != 0) return byStart;
    }
    return _compareTitleSlugEdition(a, b);
  });
  pinned.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : _compareTitleSlugEdition(a, b);
  });
  final months = dated.keys.toList()..sort();
  final label = DateFormat.yMMMM('en_US');
  return {
    if (starred.isNotEmpty || pinned.isNotEmpty)
      'Pinned': [...starred, ...pinned],
    for (final month in past ? months.reversed : months)
      label.format(month): orderEventDirectoryCardsByDate(
        dated[month]!,
        past: past,
      ),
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
