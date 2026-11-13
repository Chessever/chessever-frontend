import 'dart:io';
import 'package:chessever2/watch/core/watch_replay.dart';
import 'package:chessever2/watch/core/watch_sound.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a move sounds by the phone rule', () {
    expect(watchSoundForSan('Nf3'), WatchSound.move);
    expect(watchSoundForSan('exd5'), WatchSound.takeover);
    expect(watchSoundForSan('O-O'), WatchSound.castling);
    expect(watchSoundForSan('O-O-O'), WatchSound.castling);
    expect(watchSoundForSan('e8=Q'), WatchSound.promotion);
    expect(watchSoundForSan('Bxf7+'), WatchSound.check);
    expect(watchSoundForSan('Qh7#'), WatchSound.checkmate);
  });

  test('replay positions carry their SAN', () {
    final positions = watchReplayPositions('1. e4 d5 2. exd5 Qxd5 3. Nc3 *');
    expect(positions.first.san, '');
    expect(positions.map((p) => p.san).skip(1), [
      'e4',
      'd5',
      'exd5',
      'Qxd5',
      'Nc3',
    ]);
  });

  test('every sound has its file', () {
    for (final sound in WatchSound.values) {
      expect(
        File('assets/sfx/piece_${sound.name}.wav').existsSync(),
        isTrue,
        reason: sound.name,
      );
    }
  });
}
