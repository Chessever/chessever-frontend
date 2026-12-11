import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/chessboard/provider/stockfish_net.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('stockfishVersionFromUciLine', () {
    test('reads release numbers from the UCI id name reply', () {
      expect(stockfishVersionFromUciLine('id name Stockfish 19'), '19');
      expect(stockfishVersionFromUciLine('id name Stockfish 17.1'), '17.1');
      expect(stockfishVersionFromUciLine('id name Stockfish 18 '), '18');
    });

    test('reads the startup banner', () {
      expect(
        stockfishVersionFromUciLine(
          'Stockfish 18 by the Stockfish developers (see AUTHORS file)',
        ),
        '18',
      );
    });

    test('development builds read as dev', () {
      expect(
        stockfishVersionFromUciLine('id name Stockfish dev-20260905-abcdef12'),
        'dev',
      );
      expect(stockfishVersionFromUciLine('id name Stockfish 280924'), 'dev');
    });

    test('ignores every other line', () {
      expect(
        stockfishVersionFromUciLine('id author the Stockfish developers'),
        isNull,
      );
      expect(stockfishVersionFromUciLine('uciok'), isNull);
      expect(stockfishVersionFromUciLine('id name Fairy-Stockfish 14'), isNull);
      expect(stockfishVersionFromUciLine('info depth 20 score cp 31'), isNull);
    });
  });

  group('stockfishShortLabel', () {
    test('names the engine the way Lichess does', () {
      expect(stockfishShortLabel('19'), 'SF 19');
      expect(stockfishShortLabel('17.1'), 'SF 17.1');
      expect(stockfishShortLabel('dev'), 'SF dev');
    });

    test('falls back to the bundled version', () {
      expect(stockfishShortLabel(), 'SF $kBundledStockfishVersion');
      expect(stockfishShortLabel('  '), 'SF $kBundledStockfishVersion');
    });
  });

  test('the resolved engine has the bundled version and one search thread', () {
    // The engine source multistockfish_chess (StockfishFlavor.latestNoNNUE)
    // compiles for iOS and Android (Android's CMake reads the same tree).
    final config =
        jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
            as Map<String, dynamic>;
    final package = (config['packages'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['name'] == 'multistockfish_chess');
    final rootUri = package['rootUri'] as String;
    final root = Uri.parse(
      rootUri.endsWith('/') ? rootUri : '$rootUri/',
    ).resolve('ios/multistockfish_chess/Sources/multistockfish_chess/');
    String source(String path) =>
        File.fromUri(root.resolve('Stockfish/src/$path')).readAsStringSync();

    final version = RegExp(
      r'constexpr std::string_view version = "([^"]+)";',
    ).firstMatch(source('misc.cpp'))!.group(1);
    expect(version, kBundledStockfishVersion);

    // Mobile uses the native default. Setting Threads, even to its current
    // value, would rebuild all search workers the engine just created.
    final threads = RegExp(
      r'"Threads",\s*Option\((\d+),',
    ).firstMatch(source('engine.cpp'));
    expect(threads?.group(1), '1');

    // The engine verifies its net by this name before every search, and ends
    // the process if it is not the one loaded: it must be the bundled file.
    final defaultNet = RegExp(
      r'#define EvalFileDefaultName "([^"]+)"',
    ).firstMatch(source('evaluate.h'))?.group(1);
    expect(defaultNet, StockfishNet.fileName);
  });
}
