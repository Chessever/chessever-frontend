import 'package:chessever2/utils/event_location.dart';
import 'package:chessever2/utils/location_service_provider.dart';
import 'package:flutter_test/flutter_test.dart';

// Production Site of GM Caruana's games in "3+0 Thursday | December 10,
// 2026" (tours 8mBGBGO4 / EithQeQE / TOjrtULy): its round segment `04` is
// ISO 3166 numeric 004, and the card showed the Afghan flag.
const _chessComSite =
    'https://www.chess.com/events/2026-3-0-thursday-december-10-first/04/'
    'Caruana_Fabiano-Akkara_Omer';

void main() {
  final service = LocationService();

  group('eventLocationCountryCode', () {
    test('an online event never gets a flag', () {
      for (final location in [
        _chessComSite,
        'https://www.chess.com/events/2026-3-0-thursday-december-10-first/11/'
            'A-B',
        'https://lichess.org/broadcast/some-open/round-4/abcd1234',
        'https://lichess.org/tournament/AbCd1234',
        'www.chess.com/play/arena/4',
        'Chess.com',
        'chess.com INT',
        'lichess.org',
        'Online',
        'INT',
      ]) {
        expect(
          eventLocationCountryCode(service, location),
          isNull,
          reason: location,
        );
      }
    });

    test('a number is never read as an ISO numeric country code', () {
      for (final location in ['04', '4', '004', 'Round 4', '2026', '10/04']) {
        expect(
          eventLocationCountryCode(service, location),
          isNull,
          reason: location,
        );
        expect(service.getValidCountryCode(location), isEmpty);
        expect(service.getValidCountryCodeFromName(location), isEmpty);
      }
    });

    test('a known place still gets its flag', () {
      expect(eventLocationCountryCode(service, 'Oslo, NO'), 'NO');
      expect(eventLocationCountryCode(service, 'Baku, Azerbaijan'), 'AZ');
      expect(eventLocationCountryCode(service, 'GER'), 'DE');
      expect(eventLocationCountryCode(service, 'Saint Louis | USA'), 'US');
      expect(eventLocationCountryCode(service, 'Kabul, Afghanistan'), 'AF');
    });

    test('nothing to read', () {
      expect(eventLocationCountryCode(service, null), isNull);
      expect(eventLocationCountryCode(service, '  '), isNull);
      expect(eventLocationCountryCode(service, 'Somewhere'), isNull);
    });
  });

  group('eventLocationLabel', () {
    test('a site URL reads as its site, never the raw URL', () {
      expect(eventLocationLabel(_chessComSite), 'Chess.com');
      expect(
        eventLocationLabel('https://lichess.org/broadcast/x/round-1/a/b'),
        'Lichess',
      );
      expect(eventLocationLabel('https://example.org/games/1'), 'Online');
      expect(eventLocationLabel('chess.com'), 'Chess.com');
      expect(eventLocationLabel('Online'), 'Online');
    });

    test('a place is kept as written', () {
      expect(eventLocationLabel(' Oslo, NO '), 'Oslo, NO');
      expect(eventLocationLabel('St. Louis, USA'), 'St. Louis, USA');
      expect(eventLocationLabel(null), isNull);
      expect(eventLocationLabel(''), isNull);
    });
  });

  group('chessComEventTourSlug', () {
    test(
      'moves chess.com\'s leading year after the day, as tours.slug has it',
      () {
        expect(
          chessComEventTourSlug(_chessComSite),
          '3-0-thursday-december-10-2026-first',
        );
        expect(
          chessComEventTourSlug(
            'https://www.chess.com/events/2026-3-0-thursday-december-10-third',
          ),
          '3-0-thursday-december-10-2026-third',
        );
      },
    );

    test('not a dated chess.com event', () {
      expect(chessComEventTourSlug(null), isNull);
      expect(chessComEventTourSlug('Chess.com'), isNull);
      expect(
        chessComEventTourSlug('https://www.chess.com/game/live/149012345678'),
        isNull,
      );
      expect(
        chessComEventTourSlug('https://www.chess.com/events/speed-chess-final'),
        isNull,
      );
      expect(
        chessComEventTourSlug('https://lichess.org/broadcast/x/round-1/a/b'),
        isNull,
      );
    });
  });
}
