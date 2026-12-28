import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart'
    show GroupEventCategory;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// The website's public Events directory, read exactly as the desktop app
/// reads it (`/api/events/directory?view=timeline`).
///
/// The page always shows every event: Major Events (`filter=all`),
/// Chess.com (`filter=chesscom`) and everything else from the FIDE calendar
/// and broadcasts (`filter=fide&include=broadcasts`), merged into the three
/// groups the list draws.
class EventDirectoryReader {
  EventDirectoryReader(this._client);
  final http.Client _client;

  /// The last good page of all Current events, so the dock's Events tab
  /// still opens with its list when the website cannot be reached.
  static const _offlineCacheKey = 'events_directory_all_current_v2';

  Uri _endpoint(Map<String, String> query) =>
      Uri.https('chessever.com', '/api/events/directory', query);

  static bool _cacheable(EventDirectorySelection selection) =>
      selection.period == EventPeriod.current &&
      selection.query.isEmpty &&
      selection.date == null &&
      selection.month == null &&
      selection.page == 0;

  Future<EventDirectoryPage> readFilter(
    EventDirectoryFilter filter,
    EventDirectorySelection selection,
  ) async {
    final response = await _client
        .get(
          _endpoint({
            'filter': filter.name,
            'status': selection.period.name,
            'view': 'timeline',
            'page': '${selection.page}',
            if (filter == EventDirectoryFilter.fide) 'include': 'broadcasts',
            if (selection.query.isNotEmpty) 'q': selection.query,
            if (selection.date case final date?) 'date': date,
            if (selection.month case final month?) 'month': month,
          }),
        )
        .timeout(const Duration(seconds: 18));
    if (response.statusCode != 200) {
      throw StateError('Events request failed');
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return EventDirectoryPage.forPeriod(data, selection.period);
  }

  Future<EventDirectoryMergedPage> directoryAll(
    EventDirectorySelection selection,
  ) async {
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    try {
      final pages = await Future.wait([
        readFilter(EventDirectoryFilter.all, selection),
        readFilter(EventDirectoryFilter.fide, selection),
        readFilter(EventDirectoryFilter.chesscom, selection),
      ]);
      List<EventCardData> cards(EventDirectoryPage page) => [
        for (final group in page.groups.values) ...group,
      ];
      final seen = <(String, String?)>{};
      final major = <EventCardData>[];
      for (final card in cards(pages[0])) {
        if (seen.add((card.slug, card.edition))) major.add(card);
      }
      final chesscom = <EventCardData>[];
      for (final card in cards(pages[2])) {
        if (seen.add((card.slug, card.edition))) chesscom.add(card);
      }
      final other = <EventCardData>[];
      for (final card in cards(pages[1])) {
        if (seen.add((card.slug, card.edition))) other.add(card);
      }
      int? next;
      for (final page in pages) {
        final pageNext = page.nextPage;
        if (pageNext != null && (next == null || pageNext > next)) {
          next = pageNext;
        }
      }
      DateTime? completeUntil;
      if (selection.period == EventPeriod.past ||
          selection.period == EventPeriod.upcoming) {
        final past = selection.period == EventPeriod.past;
        DateTime? lastDay(List<EventCardData> feed) {
          for (final card in feed.reversed) {
            if (card.pinnedAt != null) continue;
            final raw = past
                ? (card.end ?? card.start ?? card.startsAt)
                : (card.start ?? card.startsAt ?? card.end);
            final day = eventDirectoryCalendarDay(raw);
            if (day != null) return DateTime(day.year, day.month, day.day);
          }
          return null;
        }

        final feeds = <(List<EventCardData>, int?)>[
          (major, pages[0].nextPage),
          (chesscom, pages[2].nextPage),
          (other, pages[1].nextPage),
        ];
        for (final (cards, pageNext) in feeds) {
          if (pageNext == null) continue;
          final day = lastDay(cards);
          if (day == null) continue;
          if (completeUntil == null ||
              (past
                  ? day.isAfter(completeUntil)
                  : day.isBefore(completeUntil))) {
            completeUntil = day;
          }
        }
      }
      final merged = EventDirectoryMergedPage(
        major: major,
        chesscom: chesscom,
        other: other,
        nextPage: next,
        completeUntil: completeUntil,
      );
      if (_cacheable(selection)) {
        unawaited(
          prefs?.setString(_offlineCacheKey, jsonEncode(merged.toJson())),
        );
      }
      return merged;
    } catch (_) {
      if (_cacheable(selection)) {
        final cached = prefs?.getString(_offlineCacheKey);
        if (cached != null) {
          try {
            return EventDirectoryMergedPage.fromJson(
              jsonDecode(cached) as Map<String, dynamic>,
            );
          } catch (_) {
            // Fall through to the original error.
          }
        }
      }
      rethrow;
    }
  }
}

final eventDirectoryReaderProvider = Provider<EventDirectoryReader>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return EventDirectoryReader(client);
});

final eventDirectoryPageProvider = FutureProvider.autoDispose
    .family<EventDirectoryMergedPage, EventDirectorySelection>((
      ref,
      selection,
    ) {
      // The incoming page of a swipe should still be available when its
      // preview becomes the active list. Keep recently visited lists briefly.
      final link = ref.keepAlive();
      Timer? expiry;
      ref.onCancel(
        () => expiry = Timer(const Duration(minutes: 2), link.close),
      );
      ref.onResume(() => expiry?.cancel());
      ref.onDispose(() => expiry?.cancel());
      return ref.watch(eventDirectoryReaderProvider).directoryAll(selection);
    });

/// The month picked on Past and Upcoming, kept per list so swiping through
/// the periods restores each one's own month.
final eventsDirectoryMonthsProvider = StateProvider<Map<EventPeriod, String?>>(
  (_) => const {},
);

/// How the Events page draws its events: the list, or one endless
/// horizontal calendar.
enum EventsView { list, calendar }

/// Whether Current shows live events first and orders each section by
/// activity (Live now, Playing later today, Playing tomorrow, Between
/// rounds). Current opens with it on, as on desktop.
final eventsDirectoryLiveFirstProvider = StateProvider<bool>((_) => true);

/// The view each copy of the page is on: the dock's (`true`) and the one
/// pushed over it (`false`), which can be open at once.
final eventsDirectoryViewProvider = StateProvider.family<EventsView, bool>(
  (_, root) => EventsView.list,
);

/// Maps the dock's Events segment (which deep links and the start-screen
/// preference still use) to the directory period.
EventPeriod eventPeriodForCategory(GroupEventCategory category) =>
    switch (category) {
      GroupEventCategory.past => EventPeriod.past,
      GroupEventCategory.upcoming => EventPeriod.upcoming,
      GroupEventCategory.current ||
      GroupEventCategory.search => EventPeriod.current,
    };

GroupEventCategory categoryForEventPeriod(EventPeriod period) =>
    switch (period) {
      EventPeriod.past => GroupEventCategory.past,
      EventPeriod.current => GroupEventCategory.current,
      EventPeriod.upcoming => GroupEventCategory.upcoming,
    };

EventDirectorySelection eventDirectorySelection({
  required EventPeriod period,
  required Map<EventPeriod, String?> months,
  required String query,
  int page = 0,
}) => (
  period: period,
  query: query.trim(),
  date: null,
  month: period == EventPeriod.current ? null : months[period],
  page: page,
);
