import 'dart:io';

import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// A resumed download re-applies its last batch (contract 4.2, R3): the
/// phone's writer drops every game the file already holds, so the file is
/// byte for byte the same.
void main() {
  test('a batch written twice is stored once', () {
    final dir = Directory.systemTemp.createTempSync('import_dedupe_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/games.pgn';
    const batch =
        '[Event "a"]\n[Site "https://lichess.org/aaaaaaaa"]\n\n1. e4 e5 1-0\n\n'
        '[Event "b"]\n[Site "https://lichess.org/bbbbbbbb"]\n\n1. d4 d5 0-1';
    expect(writePrepGames(path: path, incoming: batch, merge: false), 2);
    final first = File(path).readAsStringSync();
    expect(writePrepGames(path: path, incoming: batch, merge: true), 2);
    expect(File(path).readAsStringSync(), first);
    const next =
        '[Event "b"]\n[Site "https://lichess.org/bbbbbbbb"]\n\n1. d4 d5 0-1\n\n'
        '[Event "c"]\n[Site "https://lichess.org/cccccccc"]\n\n1. c4 c5 *';
    expect(writePrepGames(path: path, incoming: next, merge: true), 3);
    expect(File(path).readAsStringSync(), startsWith(first));
  });
}
