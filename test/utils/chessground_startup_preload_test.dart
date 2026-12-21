import 'dart:async';

import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => ChessgroundPieceImageCache.startupPreload = Future.value());

  test('Home waits for the startup preload when it is done in time', () async {
    final preload = Completer<void>();
    ChessgroundPieceImageCache.startupPreload = preload.future;
    var waited = false;
    final wait = ChessgroundPieceImageCache.awaitStartupPreload().then(
      (_) => waited = true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(waited, isFalse);
    preload.complete();
    await wait;
    expect(waited, isTrue);
  });

  test('a stuck preload never holds Home past the limit', () {
    fakeAsync((async) {
      ChessgroundPieceImageCache.startupPreload = Completer<void>().future;
      var waited = false;
      unawaited(
        ChessgroundPieceImageCache.awaitStartupPreload(
          limit: const Duration(milliseconds: 500),
        ).then((_) => waited = true),
      );
      async.elapse(const Duration(milliseconds: 499));
      expect(waited, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(waited, isTrue);
    });
  });
}
