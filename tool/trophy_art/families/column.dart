import 'dart:math' as math;

import '../art.dart';
import '../core/base.dart';
import '../core/celebrate.dart';
import '../core/cup.dart';
import '../core/glint.dart';
import '../core/lottie.dart';
import '../core/num.dart';
import '../core/palette.dart';
import '../core/path.dart';
import '../core/turn.dart';

// ---------------------------------------------------------------------------
// Upright columns: a mahogany box column with a gold plaque and an openwork
// gold crown finial, and the matte grey-silver ridged pillar on a clear
// acrylic mosaic block (tall and short).
// ---------------------------------------------------------------------------

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'column-crown-1', build: buildColumnCrown),
  TrophyArt(key: 'pillar-ridged-1', build: () => buildPillarRidged(true)),
  TrophyArt(key: 'pillar-ridged-small-1', build: () => buildPillarRidged(false)),
];

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

VNode _n(double x, double y, [double ix = 0, double iy = 0, double ox = 0, double oy = 0]) {
  final VNode v = VNode(x, y);
  v.ix = ix;
  v.iy = iy;
  v.ox = ox;
  v.oy = oy;
  return v;
}

VPath _closedNodes(List<VNode> n) => VPath(List<VNode>.unmodifiable(n), true);

VPath _openNodes(List<VNode> n) => VPath(List<VNode>.unmodifiable(n), false);

VPath _smoothClosed(List<List<double>> pts) {
  final int n = pts.length;
  final List<VNode> nodes = <VNode>[];
  for (int i = 0; i < n; i++) {
    final List<double> p = pts[i];
    final List<double> prev = pts[(i - 1 + n) % n];
    final List<double> next = pts[(i + 1) % n];
    final double tx = (next[0] - prev[0]) / 6;
    final double ty = (next[1] - prev[1]) / 6;
    nodes.add(_n(p[0], p[1], -tx, -ty, tx, ty));
  }
  return _closedNodes(nodes);
}

VPath _smoothOpen(List<List<double>> pts) {
  final int n = pts.length;
  final List<VNode> nodes = <VNode>[];
  for (int i = 0; i < n; i++) {
    final List<double> p = pts[i];
    final List<double> prev = i == 0 ? pts[0] : pts[i - 1];
    final List<double> next = i == n - 1 ? pts[n - 1] : pts[i + 1];
    final double tx = (next[0] - prev[0]) / 6;
    final double ty = (next[1] - prev[1]) / 6;
    nodes.add(_n(p[0], p[1], -tx, -ty, tx, ty));
  }
  return _openNodes(nodes);
}

VPath _xform(VPath p, double sc, double dx, double dy) => VPath(
      List<VNode>.unmodifiable(p.nodes.map((VNode n) => _n(n.x * sc + dx, n.y * sc + dy, n.ix * sc, n.iy * sc, n.ox * sc, n.oy * sc))),
      p.closed,
    );

List<double> _zeros(int n) => <double>[for (int i = 0; i < n; i++) 0.0];
List<double> _hundreds(int n) => <double>[for (int i = 0; i < n; i++) 100.0];

/// A rectangular box turning about the vertical axis through x = 120.
/// [w] and [d] are the half width and half depth, [ey] the camera elevation
/// (screen y shifts by ey per unit of z, toward the viewer).
class _TurnBox {
  const _TurnBox(this.w, this.d, this.ey);
  final double w, d, ey;

  double _x(double lx, double lz, double s, double c) => 120 + lx * c + lz * s;

  double _y(double yFront, double lz) => yFront + ey * (lz - d);

  /// Front face, inset by [inset] on each side.
  VPath front(double yTop, double yBot, double s, double c, {double inset = 0}) {
    final double hw = w - inset;
    final double xx = 120 + d * s;
    return poly(<List<double>>[
      <double>[xx - hw * c, yTop],
      <double>[xx + hw * c, yTop],
      <double>[xx + hw * c, yBot],
      <double>[xx - hw * c, yBot],
    ]);
  }

  /// Vertical strip on the front plane between local x = [lx0] and [lx1].
  VPath frontStrip(double lx0, double lx1, double yTop, double yBot, double s, double c) {
    final double a = _x(lx0, d, s, c), b = _x(lx1, d, s, c);
    final double l = math.min(a, b), r = math.max(a, b);
    return poly(<List<double>>[
      <double>[l, yTop],
      <double>[r, yTop],
      <double>[r, yBot],
      <double>[l, yBot],
    ]);
  }

  /// Side face on the visible side only (collapses to zero width on the far
  /// side, so vertex order and winding never flip through the turn).
  VPath side(bool right, double yTop, double yBot, double s, double c) {
    final double lx = right ? w : -w;
    final double xf = _x(lx, d, s, c);
    final double xb = _x(lx, -d, s, c);
    final double ytb = _y(yTop, -d), ybb = _y(yBot, -d);
    if (right) {
      final double xo = math.max(xf, xb);
      return poly(<List<double>>[
        <double>[xf, yTop],
        <double>[xo, ytb],
        <double>[xo, ybb],
        <double>[xf, yBot],
      ]);
    }
    final double xo = math.min(xf, xb);
    return poly(<List<double>>[
      <double>[xo, ytb],
      <double>[xf, yTop],
      <double>[xf, yBot],
      <double>[xo, ybb],
    ]);
  }

  /// Top face seen from slightly above; [yTop] is the front edge.
  VPath top(double yTop, double s, double c) {
    final double yb = _y(yTop, -d);
    return poly(<List<double>>[
      <double>[_x(-w, -d, s, c), yb],
      <double>[_x(w, -d, s, c), yb],
      <double>[_x(w, d, s, c), yTop],
      <double>[_x(-w, d, s, c), yTop],
    ]);
  }
}

// ---------------------------------------------------------------------------
// Mahogany box column with gold plaque and openwork crown finial
// ---------------------------------------------------------------------------

const int _kCDeep = 0xFF1B0906;
const int _kWDeep = 0xFF2E0E09;
const int _kWShadow = 0xFF45170E;
const int _kWMid = 0xFF6B2515;
const int _kWLight = 0xFF8E3520;
const int _kWHi = 0xFFB5552F;
const int _kWSpec = 0xFFD98758;

VPath _crownBodyPath() {
  final P p = P();
  p.m(98.0, 127.5);
  p.c(98.0, 130.5, 107.5, 134.0, 120.0, 134.0);
  p.c(132.5, 134.0, 142.0, 130.5, 142.0, 127.5);
  p.c(142.0, 121.5, 144.5, 116.0, 147.0, 111.0);
  p.c(151.5, 101.0, 156.0, 92.0, 155.0, 83.5);
  p.c(154.5, 79.5, 154.0, 77.5, 153.0, 76.0);
  p.c(148.0, 70.5, 135.0, 68.5, 120.0, 68.5);
  p.c(105.0, 68.5, 92.0, 70.5, 87.0, 76.0);
  p.c(86.0, 77.5, 85.5, 79.5, 85.0, 83.5);
  p.c(84.0, 92.0, 88.5, 101.0, 93.0, 111.0);
  p.c(95.5, 116.0, 98.0, 121.5, 98.0, 127.5);
  p.z();
  return p.build();
}

VPath _crownWindowPath(double cx) {
  final P p = P();
  p.m(cx, 83.5);
  p.c(cx + 14.0, 83.5, cx + 24.5, 91.5, cx + 24.5, 102.0);
  p.c(cx + 24.5, 112.0, cx + 14.5, 121.5, cx, 121.5);
  p.c(cx - 14.5, 121.5, cx - 24.5, 112.0, cx - 24.5, 102.0);
  p.c(cx - 24.5, 91.5, cx - 14.0, 83.5, cx, 83.5);
  p.z();
  return p.build();
}

