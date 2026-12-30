import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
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

  // Read once: a long list is sorted and grouped by these again and again.
  late final DateTime? startDay = eventDirectoryCalendarDay(start ?? startsAt);
  late final DateTime? endDay = eventDirectoryCalendarDay(end);
  late final DateTime? nextRound = DateTime.tryParse(nextRoundAt ?? '');
  late final String sortTitle = title.trim().toLowerCase();

  /// Which event it is, whatever feed it came in.
  (String, String?) get address => (slug, edition);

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

  /// Whether the round planned for [next] has not begun yet but still may: up
  /// to [lateRoundGrace] after its planned time, as on the website.
  bool isLateAt(DateTime next, DateTime now) =>
      state == 'current' &&
      !nextRoundDateOnly &&
      !next.isAfter(now) &&
      now.difference(next) <= lateRoundGrace;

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
    final startDate = startDay;
    final endDate = endDay;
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

/// What has been read of the website's three lists: Major Events (`all`),
/// Chess.com, and `fide`, which here is every broadcast and the whole
/// calendar. Each pages on its own.
class EventDirectoryFeeds {
  EventDirectoryFeeds(this.period, this.pages, {this.failed = const {}});

  final EventPeriod period;
  final Map<EventDirectoryFilter, List<EventDirectoryPage>> pages;

  /// Lists whose first page could not be read. The rest still shows.
  final Set<EventDirectoryFilter> failed;

  EventDirectoryFeeds plus(
    Map<EventDirectoryFilter, EventDirectoryPage> more,
  ) => EventDirectoryFeeds(period, {
    for (final filter in EventDirectoryFilter.values)
      filter: [...?pages[filter], ?more[filter]],
  }, failed: failed.difference(more.keys.toSet()));

  int? nextPage(EventDirectoryFilter filter) =>
      failed.contains(filter) ? 0 : pages[filter]?.lastOrNull?.nextPage;

  Iterable<EventCardData> cardsOf(EventDirectoryFilter filter) sync* {
    for (final page in pages[filter] ?? const <EventDirectoryPage>[]) {
      for (final cards in page.groups.values) {
        yield* cards;
      }
    }
  }

  /// Every event once, under Major or Other.
  late final Map<EventDirectoryGroup, List<EventCardData>> groups =
      eventDirectoryGroups(
        major: cardsOf(EventDirectoryFilter.all),
        chesscom: cardsOf(EventDirectoryFilter.chesscom),
        other: cardsOf(EventDirectoryFilter.fide),
      );

  /// The lists that must have reached a day before [group] can show it: an
  /// event of the full calendar is Other only once Major Events has got as
  /// far without it.
  static List<EventDirectoryFilter> _sources(EventDirectoryGroup group) =>
      switch (group) {
        EventDirectoryGroup.major => const [
          EventDirectoryFilter.all,
          EventDirectoryFilter.chesscom,
        ],
        EventDirectoryGroup.other => EventDirectoryFilter.values,
      };

  bool hasMore(EventDirectoryGroup group) => switch (group) {
    EventDirectoryGroup.major => nextPage(EventDirectoryFilter.all) != null,
    EventDirectoryGroup.other => EventDirectoryFilter.values.any(
      (filter) => nextPage(filter) != null,
    ),
  };

  /// The last day a list with more to come has sent.
  DateTime? _reached(EventDirectoryFilter filter) {
    if (period == EventPeriod.current ||
        failed.contains(filter) ||
        nextPage(filter) == null) {
      return null;
    }
    final past = period == EventPeriod.past;
    for (final page in pages[filter]!.reversed) {
      for (final cards in page.groups.values.toList().reversed) {
        for (final card in cards.reversed) {
          if (card.pinnedAt != null) continue;
          final day = _dateKey(card, past: past);
          if (day != null) return _dayOnly(day);
        }
      }
    }
    return null;
  }

