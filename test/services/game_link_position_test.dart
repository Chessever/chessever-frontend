import 'package:chessever2/screens/chessboard/provider/initial_fen_mainline.dart';
import 'package:chessever2/services/game_link_position.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const path = '/games/ABCDEFGH';

  test('the first shared ply is move index zero on any game source', () {
    for (final url in [
      'https://chessever.com$path?tour=cup&round=final&ply=1',
      'https://chessever.com$path?src=gamebase&ply=1',
      'com.chessever.app://games/ABCDEFGH?ply=1',
    ]) {
      expect(gameLinkPosition(Uri.parse(url)), (fen: null, moveIndex: 0));
    }
  });

  test(
    'ply zero opens the starting board and out-of-range values are ignored',
    () {
      for (final entry in {
        '0': -1,
        '34': 33,
        '100000': 99999,
        '100001': null,
        '-1': null,
        '0x10': null,
        '4.5': null,
        'latest': null,
        '': null,
      }.entries) {
        final uri = Uri.https('chessever.com', path, {'ply': entry.key});
        expect(gameLinkPosition(uri).moveIndex, entry.value, reason: entry.key);
      }
    },
  );

  test('a shared FEN takes precedence over ply and seeks the correct move', () {
    final move = Chess.initial.parseSan('e4')!;
    final target = Chess.initial.play(move).fen;
    for (final fen in [
      target,
      target.replaceAll(' ', '_'),
      target.replaceAll(' ', '+'),
      target.replaceFirst(' - ', ' e3 '),
    ]) {
      final uri = Uri.https('chessever.com', path, {'fen': fen, 'ply': '0'});
      final position = gameLinkPosition(uri);
      expect(position.moveIndex, isNull);
      expect(
        initialFenMoveIndexForMainline(
          startingPosition: Chess.initial,
          moves: [move],
          candidates: [position.fen!],
        ),
        0,
        reason: fen,
      );
    }
  });

  test('missing or malformed FEN leaves the game available', () {
    expect(gameLinkPosition(Uri.parse(path)), (fen: null, moveIndex: null));
    for (final fen in ['', 'invalid', 'x' * 201]) {
      final uri = Uri.https('chessever.com', path, {'fen': fen, 'ply': '7'});
      expect(gameLinkPosition(uri), (fen: null, moveIndex: 6));
    }
  });
}
