import 'dart:math' as math;

num r1(double v) {
  final double x = (v * 10).round() / 10;
  return x == x.roundToDouble() ? x.toInt() : x;
}

num r2(double v) {
  final double x = (v * 100).round() / 100;
  return x == x.roundToDouble() ? x.toInt() : x;
}

num r3(double v) {
  final double x = (v * 1000).round() / 1000;
  return x == x.roundToDouble() ? x.toInt() : x;
}

num r4(double v) {
  final double x = (v * 10000).round() / 10000;
  return x == x.roundToDouble() ? x.toInt() : x;
}

double clampd(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);

List<double> rgb(int hex) => <double>[
  ((hex >> 16) & 255) / 255.0,
  ((hex >> 8) & 255) / 255.0,
  (hex & 255) / 255.0,
];

num tidy(num v, [int d = 2]) {
  final num m = math.pow(10, d);
  final double r = (v * m).round() / m;
  if (r == 0) return 0;
  return r == r.roundToDouble() ? r.round() : r;
}

List<num> tidyList(List<num> v, [int d = 2]) => <num>[for (final num x in v) tidy(x, d)];

int toward(int a, int b, double t) {
  final List<double> ca = rgb(a), cb = rgb(b);
  int ch(double v) => (v * 255).round().clamp(0, 255);
  final double r = ca[0] + (cb[0] - ca[0]) * t;
  final double g = ca[1] + (cb[1] - ca[1]) * t;
  final double bl = ca[2] + (cb[2] - ca[2]) * t;
  return (ch(r) << 16) | (ch(g) << 8) | ch(bl);
}

int mixHex(int a, int b, double t) => toward(a, b, t);
