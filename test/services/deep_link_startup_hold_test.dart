import 'package:chessever2/services/deep_link_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => DeepLinkService.instance.dispose());

  test('a link waits past 30 s while the splash shows its error', () {
    fakeAsync((async) {
      DeepLinkService.instance.dispose();
      DeepLinkService.notifyStartupFailed();
      var released = false;
      DeepLinkService.debugAwaitAppReadyToRoute().then((_) => released = true);

      async.elapse(const Duration(minutes: 2));
      expect(released, isFalse);

      // Retry routes.
      DeepLinkService.notifyAppReady();
      async.flushMicrotasks();
      expect(released, isTrue);
    });
  });

  test('without a splash error a link still goes ahead after 30 s', () {
    fakeAsync((async) {
      DeepLinkService.instance.dispose();
      var released = false;
      DeepLinkService.debugAwaitAppReadyToRoute().then((_) => released = true);

      async.elapse(const Duration(seconds: 29));
      expect(released, isFalse);
      async.elapse(const Duration(seconds: 2));
      expect(released, isTrue);
    });
  });

  test('a failure after the splash routed does not hold later links', () {
    fakeAsync((async) {
      DeepLinkService.instance.dispose();
      DeepLinkService.notifyAppReady();
      DeepLinkService.notifyStartupFailed();
      var released = false;
      DeepLinkService.debugAwaitAppReadyToRoute().then((_) => released = true);
      async.flushMicrotasks();
      expect(released, isTrue);
    });
  });
}
