import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The rules of an event as written for its page on chessever.com: how many
/// rounds, who goes on, what decides a tie. Null for an event without them.
///
/// Keyed by the event's id, else the section's: a hub can name either.
final eventRulesProvider = FutureProvider.autoDispose
    .family<String?, ({String? event, String tour})>((ref, key) async {
      try {
        return await EventRulesRepository().rulesOf(
          event: key.event,
          tour: key.tour,
        );
      } catch (error) {
        // The page still says what the rounds themselves show.
        debugPrint('Event rules: $error');
        return null;
      }
    });

class EventRulesRepository extends BaseRepository {
  Future<String?> rulesOf({required String? event, required String tour}) =>
      handleApiCall(() async {
        Future<List<Map<String, dynamic>>> read(
          String column,
          String id,
        ) async {
          final rows = await supabase
              .from('event_hubs')
              .select('event_hub_content_blocks(block_type,payload)')
              .eq(column, id)
              .eq('status', 'published')
              .limit(1);
          return rows;
        }

        var rows = event == null || event.isEmpty
            ? const <Map<String, dynamic>>[]
            : await read('group_broadcast_id', event);
        if (rows.isEmpty) rows = await read('tour_id', tour);
        return rows.isEmpty
            ? null
            : eventRulesFrom(rows.first['event_hub_content_blocks']);
      });
}

/// The format, in short and in full, as one text.
@visibleForTesting
String? eventRulesFrom(Object? blocks) {
  if (blocks is! List) return null;
  String said(String type) {
    for (final block in blocks) {
      if (block is Map && block['block_type'] == type) {
        final payload = block['payload'];
        return payload is String ? payload.trim() : '';
      }
    }
    return '';
  }

  final parts = [
    said('formatSummary'),
    said('formatDetail'),
  ].where((text) => text.isNotEmpty);
  return parts.isEmpty ? null : parts.join('\n\n');
}
