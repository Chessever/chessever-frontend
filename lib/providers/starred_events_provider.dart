import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A star on a real event. Collections and smart events have their own bell.
bool isEventStar(FavoriteEvent star) =>
    !star.eventId.startsWith('collection:') &&
    !star.eventId.startsWith('smart_event:') &&
    !const {'collection', 'smart_event'}.contains(star.metadata['kind']);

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
            if (isEventStar(star)) star.eventId,
        ].join('\n'),
      ),
    );
    if (joined.isEmpty) return (ids: const <String>[], muted: const <String>{});
    final ids = joined.split('\n');
    final client = Supabase.instance.client;
    try {
      final today = DateTime.now().toUtc().subtract(const Duration(days: 1));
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
      final starts = {
        for (final event in events)
          if (day(event['date_end'])?.isBefore(today) != true)
            event['id'] as String: day(event['date_start']) ?? today,
      };
      return (
        ids: [
          for (final id in ids)
            if (starts.containsKey(id)) id,
        ]..sort((a, b) => starts[a]!.compareTo(starts[b]!)),
        muted: {for (final mute in mutes) mute['group_broadcast_id'] as String},
      );
    } catch (error) {
      debugPrint('[StarredEvents] Dates unavailable: $error');
      return (ids: ids, muted: const <String>{});
    }
  },
);
