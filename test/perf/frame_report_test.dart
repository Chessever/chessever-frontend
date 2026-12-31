import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/frame_report.dart';

FrameTiming sample(int id, int build, int raster) => FrameTiming(
  frameNumber: id,
  vsyncStart: 0,
  buildStart: 0,
  buildFinish: build,
  rasterStart: build,
  rasterFinish: build + raster,
  rasterFinishWallTime: build + raster,
);

void main() {
  test(
    'nearest ranks use per-frame sums, exclude warm-up and drain frames',
    () {
      final report = frameReport(
        [
          sample(0, 20000, 20000),
          for (var i = 1; i <= 100; i++) sample(i, i * 100, 10100 - i * 100),
          sample(101, 50000, 50000),
        ],
        after: 0,
        through: 100,
        hz: 120,
      );
      expect(report['frames'], 100);
      expect(report['buildMs'], {'p50': 5.0, 'p90': 9.0, 'p99': 9.9});
      expect(report['rasterMs'], report['buildMs']);
      expect(report['sumMs'], {'p50': 10.1, 'p90': 10.1, 'p99': 10.1});
      expect(report['sumOver120'], 100);
      expect(report['stageOverDevice'], 34);
    },
  );

  test('keep 120 Hz target distinct from active device deadline', () {
    final data = [sample(1, 8333, 0), sample(2, 8334, 0)];
    final report = frameReport(data, after: 0, through: 2, hz: 60);
    expect(report['sumOver120'], 1);
    expect(report['sumOverDevice'], 0);
    expect(report['stageOverDevice'], 0);
    expect(report['sumMs'], isNull, reason: 'too few samples for p99');
    expect(
      () => frameReport(data, after: 2, through: 3, hz: 60),
      throwsStateError,
    );
    expect(
      () => frameReport(data, after: 0, through: 3, hz: 60),
      throwsStateError,
    );
    expect(
      () => frameReport([...data, data.last], after: 0, through: 2, hz: 60),
      throwsStateError,
    );
    expect(
      () => frameReport(data, after: 0, through: 2, hz: 0),
      throwsArgumentError,
    );
  });
}
