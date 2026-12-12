import 'dart:ui';

// Keep each pair together: p99(build) + p99(raster) is not p99(build + raster).
Map<String, Object?> frameReport(
  Iterable<FrameTiming> timings, {
  required int after,
  required int through,
  required double hz,
}) {
  if (!hz.isFinite || hz <= 0) throw ArgumentError.value(hz, 'hz');
  final frames = timings
      .where((f) => f.frameNumber > after && f.frameNumber <= through)
      .toList();
  final ids = frames.map((f) => f.frameNumber).toSet();
  if (!ids.contains(through) || ids.length != frames.length) {
    throw StateError('Missing terminal frame or duplicate frame timing');
  }
  int build(FrameTiming f) => f.buildDuration.inMicroseconds;
  int raster(FrameTiming f) => f.rasterDuration.inMicroseconds;
  int sum(FrameTiming f) => build(f) + raster(f);
  bool over(int us, double rate) => us * rate > Duration.microsecondsPerSecond;
  Map<String, double>? ranks(int Function(FrameTiming) measure) {
    if (frames.length < 100) return null;
    final values = frames.map(measure).toList()..sort();
    return {
      for (final p in [50, 90, 99])
        'p$p': values[(p * values.length / 100).ceil() - 1] / 1000,
    };
  }

  return {
    'frames': frames.length,
    'displayHz': hz,
    'buildMs': ranks(build),
    'rasterMs': ranks(raster),
    'sumMs': ranks(sum),
    'totalSpanMs': ranks((f) => f.totalSpan.inMicroseconds),
    'sumOver120': frames.where((f) => over(sum(f), 120)).length,
    'sumOverDevice': frames.where((f) => over(sum(f), hz)).length,
    'stageOverDevice': frames
        .where((f) => over(build(f), hz) || over(raster(f), hz))
        .length,
    'samples': [
      for (final f in frames)
        [
          f.frameNumber,
          f.timestampInMicroseconds(FramePhase.vsyncStart),
          build(f),
          raster(f),
          f.totalSpan.inMicroseconds,
        ],
    ],
  };
}
