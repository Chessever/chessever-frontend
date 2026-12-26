import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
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

  // Sentry CHESSEVER-2E6: the popup closed through the card that asked, so
  // its buttons did nothing once the list had dropped that card.
  testWidgets('the alerts question answers after its card has left the list, '
      'and never closes the page behind it', (tester) async {
    final listed = ValueNotifier(true);
    addTearDown(listed.dispose);
    bool? answer;
    late BuildContext card;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('first page')),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) {
          ResponsiveHelper.init(context);
          return ValueListenableBuilder(
            valueListenable: listed,
            builder: (_, shown, _) => Column(
              children: [
                const Text('events'),
                if (shown)
                  Builder(
                    builder: (context) {
                      card = context;
                      return const Text('card');
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    askStarNotifications(
      card,
      subject: StarNotificationSubject.event,
    ).then((wanted) => answer = wanted);
    await tester.pumpAndSettle();
    listed.value = false;
    await tester.pumpAndSettle();
    expect(find.text('card'), findsNothing);

    // Twice before the next frame, as an impatient reader does.
    await tester.tap(find.text('Notify me'));
    await tester.tap(find.text('Notify me'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(answer, isTrue);
    expect(find.text('Notify me'), findsNothing);
    expect(find.text('events'), findsOneWidget);
  });
}
