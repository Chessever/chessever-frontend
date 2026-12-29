import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A star on a collection's author or a smart event: its alerts go by
/// `starAlertsOptIn` alone. A collection has its own bell where it is shown.
bool isBellOnlyStar(FavoriteEvent star) =>
    star.eventId.startsWith('collection_author:') ||
    star.eventId.startsWith('smart_event:');

/// A star on a real event.
bool isEventStar(FavoriteEvent star) =>
    !isNonEventFavoriteId(star.eventId) &&
    !const {'collection', 'smart_event'}.contains(star.metadata['kind']) &&
    star.metadata['type'] != 'smart_event';

const _months = {
  'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6, //
  'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
};

/// First and last day from the dates kept with a star: "Jan 15 - 31, 2027",
/// "Nov 22 - 12 Dec, 2026", "Dec 28, 2026 - Jan 5, 2027" or "Dec 5, 2026".
/// Null when they say nothing else.
({DateTime start, DateTime end})? starredEventDays(String? dates) {
  if (dates?.split(' - ') case [final from, final to] when from.contains(',')) {
    final first = starredEventDays(from);
    final last = starredEventDays(to);
    if (first == null || last == null) return null;
    return (start: first.start, end: last.end);
  }
  final m = RegExp(
    r'^([A-Z][a-z]{2}) (\d{1,2})(?: - (\d{1,2})(?: ([A-Z][a-z]{2}))?)?, (\d{4})$',
  ).firstMatch(dates?.trim() ?? '');
  final from = _months[m?[1]];
  final to = m?[4] == null ? from : _months[m![4]];
  if (m == null || from == null || to == null) return null;
  final year = int.parse(m[5]!);
  final first = int.parse(m[2]!);
  return (
    start: DateTime.utc(to < from ? year - 1 : year, from, first),
    end: DateTime.utc(year, to, int.parse(m[3] ?? m[2]!)),
  );
}

/// The stars that can still send something, soonest first. [days] are those of
/// the broadcasts; a star from the calendar has none yet and goes by the dates
/// kept with it. Without any date it stays, last: it can still ring.
List<String> upcomingStars(
  Map<String, String?> stars,
  Map<String, ({DateTime? start, DateTime? end})> days,
  DateTime now,
) {
  final yesterday = now.toUtc().subtract(const Duration(days: 1));
  final starts = <String, DateTime>{};
  for (final MapEntry(key: id, value: dates) in stars.entries) {
    final kept = starredEventDays(dates);
    final known = days[id];
    final end = known != null ? known.end : kept?.end;
    if (end != null && end.isBefore(yesterday)) continue;
    starts[id] = known?.start ?? kept?.start ?? DateTime.utc(9999);
  }
  return starts.keys.toList()..sort((a, b) => starts[a]!.compareTo(starts[b]!));
}

/// Ids of starred events, soonest first, and those of them that are muted.
typedef StarredEventOrder = ({List<String> ids, Set<String> muted});

/// The starred events that can still send something. A star whose event is
/// over stays a star; it only leaves this list. Without a connection every
/// star is shown. It holds ids alone, so changing what an event sends never
/// waits for this lookup.
final starredEventOrderProvider = FutureProvider.autoDispose<StarredEventOrder>(
  (ref) async {
    final joined = await ref.watch(
      favoriteEventsProvider.selectAsync(
        (stars) => [
          for (final star in stars)
            if (isEventStar(star))
              '${star.eventId}\t${star.metadata['dates'] ?? ''}',
        ].join('\n'),
      ),
    );
    if (joined.isEmpty) return (ids: const <String>[], muted: const <String>{});
    final stars = {
      for (final line in joined.split('\n'))
        line.split('\t').first: line.split('\t').last,
    };
    final ids = stars.keys.toList();
    final client = Supabase.instance.client;
    try {
      final (events, mutes) = await (
        client
            .from('group_broadcasts')
            .select('id,date_start,date_end')
            .inFilter('id', ids),
        client
            .from('user_muted_events')
            .select('group_broadcast_id')
            .eq('user_id', client.auth.currentUser?.id ?? '')
            .inFilter('group_broadcast_id', ids),
      ).wait;
      DateTime? day(Object? value) => DateTime.tryParse('${value ?? ''}');
      return (
        ids: upcomingStars(stars, {
          for (final event in events)
            event['id'] as String: (
              start: day(event['date_start']),
              end: day(event['date_end']),
            ),
        }, DateTime.now()),
        muted: {for (final mute in mutes) mute['group_broadcast_id'] as String},
      );
    } catch (error) {
      debugPrint('[StarredEvents] Dates unavailable: $error');
      return (ids: ids, muted: const <String>{});
    }
  },
);
