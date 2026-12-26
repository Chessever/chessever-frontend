import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

final _stamp = DateTime.utc(2026, 10, 12);

const _collection = Collection(
  id: 'c1',
  slug: 'candidates-2026',
  kind: CollectionKind.event,
  title: 'Candidates 2026',
  gameCount: 56,
);

FavoriteEvent _row(
  String eventId, {
  Map<String, dynamic> metadata = const {},
}) => FavoriteEvent(
  id: eventId,
  userId: 'user',
  eventId: eventId,
  eventName: _collection.title,
  metadata: metadata,
  createdAt: _stamp,
  updatedAt: _stamp,
);

void main() {
  final captured = <TelemetryEvent>[];
  setUp(() {
    captured.clear();
    Telemetry.debugReset();
    Telemetry.debugSink = captured.add;
  });
  tearDown(Telemetry.debugReset);

  test('a collection star notifies unless its owner said no; a smart event '
      'star until it is unstarred (Trello #1225)', () {
    // Starred before the question, on the desktop app or an older build.
    expect(
      starNotificationsEnabled(_row('collection:candidates-2026')),
      isTrue,
    );
    expect(
      starNotificationsEnabled(
        _row('legacy-id', metadata: {'kind': 'collection', 'slug': 'x'}),
      ),
      isTrue,
    );
    expect(
      starNotificationsEnabled(
        _row(
          'collection:candidates-2026',
          metadata: {kStarNotificationsKey: false},
        ),
      ),
      isFalse,
    );
    // A smart event star is the subscription itself: only unstarring stops it.
    expect(
      starNotificationsEnabled(
        _row(
          'smart_event:v2:minElo=2700',
          metadata: {kStarNotificationsKey: false},
        ),
      ),
      isTrue,
    );
  });
}
