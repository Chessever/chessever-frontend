import 'dart:math' as math;

const int kFps = 60;
const int kOp = 255;
const int kGlintStart = 0;
const int kGlintDur = 60;
const int kCelebrateStart = 61;
const int kCelebrateDur = 72;
const int kTurnStart = 134;
const int kTurnDur = 120;
const int kTurnEnd = 254;
const int kRestFrame = 194;
const double kPi = math.pi;
const double kDeg = kPi / 180.0;
const double kMaxYawDeg = 35.0;
const double kMaxTurn = 35 * math.pi / 180;

class Pose {
  Pose(this.yaw)
      : sinY = math.sin(yaw),
        cosY = math.cos(yaw);
  final double yaw, sinY, cosY;
}

double yawAtFrame(num f) {
  if (f < kTurnStart || f > kTurnEnd) return 0.0;
  return (-kMaxYawDeg + 2 * kMaxYawDeg * (f - kTurnStart) / kTurnDur) * kDeg;
}

class TurnTrack {
  TurnTrack._(this.times, this.t, this.sinT, this.cosT);

  final List<double> times;
  final List<double> t;
  final List<double> sinT;
  final List<double> cosT;

  int get samples => times.length - 1;
  List<double> get yaw => <double>[for (final double v in t) v * kMaxTurn];

  /// Builds a turn track with a rest hold at frame 133 followed by [samples]
  /// evenly spaced samples over frames 134..254. The front view is always at
  /// frame 194.
  factory TurnTrack.sampled(int samples) {
    if (samples < 2) throw ArgumentError.value(samples, 'samples', 'need at least 2');
    final List<double> times = <double>[133.0, for (int i = 0; i < samples; i++) 134 + i * 120.0 / (samples - 1)];
    final List<double> t = <double>[0.0, for (int i = 0; i < samples; i++) -1.0 + 2.0 * i / (samples - 1)];
    final List<double> sinT = <double>[for (final double v in t) math.sin(v * kMaxTurn)];
    final List<double> cosT = <double>[for (final double v in t) math.cos(v * kMaxTurn)];
    return TurnTrack._(List<double>.unmodifiable(times), List<double>.unmodifiable(t), List<double>.unmodifiable(sinT), List<double>.unmodifiable(cosT));
  }

  /// 9 samples, 15 frames apart. The standard cup grid.
  static final TurnTrack standard = TurnTrack.sampled(9);

  /// 13 samples, 10 frames apart. The finer medal grid.
  static final TurnTrack fine = TurnTrack.sampled(13);
}