Map<String, dynamic> _crownPoint({
  required String nm,
  required double aDeg,
  required double h,
  required double w,
  required bool back,
  required Metal M,
  required TurnTrack turn,
}) {
  final List<double> tf = turn.times;
  final List<double> theta = turn.yaw;
  final int n = tf.length;
  final List<double> px = <double>[], py = <double>[], sx = <double>[];
  for (int i = 0; i < n; i++) {
    final double ang = aDeg * kDeg + theta[i];
    px.add(120 + 33.0 * math.sin(ang));
    py.add(76.0 + 7.5 * math.cos(ang));
    sx.add(100.0 * (0.5 + 0.5 * math.cos(ang).abs()));
  }
  final P p = P();
  p.m(0, 3.0);
  p.c(-w * 0.62, 2.4, -w * 0.92, -4.0, -w * 0.64, -h * 0.40);
  p.c(-w * 0.52, -h * 0.62, -w * 0.34, -h * 0.78, -w * 0.12, -h * 0.92);
  p.c(-w * 0.06, -h * 0.97, -w * 0.02, -h, 0, -h);
  p.c(w * 0.02, -h, w * 0.06, -h * 0.97, w * 0.12, -h * 0.92);
  p.c(w * 0.34, -h * 0.78, w * 0.52, -h * 0.62, w * 0.64, -h * 0.40);
  p.c(w * 0.92, -4.0, w * 0.62, 2.4, 0, 3.0);
  p.z();
  final VPath leaf = p.build();
  final VPath ball = ovalPath(0, -h - 1.2, 3.1, 3.1);
  final List<Stop> leafStops = back
      ? const <Stop>[Stop(0, 0xFF8A5A18), Stop(0.45, 0xFFB17A22), Stop(0.8, 0xFF7A4A10), Stop(1, 0xFF4E2C08)]
      : <Stop>[Stop(0, M.spec), Stop(0.22, M.light), Stop(0.55, M.mid), Stop(0.85, M.shadow), Stop(1, M.deep)];
  final List<Stop> ballStops = back
      ? const <Stop>[Stop(0, 0xFFC69035), Stop(0.5, 0xFFA06E1E), Stop(1, 0xFF5E3A0C)]
      : <Stop>[Stop(0, M.spec), Stop(0.3, M.light), Stop(0.7, M.mid), Stop(1, M.shadow)];
  return grp(
    nm,
    <Map<String, dynamic>>[
      if (!back)
        grp('bh', <Map<String, dynamic>>[
          elShape('c', -0.8, -h - 2.0, 0.8, 0.8),
          fl('f', M.spec, 0.9),
        ]),
      grp('ball', <Map<String, dynamic>>[
        shStatic('b', ball),
        st('s', M.deep, back ? 0.7 : 0.9, 0.95, join: 2),
        gfStatic('g', ballStops, <double>[-2.8, -h - 4.0], <double>[2.8, -h + 1.6]),
      ]),
      grp('leaf', <Map<String, dynamic>>[
        shStatic('p', leaf),
        st('s', M.deep, back ? 0.7 : 0.92, 1.15, join: 2),
        gfStatic('g', leafStops, <double>[-w, -h], <double>[w, 2]),
      ]),
    ],
    tr: tr(
      p: anim2(tf, px, py),
      s: anim2(tf, sx, _hundreds(n)),
    ),
  );
}

