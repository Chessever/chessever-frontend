import 'dart:io';

import 'package:chessever2/screens/chessboard/provider/stockfish_net.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multistockfish/multistockfish.dart';

void main() {
  test('the bundled net is the one the engine expects', () {
    // Stockfish ends the process when it searches without its default net,
    // so the asset, its checks and the engine must all name the same file.
    expect(StockfishNet.fileName, Stockfish.latestNNUE);
    expect(StockfishNet.assetKey, 'assets/engine/${Stockfish.latestNNUE}');
    // A Stockfish net is named after the start of its SHA-256.
    expect(
      StockfishNet.fileName,
      'nn-${StockfishNet.sha256Hex.substring(0, 12)}.nnue',
    );
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('    - ${StockfishNet.assetKey}\n'),
    );
  });

  test('the asset matches the length and hash the app checks', () async {
    final file = File(StockfishNet.assetKey);
    expect(file.lengthSync(), StockfishNet.byteLength);
    final digest = await sha256.bind(file.openRead()).first;
    expect(digest.toString(), StockfishNet.sha256Hex);
  });

  test('only paths Stockfish reads back unchanged reach EvalFile', () {
    expect(
      StockfishNet.engineAcceptsPath(
        '/var/containers/Bundle/Application/A1/Runner.app/Frameworks/'
        'App.framework/flutter_assets/assets/engine/nn-1a298aa575a0.nnue',
      ),
      isTrue,
    );
    expect(
      StockfishNet.engineAcceptsPath('/Users/A B/net.nnue'),
      isTrue,
      reason: 'single spaces survive setoption',
    );
    expect(StockfishNet.engineAcceptsPath('/Users/A  B/net.nnue'), isFalse);
    expect(StockfishNet.engineAcceptsPath('/Users/A\tB/net.nnue'), isFalse);
    expect(StockfishNet.engineAcceptsPath(' /net.nnue'), isFalse);
    expect(StockfishNet.engineAcceptsPath('/net.nnue '), isFalse);
    expect(StockfishNet.engineAcceptsPath(''), isFalse);
  });
}
