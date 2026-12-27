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
class EventDirectoryReader {
  EventDirectoryReader(this._client);
  final http.Client _client;

  /// The last good Major Events > Current page, so the dock's Events tab
  /// still opens with its list when the website cannot be reached.
  static const _offlineCacheKey = 'events_directory_major_current_v1';

  Uri _endpoint(Map<String, String> query) =>
      Uri.https('chessever.com', '/api/events/directory', query);

  static bool _cacheable(EventDirectorySelection selection) =>
      selection.filter == EventDirectoryFilter.all &&
      selection.period == EventPeriod.current &&
      selection.query.isEmpty &&
      selection.date == null &&
      selection.month == null &&
      selection.page == 0;

  Future<EventDirectoryPage> directory(
    EventDirectorySelection selection,
  ) async {
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    try {
      final response = await _client
          .get(
            _endpoint({
              'filter': selection.filter.name,
              'status': selection.period.name,
              'view': 'timeline',
              'page': '${selection.page}',
              if (selection.filter == EventDirectoryFilter.fide)
                'include': 'broadcasts',
              if (selection.query.isNotEmpty) 'q': selection.query,
              if (selection.date case final date?) 'date': date,
              if (selection.month case final month?) 'month': month,
            }),
          )
          .timeout(const Duration(seconds: 18));
      if (response.statusCode != 200) {
        throw StateError('Events request failed');
      }
      final body = utf8.decode(response.bodyBytes);
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (_cacheable(selection)) {
        unawaited(prefs?.setString(_offlineCacheKey, body));
      }
      return EventDirectoryPage.forPeriod(data, selection.period);
    } catch (_) {
      if (_cacheable(selection)) {
        final cached = prefs?.getString(_offlineCacheKey);
        if (cached != null) {
          try {
            final data = jsonDecode(cached) as Map<String, dynamic>;
            return EventDirectoryPage.forPeriod(data, selection.period);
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
    .family<EventDirectoryPage, EventDirectorySelection>((ref, selection) {
      // The incoming page of a swipe should still be available when its
      // preview becomes the active list. Keep recently visited lists briefly.
      final link = ref.keepAlive();
      Timer? expiry;
      ref.onCancel(
        () => expiry = Timer(const Duration(minutes: 2), link.close),
      );
      ref.onResume(() => expiry?.cancel());
      ref.onDispose(() => expiry?.cancel());
      return ref.watch(eventDirectoryReaderProvider).directory(selection);
    });

/// The scope chosen on the Events directory (Major Events by default, as on
/// desktop).
final eventsDirectoryFilterProvider = StateProvider<EventDirectoryFilter>(
  (_) => EventDirectoryFilter.all,
);

/// The month picked on Past and Upcoming, kept per list so swiping through
/// the periods restores each one's own month.
final eventsDirectoryMonthsProvider = StateProvider<Map<EventPeriod, String?>>(
  (_) => const {},
);

/// The directory's search words. Empty when no search is open.
final eventsDirectoryQueryProvider = StateProvider<String>((_) => '');

/// Whether Current groups its events by activity (Live now, Playing later
/// today, Playing tomorrow, Between rounds) and shows live events first.
/// Current opens with it on, as on desktop.
final eventsDirectoryLiveFirstProvider = StateProvider<bool>((_) => true);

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
  required EventDirectoryFilter filter,
  required Map<EventPeriod, String?> months,
  required String query,
  int page = 0,
}) => (
  filter: filter,
  period: period,
  query: query.trim(),
  date: null,
  month: period == EventPeriod.current ? null : months[period],
  page: page,
);