Map<String, dynamic> buildColumnCrown() {
  const Metal M = kGold;
  final TurnTrack turn = TurnTrack.standard;
  final List<double> tf = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  final int nK = tf.length;
  final List<double> zeros = _zeros(nK);
  final List<double> hundreds = _hundreds(nK);
  final BaseGeometry geom = BaseGeometry.turned();
  const _TurnBox mainBox = _TurnBox(34, 10, 0.25);
  const _TurnBox plinth = _TurnBox(37.5, 13, 0.25);
  const double mainTop = 143.0, mainBot = 225.75;
  const double plTop = 226.5, plBot = 234.5;
  const double bevel = 3.2, plBevel = 2.4;

  final VPath crownBody = _crownBodyPath();
  final VPath rimOval = ovalPath(120, 76, 29.5, 5.6);

  // ---- crown finial body and details ----
  final List<List<Stop>> crownGrad = <List<Stop>>[for (final double s in sinT) shiftedStops(const <double>[0, 0.1, 0.26, 0.48, 0.72, 0.88, 1], const <int>[0xFF855111, 0xFFD0921F, 0xFFF3C04A, 0xFFFFF0BE, 0xFFD0921F, 0xFF855111, 0xFFFFD36A], 0.085 * s)];

  final VPath capPath = () {
    final P p = P()..m(83.5, 143);
    addArc(p, cx: 120, cy: 143, rx: 36.5, ry: 6.2, start: math.pi, sweep: math.pi, moveToStart: false);
    p.l(154.5, 137.6);
    addArc(p, cx: 120, cy: 137.6, rx: 34.5, ry: 5.8, start: 0, sweep: -math.pi, moveToStart: false);
    p.z();
    return p.build();
  }();
  final VPath capTop = ovalPath(120, 137.6, 34.5, 5.8);
  final List<List<Stop>> capGrad = <List<Stop>>[for (final double s in sinT) shiftedStops(const <double>[0, 0.12, 0.28, 0.5, 0.74, 0.9, 1], const <int>[0xFFF3C04A, 0xFFFFF0BE, 0xFFF3C04A, 0xFFD0921F, 0xFF855111, 0xFF6B3E0B, 0xFFFFD36A], 0.075 * s)];

  final List<Map<String, dynamic>> crownItems = <Map<String, dynamic>>[
    grp('rhi', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 127.5, 20.5, 5.2, math.pi * 0.16, math.pi * 0.68)),
      st('s', M.light, 0.62, 1.6),
    ]),
    grp('ghi', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 116.0, 29.0, 6.2, math.pi * 0.1, math.pi * 0.8)),
      st('s', M.light, 0.48, 1.05),
    ]),
    grp('gdk', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 116.0, 29.0, 6.2, math.pi * 0.06, math.pi * 0.88)),
      st('s', M.deep, 0.42, 1.3),
    ]),
    grp('lip', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 76, 29.5, 5.6, math.pi * 0.1, math.pi * 0.8)),
      st('s', M.spec, 0.55, 1.15),
    ]),
    grp('rbhi', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 76, 28.2, 4.8, math.pi * 1.08, math.pi * 0.84)),
      st('s', M.mid, 0.7, 1.1),
    ]),
    grp('rimOl', <Map<String, dynamic>>[
      shStatic('p', rimOval),
      st('s', M.deep, 0.92, 1.35, join: 2),
    ]),
    grp('rimIn', <Map<String, dynamic>>[
      shStatic('p', rimOval),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0xFF2A1806), Stop(0.55, 0xFF3A2208), Stop(1, 0xFF1A0E05)],
        const <double>[120, 70.4],
        const <double>[120, 81.6],
      ),
    ]),
    grp('rhiL', <Map<String, dynamic>>[
      shStatic('p', cubicPath(const <double>[98.5, 125.5], const <List<double>>[
        <double>[99.2, 120.0, 97.0, 116.0, 94.6, 110.5],
        <double>[90.2, 100.5, 86.2, 92.5, 87.0, 84.5],
      ])),
      st('s', M.spec, 0.75, 1.9),
    ]),
    grp('rhiR', <Map<String, dynamic>>[
      shStatic('p', cubicPath(const <double>[141.5, 125.5], const <List<double>>[
        <double>[140.8, 120.0, 143.0, 116.0, 145.4, 110.5],
        <double>[149.8, 100.5, 153.8, 92.5, 153.0, 84.5],
      ])),
      st('s', M.reflect, 0.55, 1.5),
    ]),
    grp('body', <Map<String, dynamic>>[
      shStatic('p', crownBody),
      st('s', M.deep, 0.95, 1.35, join: 2),
      gfAnim('g', tf, crownGrad, const <double>[84, 98], const <double>[156, 98]),
    ]),
  ];

  // ---- neck knop ----
  final List<Map<String, dynamic>> neckItems = <Map<String, dynamic>>[
    grp('nkHi', <Map<String, dynamic>>[
      elShape('c', 114.8, 130.2, 3.2, 1.6),
      fl('f', M.spec, 0.7),
    ]),
    grp('nk', <Map<String, dynamic>>[
      elShape('e', 120, 132.5, 12.5, 6.8),
      st('s', M.deep, 0.95, 1.3, join: 2),
      gfStatic(
        'g',
        <Stop>[Stop(0, M.spec), Stop(0.26, M.light), Stop(0.55, M.mid), Stop(0.82, M.shadow), Stop(1, M.deep)],
        const <double>[109, 127],
        const <double>[132, 139],
      ),
    ]),
  ];

  // ---- gold cap on the box ----
  final List<Map<String, dynamic>> capItems = <Map<String, dynamic>>[
    grp('capTopHi', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 137.6, 32.5, 5.0, math.pi * 1.05, math.pi * 0.7)),
      st('s', M.spec, 0.75, 1.4),
    ]),
    grp('capTopOl', <Map<String, dynamic>>[
      shStatic('p', capTop),
      st('s', M.deep, 0.85, 1.1, join: 2),
    ]),
    grp('capTop', <Map<String, dynamic>>[
      shStatic('p', capTop),
      gfStatic(
        'g',
        <Stop>[Stop(0, M.spec), Stop(0.3, M.light), Stop(0.62, M.mid), Stop(1, M.shadow)],
        const <double>[92, 133],
        const <double>[150, 143],
      ),
    ]),
    grp('capHi', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, 143, 34.8, 5.5, math.pi * 0.16, math.pi * 0.55)),
      st('s', M.spec, 0.72, 1.7),
    ]),
    grp('capOl', <Map<String, dynamic>>[
      shStatic('p', capPath),
      st('s', M.deep, 0.95, 1.35, join: 2),
    ]),
    grp('cap', <Map<String, dynamic>>[
      shStatic('p', capPath),
      gfAnim('g', tf, capGrad, const <double>[82, 142], const <double>[158, 142]),
    ]),
  ];

  // ---- box faces ----
  final List<double> woodPos = <double>[0, 0.14, 0.32, 0.56, 0.8, 1];
  const List<int> woodCols = <int>[0xFFB5552F, 0xFF8E3520, 0xFF6B2515, 0xFF4E1A10, 0xFF36110B, 0xFF2A0D09];
  final List<List<Stop>> frontGrad = <List<Stop>>[for (final double s in sinT) shiftedStops(woodPos, woodCols, 0.07 * s)];
  final List<List<Stop>> plFrontGrad = <List<Stop>>[for (final double s in sinT) shiftedStops(woodPos, const <int>[0xFF7E2F1C, 0xFF642314, 0xFF4C190F, 0xFF38110B, 0xFF2A0C08, 0xFF220907], 0.06 * s)];

  List<VPath> paths(int k, VPath Function(double s, double c) f) => <VPath>[for (int i = 0; i < k; i++) f(sinT[i], cosT[i])];

  final List<Map<String, dynamic>> mainItems = <Map<String, dynamic>>[
    // top face
    grp('mTopOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.top(mainTop, s, c))),
      st('s', _kCDeep, 0.9, 1.15, join: 2),
    ]),
    grp('mTop', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.top(mainTop, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kWLight), Stop(0.5, _kWMid), Stop(1, _kWShadow)], const <double>[88, 138], const <double>[152, 144]),
    ]),
    // bevels
    grp('mBevLOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.frontStrip(-34, -34 + bevel, mainTop, mainBot, s, c))),
      st('s', _kCDeep, 0.9, 1.15, join: 2),
    ]),
    grp('mBevL', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.frontStrip(-34, -34 + bevel, mainTop, mainBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kWHi), Stop(0.35, _kWLight), Stop(0.8, _kWMid), Stop(1, _kWShadow)], const <double>[86, 143], const <double>[91, 226]),
    ]),
    grp('mBevROl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.frontStrip(34 - bevel, 34, mainTop, mainBot, s, c))),
      st('s', _kCDeep, 0.9, 1.15, join: 2),
    ]),
    grp('mBevR', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.frontStrip(34 - bevel, 34, mainTop, mainBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kWShadow), Stop(0.5, _kWDeep), Stop(1, _kWShadow)], const <double>[149, 143], const <double>[154, 226]),
    ]),
    grp('mBevRHi', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          linePath(120 + 33.4 * cosT[i] + 10 * sinT[i], mainTop + 2, 120 + 33.4 * cosT[i] + 10 * sinT[i], mainBot - 2),
      ]),
      st('s', _kWSpec, 0.42, 0.9),
    ]),
    // front face
    grp('mFrontOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.front(mainTop, mainBot, s, c, inset: bevel))),
      st('s', _kCDeep, 0.95, 1.35, join: 2),
    ]),
    grp('mFront', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.front(mainTop, mainBot, s, c, inset: bevel))),
      gfAnim('g', tf, frontGrad, const <double>[86, 145], const <double>[154, 224]),
    ]),
    // sides
    grp('mSideR', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.side(true, mainTop, mainBot, s, c))),
      st('s', _kCDeep, 0.92, 1.2, join: 2),
      gfStatic('g', const <Stop>[Stop(0, _kWShadow), Stop(0.45, _kWDeep), Stop(1, 0xFF220907)], const <double>[152, 145], const <double>[168, 226]),
    ]),
    grp('mSideL', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => mainBox.side(false, mainTop, mainBot, s, c))),
      st('s', _kCDeep, 0.92, 1.2, join: 2),
      gfStatic('g', const <Stop>[Stop(0, _kWShadow), Stop(0.4, _kWMid), Stop(1, _kWLight)], const <double>[70, 145], const <double>[88, 226]),
    ]),
    grp('mSideHi', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          () {
            final double xf = 120 + 34 * cosT[i] + 10 * sinT[i];
            final double xb = 120 + 34 * cosT[i] - 10 * sinT[i];
            final double xo = math.max(xf, xb);
            return linePath(xf + 0.4, mainTop + 1.5, xo - 0.4, mainTop - 4.4);
          }(),
      ]),
      st('s', _kWSpec, 0.45, 1.2),
    ]),
  ];

  final List<Map<String, dynamic>> plinthItems = <Map<String, dynamic>>[
    grp('pTopOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.top(plTop, s, c))),
      st('s', _kCDeep, 0.9, 1.15, join: 2),
    ]),
    grp('pTop', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.top(plTop, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kWSpec), Stop(0.35, _kWHi), Stop(0.72, _kWLight), Stop(1, _kWMid)], const <double>[82, 220], const <double>[158, 227]),
    ]),
    grp('pBevLOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.frontStrip(-37.5, -37.5 + plBevel, plTop, plBot, s, c))),
      st('s', _kCDeep, 0.9, 1.1, join: 2),
    ]),
    grp('pBevL', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.frontStrip(-37.5, -37.5 + plBevel, plTop, plBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kWLight), Stop(0.5, _kWMid), Stop(1, _kWShadow)], const <double>[82, 226], const <double>[86, 235]),
    ]),
    grp('pBevROl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.frontStrip(37.5 - plBevel, 37.5, plTop, plBot, s, c))),
      st('s', _kCDeep, 0.9, 1.1, join: 2),
    ]),
    grp('pBevR', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.frontStrip(37.5 - plBevel, 37.5, plTop, plBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kWDeep), Stop(1, _kWShadow)], const <double>[154, 226], const <double>[158, 235]),
    ]),
    grp('pFrontOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.front(plTop, plBot, s, c, inset: plBevel))),
      st('s', _kCDeep, 0.95, 1.3, join: 2),
    ]),
    grp('pFront', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.front(plTop, plBot, s, c, inset: plBevel))),
      gfAnim('g', tf, plFrontGrad, <double>[82, 226], <double>[158, 235]),
    ]),
    grp('pSideR', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.side(true, plTop, plBot, s, c))),
      st('s', _kCDeep, 0.92, 1.2, join: 2),
      gfStatic('g', const <Stop>[Stop(0, _kWDeep), Stop(1, 0xFF200806)], const <double>[156, 226], const <double>[172, 235]),
    ]),
    grp('pSideL', <Map<String, dynamic>>[
      shAnim('p', tf, paths(nK, (s, c) => plinth.side(false, plTop, plBot, s, c))),
      st('s', _kCDeep, 0.92, 1.2, join: 2),
      gfStatic('g', const <Stop>[Stop(0, _kWMid), Stop(1, _kWLight)], const <double>[68, 226], const <double>[84, 235]),
    ]),
    grp('pSideHi', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          () {
            final double xf = 120 + 37.5 * cosT[i] + 13 * sinT[i];
            final double xb = 120 + 37.5 * cosT[i] - 13 * sinT[i];
            final double xo = math.max(xf, xb);
            return linePath(xf + 0.4, plTop + 1.2, xo - 0.4, plTop - 5.3);
          }(),
      ]),
      st('s', _kWSpec, 0.45, 1.15),
    ]),
  ];

  final Map<String, dynamic> objectLayer = layer(
    ind: 4,
    nm: 'object',
    parent: 24,
    shapes: <Map<String, dynamic>>[
      ...crownItems,
      ...neckItems,
      ...capItems,
      ...mainItems,
      ...plinthItems,
    ],
  );

  // ---- front face decals: grain, sheen and gold plaque ----
  final List<Map<String, dynamic>> grainItems = <Map<String, dynamic>>[];
  for (int i = 0; i < 7; i++) {
    final double x = -24.0 + i * 8.0;
    final double dx = (i.isEven ? 1.5 : -1.5);
    grainItems.add(grp('gr$i', <Map<String, dynamic>>[
      shStatic('p', cubicPath(<double>[x, 150], <List<double>>[
        <double>[x + dx + 1.4, 168, x + dx - 1.4, 188, x + dx * 0.6, 204],
        <double>[x + dx * 0.6 + 1.0, 214, x + dx * 0.2, 220, x + dx * 0.3, 224],
      ])),
      st('s', _kWDeep, 0.22 + (i % 3) * 0.05, 1.0 + (i % 2) * 0.25, cap: 2),
    ]));
  }
  grainItems.add(grp('grHiA', <Map<String, dynamic>>[
    shStatic('p', cubicPath(const <double>[-17, 152], const <List<double>>[
      <double>[-14.5, 172, -16.5, 196, -15, 222],
    ])),
    st('s', _kWHi, 0.20, 1.5, cap: 2),
  ]));
  grainItems.add(grp('grHiB', <Map<String, dynamic>>[
    shStatic('p', cubicPath(const <double>[9, 152], const <List<double>>[
      <double>[11.5, 170, 9.0, 192, 10.5, 214],
    ])),
    st('s', _kWHi, 0.15, 1.3, cap: 2),
  ]));

  final List<Map<String, dynamic>> sheenItems = <Map<String, dynamic>>[
    grp('sheenB', <Map<String, dynamic>>[
      rectShape('r', 15.0, 184, 9, 74, 4.5),
      gfStatic(
        'g',
        const <Stop>[Stop(0, _kWSpec, 0), Stop(0.5, _kWSpec, 0.14), Stop(1, _kWSpec, 0)],
        const <double>[10.5, 0],
        const <double>[19.5, 0],
      ),
    ]),
    grp('sheenA', <Map<String, dynamic>>[
      rectShape('r', -21.0, 185, 11, 76, 5.5),
      gfStatic(
        'g',
        const <Stop>[Stop(0, _kWSpec, 0), Stop(0.45, _kWSpec, 0.30), Stop(1, _kWSpec, 0)],
        const <double>[-26.5, 0],
        const <double>[-15.5, 0],
      ),
    ]),
  ];

  final List<VPath> emblem = cupEmblemShapes();
  const double emS = 0.62;
  const double emDx = 0, emDy = -0.6;
  Map<String, dynamic> emblemCopy(String nm, double dx, double dy, int color, double alpha) => grp(
        nm,
        <Map<String, dynamic>>[
          for (int i = 0; i < emblem.length; i++) shStatic('e$i', _xform(emblem[i], emS, emDx + dx, emDy + dy)),
          fl('f', color, alpha),
        ],
      );

  final Map<String, dynamic> plaqueGroup = grp(
    'plaque',
    <Map<String, dynamic>>[
      grp('frameHi', <Map<String, dynamic>>[
        shStatic('l', linePath(-20.5, -14.0, 20.5, -14.0)),
        st('s', M.spec, 0.65, 0.95, cap: 2),
      ]),
      grp('frameHiL', <Map<String, dynamic>>[
        shStatic('l', linePath(-23.2, -11.5, -23.2, 11.5)),
        st('s', M.spec, 0.5, 0.9, cap: 2),
      ]),
      grp('fieldHi', <Map<String, dynamic>>[
        shStatic('l', linePath(-17.5, -10.6, 17.5, -10.6)),
        st('s', M.light, 0.55, 0.7, cap: 2),
      ]),
      grp('fieldOl', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 41.5, 23.5, 2.0)),
        st('s', M.deep, 0.62, 1.0, join: 2),
      ]),
      grp('gemL', <Map<String, dynamic>>[
        shStatic('p', diamondPath(2.3)),
        st('s', M.deep, 0.55, 0.65, join: 2),
        gfStatic('g', <Stop>[Stop(0, M.spec), Stop(0.5, M.light), Stop(1, M.mid)], const <double>[-2, -2], const <double>[2, 2]),
      ], tr: tr(p: st2(-15.2, -0.4))),
      grp('gemR', <Map<String, dynamic>>[
        shStatic('p', diamondPath(2.3)),
        st('s', M.deep, 0.55, 0.65, join: 2),
        gfStatic('g', <Stop>[Stop(0, M.spec), Stop(0.5, M.light), Stop(1, M.mid)], const <double>[-2, -2], const <double>[2, 2]),
      ], tr: tr(p: st2(15.2, -0.4))),
      grp('baseSh', <Map<String, dynamic>>[
        shStatic('l', linePath(-8.5, 8.6, 8.5, 8.6)),
        st('s', M.deep, 0.55, 1.0, cap: 2),
      ]),
      grp('baseHi', <Map<String, dynamic>>[
        shStatic('l', linePath(-8.5, 9.6, 8.5, 9.6)),
        st('s', M.spec, 0.45, 0.7, cap: 2),
      ]),
      grp('crown', <Map<String, dynamic>>[
        for (int i = 0; i < emblem.length; i++) shStatic('e$i', _xform(emblem[i], emS, emDx, emDy)),
        st('s', M.deep, 0.6, 0.7, join: 2),
        gfStatic(
          'g',
          <Stop>[Stop(0, M.spec), Stop(0.3, M.light), Stop(0.68, M.mid), Stop(1, M.shadow)],
          const <double>[-12, -10],
          const <double>[12, 8],
        ),
      ]),
      emblemCopy('crownSpec', -0.55, -0.6, M.spec, 0.7),
      emblemCopy('crownShade', 0.8, 0.9, M.deep, 0.55),
      grp('field', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 41.5, 23.5, 2.0)),
        gfStatic(
          'g',
          <Stop>[Stop(0, M.mid), Stop(0.3, M.light), Stop(0.62, M.mid), Stop(1, M.shadow)],
          const <double>[-20, -11],
          const <double>[20, 12],
        ),
      ]),
      grp('frameOl', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 50, 32, 3.5)),
        st('s', M.deep, 0.95, 1.3, join: 2),
      ]),
      grp('frame', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 50, 32, 3.5)),
        gfStatic(
          'g',
          <Stop>[Stop(0, M.spec), Stop(0.2, M.light), Stop(0.5, M.mid), Stop(0.8, M.shadow), Stop(1, M.reflect)],
          const <double>[-24, -15],
          const <double>[24, 16],
        ),
      ]),
      grp('drop', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 1.5, 50, 32, 3.5)),
        fl('f', _kCDeep, 0.45),
      ]),
    ],
    tr: tr(
      p: anim2(tf, <double>[for (final double s in sinT) 10 * s], <double>[for (int i = 0; i < nK; i++) 178.0]),
    ),
  );

  final Map<String, dynamic> frontLayer = layer(
    ind: 5,
    nm: 'front-detail',
    parent: 24,
    shapes: <Map<String, dynamic>>[
      grp(
        'front',
        <Map<String, dynamic>>[
          plaqueGroup,
          grp('sheen', sheenItems),
          grp('grain', grainItems),
        ],
        tr: tr(
          p: anim2(tf, <double>[for (final double s in sinT) 120 + 10 * s], zeros),
          s: anim2(tf, <double>[for (final double c in cosT) 100 * c], hundreds),
        ),
      ),
    ],
  );

  // ---- openwork crown lattice (dark interior plus gold ribs) ----
  final List<Map<String, dynamic>> latticeItems = <Map<String, dynamic>>[];
  latticeItems.add(grp('winOl', <Map<String, dynamic>>[
    shStatic('p', _crownWindowPath(0)),
    st('s', M.deep, 0.92, 1.25, join: 2),
  ]));
  for (final double x in <double>[-15.5, -5.2, 5.2, 15.5]) {
    for (final double y in <double>[96.9, 109.9]) {
      latticeItems.add(grp('beadi$x$y', <Map<String, dynamic>>[
        elShape('c', x - 0.25, y - 0.3, 1.1, 1.1),
        gfStatic('g', <Stop>[Stop(0, M.spec), Stop(0.55, M.light), Stop(1, M.mid)], <double>[x - 1.2, y - 1.2], <double>[x + 1.2, y + 1.2], radial: true),
      ]));
      latticeItems.add(grp('bead$x$y', <Map<String, dynamic>>[
        elShape('c', x, y, 1.7, 1.7),
        fl('f', M.deep, 0.92),
      ]));
    }
  }
  for (final double y in <double>[95.5, 108.5]) {
    final VPath band = cubicPath(<double>[-21.5, y - 2.6], <List<double>>[
      <double>[-11.0, y + 1.4, 11.0, y + 1.4, 21.5, y - 2.6],
    ]);
    latticeItems.add(grp('band$y', <Map<String, dynamic>>[
      shStatic('p', band),
      st('s', M.spec, 0.55, 0.75),
      st('s', M.mid, 0.98, 2.1),
      st('s', M.deep, 0.92, 3.5),
    ]));
  }
  for (final double x in <double>[-15.5, -5.2, 5.2, 15.5]) {
    final VPath rib = cubicPath(<double>[x * 0.78, 85.2], <List<double>>[
      <double>[x * 0.96, 92.0, x, 97.0, x, 102.0],
      <double>[x, 108.0, x * 0.96, 113.0, x * 0.78, 119.8],
    ]);
    latticeItems.add(grp('rib$x', <Map<String, dynamic>>[
      shStatic('p', rib),
      st('s', M.spec, 0.6, 0.75),
      st('s', M.mid, 0.98, 2.1),
      st('s', M.deep, 0.92, 3.5),
    ]));
  }
  latticeItems.add(grp('botLi', <Map<String, dynamic>>[
    shStatic('p', arcPath(0, 102, 22.2, 17.4, math.pi * 0.24, math.pi * 0.52)),
    st('s', M.light, 0.5, 1.2),
  ]));
  latticeItems.add(grp('topSh', <Map<String, dynamic>>[
    shStatic('p', cubicPath(const <double>[-21, 92.5], const <List<double>>[
      <double>[-16, 86.8, -8, 85.2, 0, 85.2],
      <double>[8, 85.2, 16, 86.8, 21, 92.5],
    ])),
    st('s', 0xFF070302, 0.55, 4.0, cap: 2),
  ]));
  latticeItems.add(grp('winIn', <Map<String, dynamic>>[
    shStatic('p', _crownWindowPath(0)),
    gfStatic(
      'g',
      const <Stop>[Stop(0, 0xFF140B06), Stop(0.5, 0xFF1C1008), Stop(0.84, 0xFF352008), Stop(1, 0xFF57350A)],
      const <double>[0, 83.5],
      const <double>[0, 121.5],
    ),
  ]));
  final Map<String, dynamic> latticeLayer = layer(
    ind: 6,
    nm: 'crown-lattice',
    parent: 24,
    shapes: <Map<String, dynamic>>[
      grp(
        'lattice',
        latticeItems,
        tr: tr(
          p: anim2(tf, <double>[for (final double s in sinT) 120 + 11 * s], zeros),
          s: anim2(tf, <double>[for (final double c in cosT) 100 * c], hundreds),
        ),
      ),
    ],
  );

  // ---- crown points: back behind the body, front in front ----
  final List<Map<String, dynamic>> backPoints = <Map<String, dynamic>>[
    _crownPoint(nm: 'p180', aDeg: 180, h: 25, w: 8.4, back: true, M: M, turn: turn),
    _crownPoint(nm: 'p135', aDeg: 135, h: 23, w: 8.0, back: true, M: M, turn: turn),
    _crownPoint(nm: 'pm135', aDeg: -135, h: 23, w: 8.0, back: true, M: M, turn: turn),
  ];
  final List<Map<String, dynamic>> frontPoints = <Map<String, dynamic>>[
    _crownPoint(nm: 'pm90', aDeg: -90, h: 21, w: 7.6, back: false, M: M, turn: turn),
    _crownPoint(nm: 'p90', aDeg: 90, h: 21, w: 7.6, back: false, M: M, turn: turn),
    _crownPoint(nm: 'pm45', aDeg: -45, h: 23, w: 8.0, back: false, M: M, turn: turn),
    _crownPoint(nm: 'p45', aDeg: 45, h: 23, w: 8.0, back: false, M: M, turn: turn),
    _crownPoint(nm: 'p0', aDeg: 0, h: 25, w: 8.4, back: false, M: M, turn: turn),
  ];
  final Map<String, dynamic> backLayer = layer(ind: 3, nm: 'crown-back', parent: 24, shapes: backPoints);
  final Map<String, dynamic> pointsLayer = layer(ind: 7, nm: 'crown-points', parent: 24, shapes: frontPoints);

  // ---- glint masks (rest silhouettes) ----
  final VPath columnMask = poly(const <List<double>>[
    <double>[82, 234.5],
    <double>[158, 234.5],
    <double>[158, 223.5],
    <double>[154, 223.5],
    <double>[154, 145],
    <double>[158, 145],
    <double>[158, 136.5],
    <double>[82, 136.5],
    <double>[82, 145],
    <double>[86, 145],
    <double>[86, 223.5],
    <double>[82, 223.5],
  ]);

  return lottieDocument(nm: 'column-crown', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: M, style: CelebrateStyle.cup, parent: 24),
    buildGlintLayer(ind: 1, nm: 'glint', parent: 24, masks: <VPath>[columnMask, crownBody]),
    pointsLayer,
    latticeLayer,
    frontLayer,
    objectLayer,
    backLayer,
    buildBaseTopLayer(ind: 20, parent: 24, metal: M, pips: 1, turn: turn, style: PlaqueStyle.medal, geometry: geom),
    ...buildBaseBodyLayers(bodyInd: 21, parent: 24, metal: M, turn: turn, style: PlaqueStyle.medal, geometry: geom),
    buildShadowLayer(ind: 23, style: CelebrateStyle.cup),
    buildLiftLayer(ind: 24, style: CelebrateStyle.cup),
  ]);
}

