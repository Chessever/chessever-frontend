import 'dart:async';

import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _PieceBundle extends CachingAssetBundle {
  final pending = Completer<ByteData>();
  int reads = 0;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(
        <String, List<Object>>{},
      )!;
    }
    reads++;
    return pending.future;
  }
}

void main() {
  testWidgets('a shared preload still caches a single decoded bundled piece', (
    tester,
  ) async {
    final cache = ChessgroundImages.instance;
    final piece = PieceSet.cburnett.assets.values.first;
    addTearDown(() => cache.evict(piece));
    final images = await tester.runAsync(
      () => Future.wait([cache.load(piece), cache.load(piece)]),
    );
    expect(images, hasLength(2));
    expect(images!.first, same(images.last));
    expect(cache.get(piece), same(images.first));
    expect(await cache.load(piece), same(images.first));
  });

  testWidgets(
    'missing piece is reported once to each caller and can be retried',
    (tester) async {
      final bundle = _PieceBundle();
      final asset = AssetImage('synthetic-piece.png', bundle: bundle);
      final cache = ChessgroundImages.instance;
      final load = expectLater(cache.load(asset), throwsStateError);
      final concurrent = expectLater(cache.load(asset), throwsStateError);
      await tester.pump();
      expect(bundle.reads, 1);
      bundle.pending.completeError(StateError('missing piece'));
      await Future.wait([load, concurrent]);
      await tester.pump();
      expect(cache.containsKey(asset), isFalse);
      await expectLater(cache.load(asset), throwsStateError);
      expect(bundle.reads, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('eviction during a failed preload has no unobserved exception', (
    tester,
  ) async {
    final bundle = _PieceBundle();
    final asset = AssetImage('retired-piece.png', bundle: bundle);
    final cache = ChessgroundImages.instance;
    final load = expectLater(cache.load(asset), throwsStateError);
    await tester.pump();
    cache.evict(asset);
    bundle.pending.completeError(StateError('interrupted'));
    await load;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  // From PR #465 (917a6ed): the app-level coordinator reports a failed
  // preload once, to its caller, and leaves no unobserved error behind.
  testWidgets('one failed piece preload is handled by its caller only', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    await expectLater(
      ChessgroundPieceImageCache.ensurePieceSetLoaded(PieceSet.cburnett),
      throwsA(anything),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
