import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_source_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// Before a download (import contract 13): what each source holds, in the
/// shared copy, never a bare zero.
void main() {
  test('Lichess: count.all, since createdAt, rated games per clock', () {
    final preview = prepPreviewFromLichess({
      'count': {'all': 12345},
      'createdAt': DateTime.utc(2014, 3, 2).millisecondsSinceEpoch,
      'perfs': {
        'blitz': {'games': 8000, 'rating': 2900},
        'bullet': {'games': 3000},
        'rapid': {'games': 0},
        'puzzle': {'games': 99},
      },
    })!;
    expect(preview.headline, 'About 12,345 games available · since 2014');
    expect(preview.detail, 'Blitz 8,000 · Bullet 3,000');
    expect(
      preview.knownAccountLine(PrepSource.lichess, '@DrNykterstein'),
      'Lichess · @DrNykterstein · ~12,345 games',
    );
    expect(prepPreviewFromLichess({'closed': true}), isNull);
  });

  test('Chess.com: W/D/L summed per time class, joined year, peak', () {
    final preview = prepPreviewFromChessCom(
      {'joined': DateTime.utc(2009, 5, 1).millisecondsSinceEpoch ~/ 1000},
      {
        'chess_blitz': {
          'record': {'win': 900, 'loss': 300, 'draw': 100},
          'best': {'rating': 3300},
        },
        'chess_bullet': {
          'record': {'win': 500, 'loss': 200, 'draw': 0},
          'best': {'rating': 3400},
        },
        'chess960_daily': {
          'record': {'win': 50},
        },
      },
    )!;
    expect(preview.headline, 'About 2,000 games available · since 2009');
    expect(preview.detail, 'Peak 3400 in bullet');
  });

  test('ChessEver: the exact count, no "About", and the openings', () {
    final preview = prepPreviewFromGamebase({
      'totalGames': 1842,
      'firstYear': 2009,
      'timeControls': {'classical': 1000, 'rapid': 500, 'blitz': 342},
      'peakGameRating': 2882,
      'topOpenings': [
        {'eco': 'C65', 'name': 'Ruy Lopez', 'games': 180},
        {'eco': 'B90', 'name': 'Sicilian Defense', 'games': 120},
        {'eco': 'A00', 'name': null, 'games': 2},
      ],
    })!;
    expect(preview.headline, '1,842 games available · since 2009');
    expect(preview.detail, 'Most played: Ruy Lopez 180 · Sicilian Defense 120');
    expect(prepPreviewFromGamebase({'status': 'busy'}), isNull);
  });

  test('a source with nothing to say says nothing', () {
    expect(prepPreviewFromLichess({'count': {}}), isNull);
    expect(prepPreviewFromChessCom(null, {}), isNull);
    expect(
      prepPreviewFromGamebase({'totalGames': 0})!.headline,
      isNull,
      reason: 'no "0 games available"',
    );
  });
}