// ---------------------------------------------------------------------------
// Matte grey-silver ridged pillar on a clear acrylic mosaic block
// ---------------------------------------------------------------------------

const int _kPContour = 0xFF1B1F21;
const int _kPDeep = 0xFF2B3134;
const int _kPShadow = 0xFF464E52;
const int _kPMid = 0xFF707A7D;
const int _kPLight = 0xFF959FA2;
const int _kPHi = 0xFFB7C0C3;
const int _kPSpec = 0xFFD9E0E3;
const int _kPRefl = 0xFF8B9699;

const List<int> _kTileCols = <int>[
  0xFF48BFA8, 0xFFE0609A, 0xFF4F86E0, 0xFFE8EEF2, 0xFF8A63D8, 0xFF4CC4E6, 0xFFF0CE5A,
  0xFF4CC4E6, 0xFFF0CE5A, 0xFFB94BC4, 0xFF48BFA8, 0xFFE0609A, 0xFF4F86E0, 0xFFE8EEF2,
  0xFF4F86E0, 0xFF8A63D8, 0xFFE0609A, 0xFF7DCB5C, 0xFFF0954A, 0xFF4CC4E6, 0xFF48BFA8,
  0xFFE8EEF2, 0xFF48BFA8, 0xFFF0CE5A, 0xFF4F86E0, 0xFFB94BC4, 0xFFE0609A, 0xFF8A63D8,
];

