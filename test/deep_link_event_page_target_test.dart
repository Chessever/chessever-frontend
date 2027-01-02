// The website's event page URLs (chessever_frontend_desktop 23.8.2) read as
// the phone opens them: /events/<slug>[/<section>]?tour=<tourId>&round=<id>,
// and the older /event/... and ?tab= forms. Routing and the web fallback
// are covered in deep_link_routing_regressions_test.dart.

import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:flutter_test/flutter_test.dart';

EventPageLinkTarget? _read(String link) => eventPageLinkTarget(Uri.parse(link));

void main() {
  group('eventPageLinkTarget', () {
    test('the canonical form with section, tour and round', () {
      expect(
        _read(
          'https://chessever.com/events/tata-steel-masters/games'
          '?tour=QXavbhIZ&round=R0000001',
        ),
        (
          slug: 'tata-steel-masters',
          tourSlug: 'tata-steel-masters',
          tourId: 'QXavbhIZ',
          roundId: 'R0000001',
          mode: TournamentDetailScreenMode.games,
        ),
      );
    });

    test('a bare event page names no tab', () {
      expect(_read('https://chessever.com/events/world-championship'), (
        slug: 'world-championship',
        tourSlug: 'world-championship',
        tourId: null,
        roundId: null,
        mode: null,
      ));
      expect(
        _read('https://chessever.com/events/world-championship/'),
        isNotNull,
      );
    });

    test('every web section opens its tab, or the closest one', () {
      const expected = {
        'about': TournamentDetailScreenMode.about,
        'home': TournamentDetailScreenMode.about,
        'games': TournamentDetailScreenMode.games,
        // The web's Players section is the standings table.
        'players': TournamentDetailScreenMode.standings,
        'results': TournamentDetailScreenMode.standings,
        // No Schedule tab: the rounds and their times are on Games.
        'schedule': TournamentDetailScreenMode.games,
        // No event News tab: About is the event's own page.
        'news': TournamentDetailScreenMode.about,
      };
      for (final entry in expected.entries) {
        expect(
          _read('https://chessever.com/events/cup/${entry.key}')?.mode,
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('the legacy /event/... form reads as /events/...', () {
      expect(
        _read('https://www.chessever.com/event/cup/players?tour=abcdefgh'),
        _read('https://chessever.com/events/cup/players?tour=abcdefgh'),
      );
      expect(
        _read('https://chessever.com/event/cup?tab=home')?.mode,
        TournamentDetailScreenMode.about,
      );
    });

    test('a ~qualifier that is a tour id is the tour; ?tour= wins', () {
      expect(_read('https://chessever.com/events/cup~QXavbhIZ'), (
        slug: 'cup~QXavbhIZ',
        tourSlug: 'cup',
        tourId: 'QXavbhIZ',
        roundId: null,
        mode: null,
      ));
      expect(
        _read(
          'https://chessever.com/events/cup~QXavbhIZ?tour=abcdefgh',
        )?.tourId,
        'abcdefgh',
      );
      // A hub qualifier is no tour id.
      expect(_read('https://chessever.com/events/cup~hub-2')?.tourId, isNull);
      expect(_read('https://chessever.com/events/cup~hub-2')?.tourSlug, 'cup');
    });

    test('ids that are no ids are dropped', () {
      final target = _read(
        'https://chessever.com/events/cup/games?tour=a%20b&round=latest',
      );
      expect(target?.tourId, isNull);
      expect(target?.roundId, isNull);
      expect(
        _read('https://chessever.com/events/cup/games?round=%3Cx%3E')?.roundId,
        isNull,
      );
    });

    test('the app scheme form reads the same', () {
      expect(
        _read('com.chessever.app://events/cup/results?tour=abcdefgh'),
        _read('https://chessever.com/events/cup/results?tour=abcdefgh'),
      );
    });

    test('pages the app has no screen for, and bad slugs, are null', () {
      for (final link in [
        'https://chessever.com/events/chesscom',
        'https://chessever.com/events/chesscom/players/hikaru-nakamura',
        'https://chessever.com/events/chesscom/editions/titled-tuesday-2026',
        'https://chessever.com/events/calendar~fide-12345/about',
        'https://chessever.com/events/cup/earnings',
        'https://chessever.com/events/cup/games/extra',
        'https://chessever.com/events/%0Abad',
        'https://chessever.com/events/a%2Fb',
        'https://chessever.com/events/${'x' * 201}',
        // Other hosts and paths.
        'https://lichess.org/events/cup',
        'https://chessever.com/broadcast/cup/QXavbhIZ',
        'https://chessever.com/eventsx/cup',
      ]) {
        expect(_read(link), isNull, reason: link);
      }
    });
  });
}