  /// The day up to which [group] is known to be whole; null when all of it is
  /// here. Cards past it wait, so none lands above what is already shown.
  DateTime? completeUntil(EventDirectoryGroup group) {
    if (!hasMore(group)) return null;
    DateTime? until;
    for (final filter in _sources(group)) {
      final day = _reached(filter);
      if (day == null) continue;
      if (until == null ||
          (period == EventPeriod.past
              ? day.isAfter(until)
              : day.isBefore(until))) {
        until = day;
      }
    }
    return until;
  }

  /// The lists to read on for more of [group]: only those holding it back.
  List<EventDirectoryFilter> toReadFor(EventDirectoryGroup group) {
    if (!hasMore(group)) return const [];
    final open = [
      for (final filter in _sources(group))
        if (nextPage(filter) != null) filter,
    ];
    final until = completeUntil(group);
    final behind = [
      for (final filter in open)
        if (failed.contains(filter) || _reached(filter) == until) filter,
    ];
    return behind.isEmpty ? open : behind;
  }

  /// For the offline copy of the first pages.
  Map<String, dynamic> toJson() => {
    for (final filter in EventDirectoryFilter.values)
      filter.name: [for (final card in cardsOf(filter)) card.raw],
  };

  /// An offline copy: what was live then may be over, so nothing in it says
  /// it is.
  factory EventDirectoryFeeds.fromJson(
    EventPeriod period,
    Map<String, dynamic> json,
  ) => EventDirectoryFeeds(period, {
    for (final filter in EventDirectoryFilter.values)
      filter: [
        EventDirectoryPage({
          'groups': [
            {
              'title': '',
              'cards': [
                for (final card in _objects(json[filter.name]))
                  {...card, if (card['state'] == 'live') 'state': 'current'},
              ],
            },
          ],
        }),
      ],
  });
}

/// Reads the calendar date part of an event timestamp, so a UTC instant
/// never shifts an event's day in the Americas.
DateTime? eventDirectoryCalendarDay(String? raw) =>
    raw == null ? null : DateTime.tryParse(raw.split('T').first);

DateTime _dayOnly(DateTime day) => DateTime(day.year, day.month, day.day);

int _compareTitleSlugEdition(EventCardData a, EventCardData b) {
  final byTitle = a.sortTitle.compareTo(b.sortTitle);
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

/// The directory's date key for Past (finish) or Upcoming (start).
DateTime? _dateKey(EventCardData card, {required bool past}) =>
    past ? card.endDay ?? card.startDay : card.startDay ?? card.endDay;

/// Inside a month: Past newest finish first, Upcoming soonest start first.
/// On one day the strongest event leads, then title.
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
    final byRating = _compareRating(a, b);
    if (byRating != 0) return byRating;
    return _compareTitleSlugEdition(a, b);
  });
  return ordered;
}

/// Cards past [completeUntil] wait for the next page so a later page never
/// lands above what is already shown. That day itself is still incomplete and
/// waits too, unless nothing else would show. Starred events and admin pins,
/// which lead Upcoming, always show.
List<EventCardData> shownDirectoryCards(
  EventPeriod period,
  Iterable<EventCardData> cards,
  DateTime? completeUntil, {
  DateTime? Function(EventCardData card)? starredAt,
}) {
  if (completeUntil == null || period == EventPeriod.current) return [...cards];
  final past = period == EventPeriod.past;
  final until = _dayOnly(completeUntil);
  bool leads(EventCardData card) =>
      !past && (card.pinnedAt != null || starredAt?.call(card) != null);
  // How far a card is from the limit: below 0 is on the finished side.
  int? side(EventCardData card) {
    final day = _dateKey(card, past: past);
    if (day == null) return null;
    final order = _dayOnly(day).compareTo(until);
    return past ? -order : order;
  }

  final limit = cards.any((card) => !leads(card) && (side(card) ?? 0) < 0)
      ? -1
      : 0;
  return [
    for (final card in cards)
      if (leads(card) || (side(card) ?? 1) <= limit) card,
  ];
}

/// When each card was starred ([favoriteEventStars]), by every group id it
/// holds and its calendar alias.
DateTime? Function(EventCardData card) eventDirectoryStarredAt(
  Iterable<FavoriteEvent> favorites,
) {
  final starredAt = favoriteEventStars(favorites);
  return (card) => starredAt([
    ...card.groupIds,
    calendarEventFavoriteIdFromName(card.title),
  ], card.title);
}

