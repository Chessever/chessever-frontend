import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// How a source is named on the source switch, its badges, tooltips and
/// screen-reader labels: never a raw file name, path or id.
void main() {
  group('a PGN source is called what its file is called', () {
    const cases = {
      'najdorf_files.pgn': 'najdorf files',
      '/Users/kai/Downloads/carlsen_2024.pgn': 'carlsen 2024',
      r'C:\games\Club Night.PGN': 'Club Night',
      'lichess_db_standard_rated_2024-01.pgn.zst':
          'lichess db standard rated 2024-01',
      'twic1550g.pgn.bz2': 'twic1550g',
      'Pasted PGN': 'Pasted PGN',
      '  spaced   out .pgn ': 'spaced out',
      // Only an id, or nothing: a generic name, never the id.
      '1734092349123456-0': 'PGN file',
      '3f2a9c0d1e4b5a6c7d8e9f00': 'PGN file',
      '123e4567-e89b-12d3-a456-426614174000.pgn': 'PGN file',
      '.pgn': 'PGN file',
      '': 'PGN file',
      // A short number is a real name (a year, a round).
      '2024.pgn': '2024',
    };
    for (final MapEntry(key: raw, value: name) in cases.entries) {
      test('"$raw" → "$name"', () => expect(prepPgnName(raw), name));
    }

    test('stored sources from before the clean name read cleanly too', () {
      const old = PrepAccount(
        source: PrepSource.manual,
        username: '/tmp/najdorf_files.pgn',
        externalId: '1734092349123456-0',
      );
      expect(prepAccountName(old), 'najdorf files');
      expect(prepSourceSpoken(old), 'PGN file · najdorf files');
      const pasted = PrepAccount(
        source: PrepSource.manual,
        username: 'Pasted PGN',
      );
      expect(prepSourceSpoken(pasted), 'Pasted PGN');
    });
  });

  test('each kind of source has one spoken label', () {
    expect(
      prepSourceSpoken(
        const PrepAccount(
          source: PrepSource.lichess,
          username: 'DrNykterstein',
        ),
      ),
      'Lichess · DrNykterstein',
    );
    expect(
      prepSourceSpoken(
        const PrepAccount(
          source: PrepSource.chessever,
          username: 'Carlsen, Magnus',
          externalId: '1503014',
        ),
      ),
      'ChessEver database',
    );
    const kai = PrepAccount(source: PrepSource.chesscom, username: 'kai');
    expect(PlayerPrepPool(id: kai.key, account: kai).label, 'Chess.com · kai');
    expect(
      const PlayerPrepPool(id: profileCombinedSource).label,
      'All sources',
    );
  });

  group('a badge only where two segments wear one mark', () {
    List<String?> badges(List<PrepSource?> sources, List<String?> names) =>
        prepSourceBadges([
          for (final s in sources) (source: s, label: '$s'),
        ], names);

    test('one account per site: no badge anywhere', () {
      expect(
        badges(
          [null, PrepSource.chessever, PrepSource.chesscom, PrepSource.lichess],
          [null, null, 'kai', 'roi'],
        ),
        [null, null, null, null],
      );
    });

    test('two accounts on one site: each its own initial, the rest none', () {
      expect(
        badges(
          [null, PrepSource.chesscom, PrepSource.chesscom, PrepSource.lichess],
          [null, 'kai', 'RoiPalmaTheVeryLongHandle', 'roi'],
        ),
        [null, 'K', 'R', null],
      );
    });

    test('the badge follows the account, not its place', () {
      final before = badges(
        [PrepSource.chesscom, PrepSource.chesscom, PrepSource.chesscom],
        ['alpha', 'bravo', 'charlie'],
      );
      final after = badges(
        [PrepSource.chesscom, PrepSource.chesscom],
        ['bravo', 'charlie'],
      );
      expect(before, ['A', 'B', 'C']);
      expect(after, ['B', 'C']);
    });

    test('initials that collide, or a name with no letter: numbered in '
        'strip order for that site only', () {
      expect(
        badges(
          [
            PrepSource.chesscom,
            PrepSource.chesscom,
            PrepSource.lichess,
            PrepSource.lichess,
          ],
          ['kai', 'kaiser', '_x', 'roi'],
        ),
        ['1', '2', 'X', 'R'],
      );
      expect(badges([PrepSource.lichess, PrepSource.lichess], ['__', 'roi']), [
        '1',
        '2',
      ]);
    });

    test('two PGN files: by their clean names', () {
      expect(
        badges(
          [PrepSource.manual, PrepSource.manual, PrepSource.lichess],
          ['najdorf files', 'carlsen 2024', 'roi'],
        ),
        ['N', 'C', null],
      );
    });

    test('the ChessEver database never wears one', () {
      expect(
        badges(
          [PrepSource.chessever, PrepSource.chessever],
          ['Carlsen', 'Caruana'],
        ),
        [null, null],
      );
    });
  });
}
