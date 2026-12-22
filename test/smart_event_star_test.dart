import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

final _stamp = DateTime.utc(2026, 10, 12);

SmartEventRequest _request({GameEcoFilter? eco}) => SmartEventRequest(
  source: SmartEventSource.forYou,
  tierLabel: 'GM',
  titleSuffix: 'Games',
  minElo: 2500,
  maxElo: 3000,
  caption: 'From your 2500+ filter',
  countSingular: 'event',
  countPlural: 'events',
  events: const [],
  formatsAndStates: const {'standard'},
  eco: eco,
);

FavoriteEvent _starred(SmartEventRequest request) => FavoriteEvent(
  id: 'saved',
  userId: 'user',
  eventId: request.favoriteEventId,
  eventName: request.displayName,
  metadata: request.toFavoriteMetadata(),
  createdAt: _stamp,
  updatedAt: _stamp,
);

void main() {
  test('a legacy Smart Event keeps notifying despite what an old '
      'build saved', () {
    final saved = _starred(_request());
    expect(starNotificationsEnabled(saved), isTrue);
    expect(
      starNotificationsEnabled(
        FavoriteEvent(
          id: saved.id,
          userId: saved.userId,
          eventId: saved.eventId,
          eventName: saved.eventName,
          metadata: {...saved.metadata, kStarNotificationsKey: false},
          createdAt: _stamp,
          updatedAt: _stamp,
        ),
      ),
      isTrue,
    );
  });

  test('a push opens the smart event it names, from the saved row or from '
      'its criteria', () {
    final request = _request(eco: GameEcoFilter.forCode('B9'));
    final saved = _starred(request);
    final data = <String, dynamic>{
      'type': 'smart_event_games',
      'smart_event_id': request.favoriteEventId,
      'smart_event_name': 'Sicilian: Najdorf Games',
      'min_elo': 2500,
      'max_elo': 3000,
      'formats': ['standard'],
      'eco_code': 'B9',
      'label': 'GM',
    };

    final fromRow = smartEventRequestFromPushData(data, favorites: [saved]);
    expect(fromRow?.criteriaKey, request.criteriaKey);

    final fromPush = smartEventRequestFromPushData(data);
    expect(fromPush?.criteriaKey, request.criteriaKey);
    expect(fromPush?.favoriteEventId, request.favoriteEventId);

    expect(
      smartEventRequestFromPushData({'type': 'smart_event_games'}),
      isNull,
    );
  });
}