const double _kRidgeR = 29.0, _kRidgeAmpR = 3.2, _kRidgeAmpY = 3.3, _kRidgeN = 3.0, _kRidgeH = 6.4, _kRidgeEy = 0.16;
const List<double> _kRidgeAlphas = <double>[-80, -34, 34, 80];

double _ridgeRadAt(double aDeg, double theta, double phaseR) => _kRidgeR + _kRidgeAmpR * math.cos(_kRidgeN * (aDeg * kDeg - theta) + phaseR);

double _ridgeYc(double aDeg, double r, double y0, double theta, double phaseY) {
  final double phi = aDeg * kDeg - theta;
  return y0 + _kRidgeAmpY * math.cos(_kRidgeN * phi + phaseY) + _kRidgeEy * r * math.cos(aDeg * kDeg);
}

VPath _ridgePath(double y0, double theta, double phaseR, double phaseY) {
  final List<List<double>> pts = <List<double>>[];
  for (final double a in _kRidgeAlphas) {
    final double r = _ridgeRadAt(a, theta, phaseR);
    pts.add(<double>[120 + r * math.sin(a * kDeg), _ridgeYc(a, r, y0, theta, phaseY) - _kRidgeH]);
  }
  {
    final double r = _ridgeRadAt(90, theta, phaseR);
    pts.add(<double>[120 + r + 4.2, _ridgeYc(90, r, y0, theta, phaseY)]);
  }
  for (final double a in _kRidgeAlphas.reversed) {
    final double r = _ridgeRadAt(a, theta, phaseR);
    pts.add(<double>[120 + r * math.sin(a * kDeg), _ridgeYc(a, r, y0, theta, phaseY) + _kRidgeH]);
  }
  {
    final double r = _ridgeRadAt(-90, theta, phaseR);
    pts.add(<double>[120 - r - 4.2, _ridgeYc(-90, r, y0, theta, phaseY)]);
  }
  return _smoothClosed(pts);
}

