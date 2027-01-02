import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The four shared core files must stay byte for byte the hub's copies
/// (`_hubs/chessever/contracts/import-progress-core/SHA256SUMS`; the lines of
/// those four files are kept beside this test). A change goes to the hub
/// folder first, then into both repos.
void main() {
  test('the shared import core matches the hub', () {
    final sums = File('test/import_jobs/core/SHA256SUMS').readAsLinesSync();
    expect(sums, hasLength(4));
    for (final line in sums) {
      final [sum, name] = line.split(RegExp(r'\s+'));
      final file = File('lib/services/import_jobs/$name');
      expect(
        sha256.convert(file.readAsBytesSync()).toString(),
        sum,
        reason: '$name drifted from the hub copy',
      );
    }
  });
}
