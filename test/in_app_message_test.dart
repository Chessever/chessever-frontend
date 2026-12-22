import 'package:chessever2/services/in_app_messaging/message.dart';
import 'package:flutter_test/flutter_test.dart';

InAppMessage event(String id) => InAppMessage.fromJson({
  'id': id,
  'publication': 'publication-$id',
  'kind': 'event',
  'frequency': 'publication',
  'startsAt': '2026-12-03T14:00:00Z',
  'endsAt': '2026-12-03T19:00:00Z',
  'content': {
    'trigger': {
      'name': 'Player Favorite Toggled',
      'properties': [
        {'key': 'is_favorited', 'value': true},
        {'key': 'total', 'value': 2},
        {'key': 'optional', 'value': null},
      ],
    },
  },
});

void main() {
  test('schedule includes its start and excludes its end', () {
    final message = event('one');
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 13, 59)), isFalse);
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 14)), isTrue);
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 19)), isFalse);
  });

  test(
    'requires exact event and typed properties, and observes priority order',
    () {
      final first = event('first');
      final next = event('next');
      const name = 'Player Favorite Toggled';
      final now = DateTime.utc(2026, 12, 3, 15);
      final properties = {'is_favorited': true, 'total': 2, 'optional': null};
      expect(first.matches(name, {...properties, 'total': '2'}), isFalse);
      expect(first.matches(name, {'is_favorited': true, 'total': 2}), isFalse);
      expect(first.matches(name.toLowerCase(), properties), isFalse);
      expect(
        selectInAppMessage(
          [first, next],
          InAppMessageKind.event,
          now,
          (message) => message.matches(name, properties),
        ),
        same(first),
      );
      expect(
        selectInAppMessage(
          [first, next],
          InAppMessageKind.event,
          now,
          (message) => message != first && message.matches(name, properties),
        ),
        same(next),
      );
    },
  );
}
