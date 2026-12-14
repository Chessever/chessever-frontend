import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// How a source is named on the source switch, its caption, tooltips and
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
      expect(prepSourceSpoken(old), 'najdorf files, PGN file');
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
      '@DrNykterstein on Lichess',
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
    expect(
      PlayerPrepPool(id: kai.key, account: kai).label,
      '@kai on Chess.com',
    );
    expect(
      const PlayerPrepPool(id: profileCombinedSource).label,
      'All sources',
    );
  });

  group('the caption says the chosen source whole', () {
    const kai = PrepAccount(
      source: PrepSource.chesscom,
      username: 'RoiPalmaTheVeryLongHandle',
      gameCount: 12430,
    );
    const pgn = PrepAccount(
      source: PrepSource.manual,
      username: 'najdorf_files.pgn',
      externalId: '1-0',
      gameCount: 1,
    );
    const lichess = PrepAccount(source: PrepSource.lichess, username: 'roi');
    const profile = PrepProfile(
      id: 'p',
      kind: PrepKind.mine,
      name: 'Me',
      createdAtMs: 1,
      accounts: [kai, pgn, lichess],
    );

    test('an online account: its handle, the site and its games', () {
      final caption = playerPoolCaption(
        PlayerPrepPool(id: kai.key, account: kai, profile: profile),
      );
      expect(caption.name, '@RoiPalmaTheVeryLongHandle');
      expect(caption.detail, 'Chess.com · 12,430 games');
    });

    test('an account with nothing downloaded names no count', () {
      final caption = playerPoolCaption(
        PlayerPrepPool(id: lichess.key, account: lichess),
      );
      expect(caption, (name: '@roi', detail: 'Lichess'));
    });

    test('a PGN file by its clean name', () {
      final caption = playerPoolCaption(
        PlayerPrepPool(id: pgn.key, account: pgn, profile: profile),
      );
      expect(caption, (name: 'najdorf files', detail: 'PGN file · 1 game'));
    });

    test('All and the ChessEver database', () {
      expect(
        playerPoolCaption(
          const PlayerPrepPool(id: profileCombinedSource, profile: profile),
        ),
        (name: 'All sources', detail: 'Chess.com, Lichess, PGN · 12,431 games'),
      );
      expect(playerPoolCaption(null), (name: 'ChessEver database', detail: ''));
    });
  });

  group('the strip names a segment only when its mark is shared', () {
    PrepSourceTabs tabs(List<PrepSource?> sources, List<String?> names) =>
        PrepSourceTabs(
          tabs: [for (final s in sources) (source: s, label: '$s')],
          names: names,
          current: 0,
          onSelect: (_) {},
        );

    test('one account per site: marks alone', () {
      expect(
        tabs(
          [null, PrepSource.chessever, PrepSource.chesscom, PrepSource.lichess],
          [null, null, 'kai', 'roi'],
        ).stripNames,
        [null, null, null, null],
      );
    });

    test('two accounts on one site: both named, the rest marks alone', () {
      expect(
        tabs(
          [null, PrepSource.chesscom, PrepSource.chesscom, PrepSource.lichess],
          [null, 'kai', 'RoiPalmaTheVeryLongHandle', 'roi'],
        ).stripNames,
        [null, 'kai', 'RoiPalmaTheVeryLongHandle', null],
      );
    });

    test('two PGN files: both by their clean names', () {
      expect(
        tabs(
          [PrepSource.manual, PrepSource.manual, PrepSource.lichess],
          ['najdorf files', 'carlsen 2024', 'roi'],
        ).stripNames,
        ['najdorf files', 'carlsen 2024', null],
      );
    });
  });
}
