import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:dartchess/dartchess.dart' show PgnGame, Position;
import 'package:flutter_test/flutter_test.dart';

/// The keys the server's position index writes for a game
/// (`supabase/functions/index-game-positions`), as a JSON array of
/// `{"name", "pgn", "keys"}`: the key of every position of the mainline,
/// one per ply, ply 0 first. A repeated position is listed at each ply.
const _fixture =
    'supabase/functions/index-game-positions/fixtures/dartchess_keys.json';

/// The keys this app gives the same positions: the PGN's starting position
/// (its `FEN` and `Variant` tags), then each mainline move played with
/// dartchess, each position keyed by [RepertoirePosition.keyOf].
List<String> _appKeys(String pgn) {
  final game = PgnGame.parsePgn(pgn);
  Position position = PgnGame.startingPosition(game.headers);
  final keys = <String>[RepertoirePosition.keyOf(position.fen)];
  for (final node in game.moves.mainline()) {
    final move = position.parseSan(node.san);
    if (move == null) {
      fail('"${node.san}" is not legal in ${position.fen}');
    }
    position = position.play(move);
    keys.add(RepertoirePosition.keyOf(position.fen));
  }
  return keys;
}

void main() {
  final file = File(_fixture);
  final present = file.existsSync();

  test('the fixture lists games to replay', () {
    final cases = jsonDecode(file.readAsStringSync()) as List<Object?>;
    expect(cases, isNotEmpty);
  }, skip: present ? false : '$_fixture is not in this checkout');

  if (!present) return;
  final cases = (jsonDecode(file.readAsStringSync()) as List<Object?>)
      .cast<Map<String, Object?>>();
  test('a saved position finds the keys the server wrote', () {
    for (final entry in cases) {
      final name = entry['name']! as String;
      printOnFailure('$name: a saved position finds the keys the server wrote');

      final expected = (entry['keys']! as List<Object?>).cast<String>();
      expect(_appKeys(entry['pgn']! as String), expected);
    }
  });
}
