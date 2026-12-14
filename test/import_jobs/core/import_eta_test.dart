// SHARED CORE TEST, byte for byte in both apps (hub folder
// `contracts/import-progress-core/test/`). It imports the core through the
// repo's own `core.dart`, which exports the four core files.

import 'package:flutter_test/flutter_test.dart';

import 'core.dart';

void main() {
  group('ETA (contract 3.3)', () {
    test('no ETA before 3 samples over 20 s, then a stable one', () {
      final eta = ImportEtaTracker();
      expect(eta.add(0, 0, 1000), isNull);
      expect(eta.add(10000, 100, 1000), isNull);
      expect(eta.add(15000, 150, 1000), isNull, reason: 'under 20 s');
      expect(eta.add(20000, 200, 1000), isNull, reason: 'one estimate');
      expect(eta.add(25000, 250, 1000), isNull, reason: 'two estimates');
      final shown = eta.add(30000, 300, 1000);
      expect(shown, isNotNull);
      expect(shown!.inSeconds, inInclusiveRange(60, 80));
    });

    test('indeterminate steps never get an ETA', () {
      final eta = ImportEtaTracker();
      for (var i = 0; i < 10; i++) {
        expect(eta.add(i * 10000, i * 100, null), isNull);
      }
    });

    test('never under 15 s', () {
      final eta = ImportEtaTracker();
      Duration? last;
      for (var i = 0; i <= 10; i++) {
        last = eta.add(i * 5000, i * 99, 1000);
      }
      expect(last, isNull);
    });
  });
}