VPath _ridgeStroke(double y0, double theta, double phaseR, double phaseY, List<double> alphas, double yOff) {
  final List<List<double>> pts = <List<double>>[];
  for (final double a in alphas) {
    final double r = _ridgeRadAt(a, theta, phaseR);
    pts.add(<double>[120 + r * math.sin(a * kDeg), _ridgeYc(a, r, y0, theta, phaseY) + yOff]);
  }
  return _smoothOpen(pts);
}

Map<String, dynamic> buildPillarRidged(bool tall) {
  const Metal M = kSilver;
  final TurnTrack turn = TurnTrack.standard;
  final List<double> tf = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  final List<double> theta = turn.yaw;
  final int nK = tf.length;
  final List<double> zeros = _zeros(nK);
  final List<double> hundreds = _hundreds(nK);
  final BaseGeometry geom = BaseGeometry.turned();
  final double clusterTop = tall ? 26.0 : 86.0;
  final double shaftTop = tall ? 78.0 : 134.0;
  const double shaftBot = 185.75;
  const double blockTop = 189.5, blockBot = 233.8;
  const _TurnBox shaftBox = _TurnBox(28, 12, 0.25);
  const _TurnBox blockBox = _TurnBox(40, 27, 0.25);
  const double bevel = 4.0;

  List<VPath> paths(VPath Function(double s, double c) f) => <VPath>[for (int i = 0; i < nK; i++) f(sinT[i], cosT[i])];

  // ---- ridge cluster (layer 3) ----
  final List<double> ridgeCenters = <double>[clusterTop + 10.5, clusterTop + 24.1, clusterTop + 37.7, clusterTop + 52.2];
  final List<Map<String, dynamic>> ridgeItems = <Map<String, dynamic>>[];
  for (int i = 3; i >= 0; i--) {
    final double y0 = ridgeCenters[i];
    final double phaseR = 0.9 + i * 0.9;
    final double phaseY = 0.5 + i * 0.95;
    final List<VPath> rp = <VPath>[for (int k = 0; k < nK; k++) _ridgePath(y0, theta[k], phaseR, phaseY)];
    final List<VPath> hi = <VPath>[for (int k = 0; k < nK; k++) _ridgeStroke(y0, theta[k], phaseR, phaseY, const <double>[-74, -40, -6, 26], -_kRidgeH * 0.32)];
    final List<VPath> sh = <VPath>[for (int k = 0; k < nK; k++) _ridgeStroke(y0, theta[k], phaseR, phaseY, const <double>[-68, -22, 24, 68], _kRidgeH - 1.4)];
    ridgeItems.add(grp('ridge$i', <Map<String, dynamic>>[
      grp('hi$i', <Map<String, dynamic>>[
        shAnim('p', tf, hi),
        st('s', _kPHi, 0.52, 1.9),
      ]),
      grp('sh$i', <Map<String, dynamic>>[
        shAnim('p', tf, sh),
        st('s', _kPDeep, 0.78, 2.8),
      ]),
      grp('rf$i', <Map<String, dynamic>>[
        shAnim('p', tf, rp),
        st('s', _kPContour, 0.92, 1.35, join: 2),
        gfStatic(
          'g',
          const <Stop>[Stop(0, _kPHi), Stop(0.2, _kPLight), Stop(0.48, _kPMid), Stop(0.78, _kPShadow), Stop(1, _kPDeep)],
          <double>[82, y0 - 11],
          <double>[158, y0 + 11],
        ),
      ]),
    ]));
  }
  final List<Map<String, dynamic>> capItems = <Map<String, dynamic>>[
    grp('capHi', <Map<String, dynamic>>[
      shStatic('p', arcPath(120, clusterTop + 6.0, 27.4, 4.6, math.pi * 1.05, math.pi * 0.72)),
      st('s', _kPSpec, 0.85, 1.5),
    ]),
    grp('capIn', <Map<String, dynamic>>[
      elShape('e', 120, clusterTop + 6.1, 25.6, 3.8),
      st('s', _kPDeep, 0.35, 0.85, cap: 1, join: 1),
    ]),
    grp('capOl', <Map<String, dynamic>>[
      elShape('e', 120, clusterTop + 6.0, 29, 5.4),
      st('s', _kPContour, 0.92, 1.3, cap: 1, join: 1),
    ]),
    grp('cap', <Map<String, dynamic>>[
      elShape('e', 120, clusterTop + 6.0, 29, 5.4),
      gfStatic(
        'g',
        const <Stop>[Stop(0, _kPSpec), Stop(0.24, _kPHi), Stop(0.52, _kPLight), Stop(0.8, _kPShadow), Stop(1, _kPDeep)],
        <double>[91, clusterTop + 0.5],
        <double>[149, clusterTop + 11.5],
      ),
    ]),
  ];
  final Map<String, dynamic> ridgesLayer = layer(
    ind: 3,
    nm: 'ridges',
    parent: 24,
    shapes: <Map<String, dynamic>>[...capItems, ...ridgeItems],
  );

  // ---- shaft and acrylic block (layer 4) ----
  final List<List<Stop>> shaftGrad = <List<Stop>>[
    for (final double s in sinT)
      shiftedStops(
        const <double>[0, 0.16, 0.38, 0.62, 0.84, 1],
        const <int>[_kPLight, _kPHi, _kPLight, _kPMid, _kPShadow, _kPDeep],
        0.07 * s,
      ),
  ];

  final List<Map<String, dynamic>> shaftItems = <Map<String, dynamic>>[
    grp('sCornerHi', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          linePath(120 - 27.4 * cosT[i] + 12 * sinT[i], shaftTop + 2, 120 - 27.4 * cosT[i] + 12 * sinT[i], shaftBot - 2),
      ]),
      st('s', _kPSpec, 0.7, 1.15),
    ]),
    grp('sCornerLo', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          linePath(120 + 27.4 * cosT[i] + 12 * sinT[i], shaftTop + 2, 120 + 27.4 * cosT[i] + 12 * sinT[i], shaftBot - 2),
      ]),
      st('s', _kPRefl, 0.45, 0.95),
    ]),
    grp('sBevLOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.frontStrip(-28, -28 + bevel, shaftTop, shaftBot, s, c))),
      st('s', _kPContour, 0.85, 1.1, join: 2),
    ]),
    grp('sBevL', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.frontStrip(-28, -28 + bevel, shaftTop, shaftBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kPHi), Stop(0.4, _kPLight), Stop(1, _kPMid)], <double>[88, shaftTop], <double>[93, shaftBot]),
    ]),
    grp('sBevROl', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.frontStrip(28 - bevel, 28, shaftTop, shaftBot, s, c))),
      st('s', _kPContour, 0.85, 1.1, join: 2),
    ]),
    grp('sBevR', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.frontStrip(28 - bevel, 28, shaftTop, shaftBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kPShadow), Stop(0.5, _kPDeep), Stop(1, _kPShadow)], <double>[147, shaftTop], <double>[152, shaftBot]),
    ]),
    grp('sShade', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.front(shaftTop, shaftBot, s, c, inset: bevel))),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0xFFFFFFFF, 0.16), Stop(0.1, 0xFFFFFFFF, 0.05), Stop(0.26, 0xFFFFFFFF, 0.0), Stop(0.66, _kPDeep, 0.0), Stop(0.9, _kPDeep, 0.26), Stop(1, _kPDeep, 0.44)],
        <double>[120, shaftTop],
        <double>[120, shaftBot],
      ),
    ]),
    grp('sFrontOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.front(shaftTop, shaftBot, s, c, inset: bevel))),
      st('s', _kPContour, 0.95, 1.35, join: 2),
    ]),
    grp('sFront', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.front(shaftTop, shaftBot, s, c, inset: bevel))),
      gfAnim('g', tf, shaftGrad, <double>[92, shaftTop], <double>[148, shaftBot]),
    ]),
    grp('sTopOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.top(shaftTop, s, c))),
      st('s', _kPContour, 0.9, 1.2, join: 2),
    ]),
    grp('sTop', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.top(shaftTop, s, c))),
      gfStatic('g', const <Stop>[Stop(0, _kPHi), Stop(0.5, _kPLight), Stop(1, _kPMid)], <double>[94, shaftTop - 6], <double>[146, shaftTop]),
    ]),
    grp('sSideR', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.side(true, shaftTop, shaftBot, s, c))),
      st('s', _kPContour, 0.92, 1.2, join: 2),
      gfStatic('g', const <Stop>[Stop(0, _kPShadow), Stop(0.45, _kPDeep), Stop(1, 0xFF252A2E)], const <double>[134, 0], const <double>[154, 0]),
    ]),
    grp('sSideL', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => shaftBox.side(false, shaftTop, shaftBot, s, c))),
      st('s', _kPContour, 0.92, 1.2, join: 2),
      gfStatic('g', const <Stop>[Stop(0, _kPLight), Stop(0.45, _kPMid), Stop(1, _kPShadow)], const <double>[86, 0], const <double>[106, 0]),
    ]),
    grp('sSideHi', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          () {
            final double xf = 120 - 28 * cosT[i] + 12 * sinT[i];
            final double xb = 120 - 28 * cosT[i] - 12 * sinT[i];
            final double xo = math.min(xf, xb);
            return linePath(xf - 0.4, shaftTop + 1.5, xo + 0.4, shaftTop - 4.5);
          }(),
      ]),
      st('s', _kPSpec, 0.5, 1.2),
    ]),
  ];

  // acrylic edge strips on the block front
  final List<Map<String, dynamic>> edgeItems = <Map<String, dynamic>>[
    grp('eL', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.frontStrip(-40, -36.2, blockTop, blockBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, 0xFFFFFFFF, 0.62), Stop(0.5, 0xFFFFFFFF, 0.34), Stop(1, 0xFFFFFF, 0.18)], const <double>[0, blockTop], const <double>[0, blockBot]),
    ]),
    grp('eR', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.frontStrip(36.2, 40, blockTop, blockBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, 0xFFFFFFFF, 0.34), Stop(1, 0xFFFFFF, 0.12)], const <double>[0, blockTop], const <double>[0, blockBot]),
    ]),
    grp('eT', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.frontStrip(-40, 40, blockTop, blockTop + 3.2, s, c))),
      gfStatic('g', const <Stop>[Stop(0, 0xFFFFFFFF, 0.52), Stop(1, 0xFFFFFF, 0.16)], const <double>[0, blockTop], const <double>[0, blockTop + 3.2]),
    ]),
    grp('eB', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.frontStrip(-40, 40, blockBot - 3.4, blockBot, s, c))),
      gfStatic('g', const <Stop>[Stop(0, 0xFFDDF2F8, 0.45), Stop(1, 0xFF9CC7D6, 0.25)], const <double>[0, blockBot - 3.4], const <double>[0, blockBot]),
    ]),
  ];

  // mosaic decal inside the block
  final List<Map<String, dynamic>> mosaicItems = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> tileItems = <Map<String, dynamic>>[];
  const double mx0 = -35.2, my0 = 193.9;
  const double cw = 70.4 / 7, chh = 36.2 / 4, tw = cw - 1.25, th = chh - 1.15;
  for (int r = 0; r < 4; r++) {
    for (int c = 0; c < 7; c++) {
      final int idx = r * 7 + c;
      final int col = _kTileCols[idx];
      final double cx = mx0 + (c + 0.5) * cw;
      final double cy = my0 + (r + 0.5) * chh;
      final double jx = ((idx * 5) % 3 - 1) * 0.22, jy = ((idx * 7) % 3 - 1) * 0.2;
      final double wv = tw - ((idx * 3) % 3) * 0.32, hv = th - ((idx * 2) % 3) * 0.28;
      tileItems.add(grp('t$idx', <Map<String, dynamic>>[
        rectShape('r', cx + jx, cy + jy, wv, hv, 1.1),
        gfStatic(
          'g',
          <Stop>[Stop(0, mixHex(col, 0xFFFFFF, 0.42)), Stop(0.45, col), Stop(1, mixHex(col, 0x000000, 0.32))],
          <double>[cx + jx - 3, cy + jy - 3.6],
          <double>[cx + jx + 3, cy + jy + 3.6],
        ),
      ]));
    }
  }
  mosaicItems.add(grp('streakB', <Map<String, dynamic>>[
    shStatic('p', poly(const <List<double>>[
      <double>[-16, 194.2],
      <double>[-12, 194.2],
      <double>[4, 230.0],
      <double>[0, 230.0],
    ])),
    fl('f', 0xFFFFFF, 0.10),
  ]));
  mosaicItems.add(grp('streakA', <Map<String, dynamic>>[
    shStatic('p', poly(const <List<double>>[
      <double>[-31, 194.2],
      <double>[-22, 194.2],
      <double>[-6, 230.0],
      <double>[-15, 230.0],
    ])),
    fl('f', 0xFFFFFF, 0.15),
  ]));
  mosaicItems.add(grp('glass', <Map<String, dynamic>>[
    rectShape('r', 0, 212.1, 72.0, 37.8, 2.2),
    gfStatic(
      'g',
      const <Stop>[Stop(0, 0xFFFFFF, 0.32), Stop(0.34, 0xFFFFFF, 0.06), Stop(0.68, 0x0A1420, 0.08), Stop(1, 0x06101A, 0.44)],
      const <double>[0, 193.2],
      const <double>[0, 231.0],
    ),
  ]));
  mosaicItems.addAll(tileItems.reversed);
  mosaicItems.add(grp('backOl', <Map<String, dynamic>>[
    rectShape('r', 0, 212.1, 72.8, 38.6, 2.4),
    st('s', 0xFF0D1722, 0.85, 1.0, join: 2),
  ]));
  mosaicItems.add(grp('back', <Map<String, dynamic>>[
    rectShape('r', 0, 212.1, 72.8, 38.6, 2.4),
    gfStatic('g', const <Stop>[Stop(0, 0xFF1C2D42), Stop(0.55, 0xFF101C2B), Stop(1, 0xFF0A131E)], const <double>[0, 192.8], const <double>[0, 231.4]),
  ]));

  final List<Map<String, dynamic>> blockItems = <Map<String, dynamic>>[
    ...edgeItems,
    grp(
      'mosaic',
      mosaicItems,
      tr: tr(
        p: anim2(tf, <double>[for (final double s in sinT) 120 + 26 * s], zeros),
        s: anim2(tf, <double>[for (final double c in cosT) 100 * c], hundreds),
      ),
    ),
    grp('bFrontOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.front(blockTop, blockBot, s, c))),
      st('s', 0xFF13212A, 0.95, 1.4, join: 2),
    ]),
    grp('bFront', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.front(blockTop, blockBot, s, c))),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0xFFC4E0EA), Stop(0.45, 0xFF86B1C2), Stop(1, 0xFF456C7E)],
        const <double>[0, blockTop],
        const <double>[0, blockBot],
      ),
    ]),
    grp('bTopIn', <Map<String, dynamic>>[
      shAnim('p', tf, <VPath>[
        for (int i = 0; i < nK; i++)
          poly(<List<double>>[
            <double>[120 - 37 * cosT[i] - 24 * sinT[i], blockTop - 12.75],
            <double>[120 + 37 * cosT[i] - 24 * sinT[i], blockTop - 12.75],
            <double>[120 + 37 * cosT[i] + 24 * sinT[i], blockTop - 0.75],
            <double>[120 - 37 * cosT[i] + 24 * sinT[i], blockTop - 0.75],
          ]),
      ]),
      st('s', 0xFFFFFFFF, 0.48, 1.0, join: 2),
    ]),
    grp('bContact', <Map<String, dynamic>>[
      elShape('e', 120, 182.75, 30, 7.2),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0x08141E, 0.62), Stop(0.6, 0x08141E, 0.32), Stop(1, 0x08141E, 0.0)],
        const <double>[0, 0],
        const <double>[30, 0],
        radial: true,
      ),
    ]),
    grp('bTopOl', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.top(blockTop, s, c))),
      st('s', 0xFF13212A, 0.95, 1.4, join: 2),
    ]),
    grp('bTop', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.top(blockTop, s, c))),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0xFFEAF6FA, 0.88), Stop(0.4, 0xFFB9DCE8, 0.62), Stop(0.78, 0xFF8FBDCC, 0.56), Stop(1, 0xFF6FA1B4, 0.62)],
        const <double>[79, 176],
        const <double>[162, 189.5],
      ),
    ]),
    grp('bSideR', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.side(true, blockTop, blockBot, s, c))),
      st('s', 0xFF13212A, 0.92, 1.3, join: 2),
      gfStatic('g', const <Stop>[Stop(0, 0xFF8FBBCB), Stop(0.22, 0xFF6C9AAC), Stop(0.55, 0xFF467183), Stop(0.85, 0xFF2E5263), Stop(1, 0xFF3F6A7C)], const <double>[138, 0], const <double>[165, 0]),
    ]),
    grp('bSideL', <Map<String, dynamic>>[
      shAnim('p', tf, paths((s, c) => blockBox.side(false, blockTop, blockBot, s, c))),
      st('s', 0xFF13212A, 0.92, 1.3, join: 2),
      gfStatic('g', const <Stop>[Stop(0, 0xFFB6DAE5), Stop(0.3, 0xFF94C0CF), Stop(0.65, 0xFF6E9AAC), Stop(0.9, 0xFF557F91), Stop(1, 0xFF7FAABB)], const <double>[75, 0], const <double>[102, 0]),
    ]),
  ];

  final Map<String, dynamic> bodyLayer = layer(
    ind: 4,
    nm: 'pillar-body',
    parent: 24,
    shapes: <Map<String, dynamic>>[...shaftItems, ...blockItems],
  );

  final VPath pillarMask = poly(<List<double>>[
    <double>[80, 233.8],
    <double>[160, 233.8],
    <double>[160, 189.5],
    <double>[148, 189.5],
    <double>[148, shaftTop],
    <double>[92, shaftTop],
    <double>[92, 189.5],
    <double>[80, 189.5],
  ]);
  final VPath ridgeMask = ovalPath(120, clusterTop + 29, 37, 29);

  return lottieDocument(nm: tall ? 'pillar-ridged' : 'pillar-ridged-small', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: M, style: CelebrateStyle.cup, parent: 24),
    buildGlintLayer(ind: 1, nm: 'glint', parent: 24, masks: <VPath>[pillarMask, ridgeMask]),
    ridgesLayer,
    bodyLayer,
    buildBaseTopLayer(ind: 20, parent: 24, metal: kGold, pips: 1, turn: turn, style: PlaqueStyle.medal, geometry: geom),
    ...buildBaseBodyLayers(bodyInd: 21, parent: 24, metal: kSilver, turn: turn, style: PlaqueStyle.medal, geometry: geom),
    buildShadowLayer(ind: 23, style: CelebrateStyle.cup),
    buildLiftLayer(ind: 24, style: CelebrateStyle.cup),
  ]);
}
