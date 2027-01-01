import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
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
/// and broadcasts (`filter=fide&include=broadcasts`), which
/// [EventDirectoryFeeds] puts into the two groups the list draws.
class EventDirectoryReader {
  EventDirectoryReader(this._client, {this.savedBroadcasts});
  final http.Client _client;

  /// The Current events that versions before the directory (40.12.27) left on
  /// the phone: all there is offline until this one has read its first list.
  final Future<List<GroupBroadcast>> Function()? savedBroadcasts;

  /// The last good page of all Current events, so the dock's Events tab
  /// still opens with its list when the website cannot be reached.
  static const _offlineCacheKey = 'events_directory_current_v3';
  static const _oldCacheKey = 'events_directory_all_current_v2';

  /// How old an offline copy may be to stand in while the list loads.
  static const _freshCopy = Duration(hours: 6);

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
    EventDirectorySelection selection, {
    int? page,
  }) async {
    final response = await _client
        .get(
          _endpoint({
            'filter': filter.name,
            'status': selection.period.name,
            'view': 'timeline',
            'page': '${page ?? selection.page}',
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

  /// The first page of every list. Major Events has to answer; without
  /// another list the page still opens, and "Retry" reads that one.
  Future<EventDirectoryFeeds> firstPages(
    EventDirectorySelection selection,
  ) async {
    final pages = <EventDirectoryFilter, List<EventDirectoryPage>>{};
    final failed = <EventDirectoryFilter>{};
    Object? error;
    await Future.wait([
      for (final filter in EventDirectoryFilter.values)
        () async {
          try {
            pages[filter] = [await readFilter(filter, selection)];
          } catch (e) {
            failed.add(filter);
            if (filter == EventDirectoryFilter.all) error = e;
          }
        }(),
    ]);
    if (error != null) {
      final copy =
          offlineCopy(selection, anyAge: true) ??
          await _savedBroadcastFeeds(selection);
      if (copy != null) return copy;
      throw error!;
    }
    final feeds = EventDirectoryFeeds(selection.period, pages, failed: failed);
    if (_cacheable(selection)) {
      // A list that failed keeps what the phone had of it.
      final before = failed.isEmpty
          ? null
          : offlineCopy(selection, anyAge: true);
      final prefs = SharedPreferencesService.instance.prefsOrNull;
      unawaited(prefs?.remove(_oldCacheKey));
      unawaited(
        prefs?.setString(
          _offlineCacheKey,
          jsonEncode({
            'savedAt': DateTime.now().millisecondsSinceEpoch,
            'feeds': EventDirectoryFeeds(selection.period, {
              ...pages,
              for (final filter in failed) filter: ?before?.pages[filter],
            }).toJson(),
          }),
        ),
      );
    }
    return feeds;
  }

  Future<EventDirectoryFeeds?> _savedBroadcastFeeds(
    EventDirectorySelection selection,
  ) async {
    if (!_cacheable(selection)) return null;
    final today = DateTime.now().toUtc();
    final events = [
      for (final event in await savedBroadcasts?.call() ?? const [])
        if (event.dateEnd == null ||
            event.dateEnd!.add(const Duration(days: 1)).isAfter(today))
          event,
    ];
    if (events.isEmpty) return null;
    return EventDirectoryFeeds.fromJson(selection.period, {
      // Every broadcast there is, as in this list of the directory.
      EventDirectoryFilter.fide.name: [
        for (final event in events)
          {
            'slug': event.id,
            'title': event.name,
            'state': 'current',
            'start': event.dateStart?.toIso8601String(),
            'end': event.dateEnd?.toIso8601String(),
            'location': event.location,
            'groupIds': [event.id],
            'maxAvgElo': event.maxAvgElo,
            'pinnedAt': event.pinnedAt?.toIso8601String(),
          },
      ],
    });
  }

  /// The next pages of [filters], read together.
  Future<EventDirectoryFeeds> readOn(
    EventDirectoryFeeds feeds,
    List<EventDirectoryFilter> filters,
    EventDirectorySelection selection,
  ) async {
    final more = await Future.wait([
      for (final filter in filters)
        readFilter(filter, selection, page: feeds.nextPage(filter)),
    ]);
    return feeds.plus({
      for (final (index, filter) in filters.indexed) filter: more[index],
    });
  }

  /// The last good Current list kept on the phone, or null.
  EventDirectoryFeeds? offlineCopy(
    EventDirectorySelection selection, {
    bool anyAge = false,
  }) {
    if (!_cacheable(selection)) return null;
    final saved = SharedPreferencesService.instance.prefsOrNull?.getString(
      _offlineCacheKey,
    );
    if (saved == null) return null;
    try {
      final json = jsonDecode(saved) as Map<String, dynamic>;
      final age = DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(json['savedAt'] as int),
      );
      if (!anyAge && (age.isNegative || age > _freshCopy)) return null;
      return EventDirectoryFeeds.fromJson(
        selection.period,
        json['feeds'] as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }
}

final eventDirectoryReaderProvider = Provider<EventDirectoryReader>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return EventDirectoryReader(
    client,
    savedBroadcasts: ref
        .read(groupBroadcastLocalStorage(GroupEventCategory.current))
        .getGroupBroadcasts,
  );
});

final eventDirectoryPageProvider = FutureProvider.autoDispose
    .family<EventDirectoryFeeds, EventDirectorySelection>((
      ref,
      selection,
    ) async {
      // The incoming page of a swipe should still be available when its
      // preview becomes the active list. Keep recently visited lists briefly.
      final link = ref.keepAlive();
      Timer? expiry;
      ref.onCancel(
        () => expiry = Timer(const Duration(minutes: 2), link.close),
      );
      ref.onResume(() => expiry?.cancel());
      ref.onDispose(() => expiry?.cancel());
      try {
        return await ref
            .watch(eventDirectoryReaderProvider)
            .firstPages(selection);
      } catch (_) {
        // Not kept: coming back to the list asks again.
        link.close();
        rethrow;
      }
    });

/// The month picked on Past and Upcoming, kept per list so swiping through
/// the periods restores each one's own month.
final eventsDirectoryMonthsProvider = StateProvider<Map<EventPeriod, String?>>(
  (_) => const {},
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
