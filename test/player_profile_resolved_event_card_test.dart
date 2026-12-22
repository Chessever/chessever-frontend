import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/my_space/actions/space_share.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_resolved_event_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'fallback pins use reopenable broadcast or exact archive identities',
    () {
      final card = _event(id: 'player_event_raw', title: 'Archive event');
      const request = PlayerProfileEventCardRequest(
        dataSource: PlayerProfileDataSource.twic,
        tourId: 'raw-event',
        tourName: 'Archive event',
        site: 'Oslo NOR',
        broadcastSlug: 'archive-event',
      );
      final archive = playerProfileFallbackEventSpaceDraft(
        request: request,
        card: card,
        gamebaseKey: 'canonical:archive:2026',
      );
      final identity = virtualEventKeyFromId(archive.targetId)!;
      expect(identity.eventName, request.tourName);
      expect(identity.site, request.site);
      expect(identity.slug, 'canonical:archive:2026');
      expect(isSpaceCalendarEvent(archive), isFalse);
      expect(archive.canAddToMySpace, isTrue);

      final broadcast = playerProfileFallbackEventSpaceDraft(
        request: const PlayerProfileEventCardRequest(
          dataSource: PlayerProfileDataSource.supabase,
          tourId: 'real-broadcast',
          tourName: 'Broadcast event',
        ),
        card: card,
      );
      expect(broadcast.targetId, 'real-broadcast');
      expect(isSpaceCalendarEvent(broadcast), isFalse);
    },
  );
}

GroupEventCardModel _event({
  required String id,
  required String title,
  EventSource source = EventSource.lichessBroadcast,
}) {
  return GroupEventCardModel(
    id: id,
    eventSource: source,
    title: title,
    dates: 'Jul 28, 2026',
    maxAvgElo: 2700,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: 'Blitz',
    startDate: DateTime.utc(2026, 7, 28),
    endDate: DateTime.utc(2026, 7, 28),
  );
}
