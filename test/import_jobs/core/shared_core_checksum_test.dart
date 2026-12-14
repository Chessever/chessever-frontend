import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The four shared core files must stay byte for byte the hub's copies
/// (`_hubs/chessever/contracts/import-progress-core/SHA256SUMS`, kept beside
/// this test). A change goes to the hub folder first, then into both repos.
void main() {
  test('the shared import core matches the hub', () {
    final sums = File('test/import_jobs/core/SHA256SUMS').readAsLinesSync();
    final checked = <String>[];
    for (final line in sums) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length != 2) continue;
      // Core files live in lib/services/import_jobs/, the shared tests
      // beside this one. Neither is ever reformatted.
      final file = parts[1].startsWith('test/')
          ? File('test/import_jobs/core/${parts[1].substring(5)}')
          : File('lib/services/import_jobs/${parts[1]}');
      expect(
        sha256.convert(file.readAsBytesSync()).toString(),
        parts[0],
        reason: '${parts[1]} drifted from the hub copy',
      );
      checked.add(parts[1]);
    }
    expect(checked, hasLength(greaterThanOrEqualTo(4)));
  });
}