/// Current in the app's order: what the reader starred, then admin pins, both
/// in `Pinned`; then the live events, then the others by their next round. An
/// event with a player they follow has no place of its own here: Today leads
/// with those. The server clock is UTC:
/// regrouped after combining pages, using the device's calendar boundaries
/// (including 23- and 25-hour days).
///
/// Cards that are not on now are left out: the Chess.com feed adds its next
/// and latest events when it is quiet, and those are in Upcoming and Past.
Map<String, List<EventCardData>> currentEventGroups(
  Iterable<EventCardData> cards,
  DateTime now, {
  Set<String> liveEventIds = const {},
  DateTime? Function(EventCardData card)? starredAt,
}) {
  final local = now.toLocal();
  final tomorrow = DateTime(local.year, local.month, local.day + 1);
  final afterTomorrow = DateTime(local.year, local.month, local.day + 2);
  final stars = <EventCardData, DateTime>{};
  final pinned = <EventCardData>[];
  final live = <EventCardData>[];
  final today = <EventCardData>[];
  final nextDay = <EventCardData>[];
  final between = <EventCardData>[];
  bool isLive(EventCardData card) => card.isLiveAmong(liveEventIds);

  for (final card in cards) {
    if (!isLive(card) && (card.state == 'upcoming' || card.state == 'past')) {
      continue;
    }
    final star = starredAt?.call(card);
    if (star != null) {
      stars[card] = star;
    } else if (card.pinnedAt != null) {
      pinned.add(card);
    } else if (isLive(card)) {
      live.add(card);
    } else {
      final next = card.nextRound;
      if (next != null && card.isLateAt(next, now)) {
        today.add(card);
      } else if (next != null &&
          next.isAfter(now) &&
          next.isBefore(afterTomorrow)) {
        (next.isBefore(tomorrow) ? today : nextDay).add(card);
      } else {
        between.add(card);
      }
    }
  }

  int liveFirst(EventCardData a, EventCardData b) =>
      (isLive(a) ? 0 : 1) - (isLive(b) ? 0 : 1);
  int byRating(EventCardData a, EventCardData b) {
    final rating = _compareRating(a, b);
    return rating != 0 ? rating : _compareTitleSlugEdition(a, b);
  }

  int byNextRound(EventCardData a, EventCardData b) {
    final nextA = a.nextRound;
    final nextB = b.nextRound;
    if (nextA == null && nextB != null) return 1;
    if (nextA != null && nextB == null) return -1;
    final byNext = nextA == null ? 0 : nextA.compareTo(nextB!);
    return byNext != 0 ? byNext : byRating(a, b);
  }

  final starred = stars.keys.toList()
    ..sort((a, b) {
      final byLive = liveFirst(a, b);
      if (byLive != 0) return byLive;
      final byStar = stars[b]!.compareTo(stars[a]!);
      return byStar != 0 ? byStar : _compareTitleSlugEdition(a, b);
    });
  pinned.sort((a, b) {
    final byPin = b.pinnedAt!.compareTo(a.pinnedAt!);
    return byPin != 0 ? byPin : _compareTitleSlugEdition(a, b);
  });
  live.sort(byRating);
  for (final section in [today, nextDay, between]) {
    section.sort(byNextRound);
  }
  final top = [...starred, ...pinned];
  return {
    if (top.isNotEmpty) 'Pinned': top,
    if (live.isNotEmpty) 'Live now': live,
    if (today.isNotEmpty) 'Playing later today': today,
    if (nextDay.isNotEmpty) 'Playing tomorrow': nextDay,
    if (between.isNotEmpty) 'Between rounds': between,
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

/// The outer layer of the Events lists: each holds its own activity or month
/// sections and folds with everything under it.
enum EventDirectoryGroup {
  major('Major Events'),
  other('Other Events');

  const EventDirectoryGroup(this.label);
  final String label;
}

final _speedChess = RegExp('speed chess championship', caseSensitive: false);
final _women = RegExp(r"\bwomen", caseSensitive: false);

/// An official FIDE event is major even when Chess.com hosts it: the FIDE
/// Freestyle World Championship's qualifiers.
final _fideEvent = RegExp(r'^FIDE\b');

/// Chess.com's own series, as the website's Chess.com list knows them.
final _chesscomSeries = [
  for (final name in [
    'titled tuesday',
    'freestyle friday',
    'bullet brawl',
    r'3.0 thursday',
    r'chess\.com',
  ])
    RegExp(name, caseSensitive: false),
];

int _seriesOf(EventCardData card) =>
    _chesscomSeries.indexWhere((name) => name.hasMatch(card.title));

/// Every event of the three lists once, under Major or Other.
///
/// Major is the website's Major Events without its Chess.com events; of those
/// only the Speed Chess Championship and FIDE's own are major. The other two
/// lists hold Chess.com broadcasts too, sometimes under another address, so
/// they are told by address, by title and by name. Chess.com's own card stays,
/// since it names the winner.
Map<EventDirectoryGroup, List<EventCardData>> eventDirectoryGroups({
  required Iterable<EventCardData> major,
  required Iterable<EventCardData> chesscom,
  required Iterable<EventCardData> other,
}) {
  final byAddress = {for (final card in chesscom) card.address: card};
  final byTitle = <String, List<EventCardData>>{};
  final bySeries = <int, List<EventCardData>>{};
  final speedChess = <EventCardData>[];
  for (final card in byAddress.values) {
    (byTitle[card.sortTitle] ??= []).add(card);
    final series = _seriesOf(card);
    if (series >= 0) (bySeries[series] ??= []).add(card);
    if (_speedChess.hasMatch(card.title)) speedChess.add(card);
  }

  // The clock of Chess.com's dates is American, so a day apart is one event.
  bool sameDays(EventCardData a, EventCardData b) {
    final dayA = a.startDay, dayB = b.startDay;
    return dayA != null &&
        dayB != null &&
        dayA.difference(dayB).inDays.abs() <= 1;
  }

  final groups = {
    for (final group in EventDirectoryGroup.values) group: <EventCardData>[],
  };
  final seen = <(String, String?)>{};
  final majorSpeedChess = <EventCardData>[];

  void add(EventCardData card, {required bool inMajor}) {
    if (!seen.add(card.address)) return;
    if (_speedChess.hasMatch(card.title)) {
      majorSpeedChess.add(card);
      groups[EventDirectoryGroup.major]!.add(card);
      return;
    }
    final own = byAddress[card.address];
    final titled = byTitle[card.sortTitle] ?? const [];
    final series = _seriesOf(card);
    if (own == null && titled.isEmpty && series < 0) {
      groups[inMajor ? EventDirectoryGroup.major : EventDirectoryGroup.other]!
          .add(card);
      return;
    }
    if (_fideEvent.hasMatch(card.title)) {
      groups[EventDirectoryGroup.major]!.add(own ?? card);
      return;
    }
    // Chess.com's list has this very event under its own address.
    if (own == null &&
        [...titled, ...?bySeries[series]].any((twin) => sameDays(twin, card))) {
      return;
    }
    groups[EventDirectoryGroup.other]!.add(own ?? card);
  }

  for (final card in major) {
    add(card, inMajor: true);
  }
  for (final card in other) {
    add(card, inMajor: false);
  }
  for (final card in byAddress.values) {
    // The same season under its own page is already among the major ones.
    if (speedChess.contains(card) &&
        majorSpeedChess.any(
          (known) =>
              _women.hasMatch(known.title) == _women.hasMatch(card.title) &&
              (sameDays(known, card) ||
                  known.groupIds.any(card.groupIds.contains)),
        )) {
      continue;
    }
    if (_fideEvent.hasMatch(card.title) &&
        groups[EventDirectoryGroup.major]!.any(
          (known) => known.sortTitle == card.sortTitle,
        )) {
      continue;
    }
    add(card, inMajor: false);
  }
  return groups;
}
