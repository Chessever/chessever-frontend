import 'package:chessever2/services/favorite_player_news_destination.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  test(
    'tap destination validates article identity and ignores competing player/event route',
    () {
      final route = favoritePlayerNewsDestination({
        'type': 'favorite_player_news',
        'news_id': '42',
        'route': '/app/events',
        'url': 'https://attacker.example',
      });
      expect(route?.id, '42');
      expect(route?.uri.path, '/app/news/42');
      for (final value in [
        null,
        '',
        '0',
        '01',
        '-1',
        '1e2',
        '42/other',
        1.5,
        {},
        '9007199254740992',
      ]) {
        expect(
          favoritePlayerNewsDestination({
            'type': 'favorite_player_news',
            'news_id': value,
            'route': '/app/news/42',
          }),
          isNull,
        );
      }
    },
  );
  test('partner notification uses exact publisher and article identity', () {
    final route = favoritePlayerNewsDestination({
      'type': 'favorite_player_news',
      'news_id': '42',
      'news_source': 'rookreview',
      'route': '/app/news/42',
    });
    expect(route?.id, '42');
    expect(route?.section, 'rookreview');
    expect(route?.uri.path, '/app/news/partners/rookreview/42');
    for (final source in [null, '', 'unknown', 42, {}]) {
      expect(
        favoritePlayerNewsDestination({
          'type': 'favorite_player_news',
          'news_id': '42',
          'news_source': source,
        }),
        isNull,
      );
    }
  });
}
