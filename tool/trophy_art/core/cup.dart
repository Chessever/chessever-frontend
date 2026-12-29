import 'dart:math' as math;

import 'base.dart';
import 'celebrate.dart';
import 'glint.dart';
import 'lottie.dart';
import 'num.dart';
import 'palette.dart';
import 'path.dart';
import 'turn.dart';

// ---------------------------------------------------------------------------
// Cup geometry and builder (ported from the classic cup reference)
// ---------------------------------------------------------------------------

List<double> _projHandle(double dir, double lx, double ly, double sinT, double cosT) {
  final double z = -12.0 * clampd((82.0 - lx) / 60.0, 0.0, 1.0);
  final double dx = dir * (lx - 120.0);
  return <double>[120.0 + dx * cosT + z * sinT, ly];
}

VPath cupHandlePath(double dir, double sinT, double cosT) {
  List<double> p(double x, double y) => _projHandle(dir, x, y, sinT, cosT);
  final P b = P();
  void cubic(double x1, double y1, double x2, double y2, double x3, double y3) {
    final List<double> a = p(x1, y1), q = p(x2, y2), r = p(x3, y3);
    b.c(a[0], a[1], q[0], q[1], r[0], r[1]);
  }

  List<double> s = p(78, 74);
  b.m(s[0], s[1]);
  cubic(52, 61, 30, 66, 22, 84);
  cubic(16, 98, 22, 114, 36, 124);
  cubic(48, 132, 66, 132, 86, 126);
  s = p(86, 117);
  b.l(s[0], s[1]);
  cubic(68, 122, 52, 122, 42, 115);
  cubic(32, 107, 28, 97, 31, 87);
  cubic(35, 75, 50, 72, 78, 83);
  b.z();
  return b.build();
}

VPath _handleCubic(double dir, double sinT, double cosT, List<double> pts) {
  List<double> p(double x, double y) => _projHandle(dir, x, y, sinT, cosT);
  final List<double> a = p(pts[0], pts[1]), c1 = p(pts[2], pts[3]), c2 = p(pts[4], pts[5]), e = p(pts[6], pts[7]);
  final P b = P()
    ..m(a[0], a[1])
    ..c(c1[0], c1[1], c2[0], c2[1], e[0], e[1]);
  return b.build();
}

VPath _handleLine(double dir, double sinT, double cosT, double x1, double y1, double x2, double y2) {
  final List<double> a = _projHandle(dir, x1, y1, sinT, cosT), b = _projHandle(dir, x2, y2, sinT, cosT);
  return linePath(a[0], a[1], b[0], b[1]);
}

VPath cupStemFootPath() {
  final P p = P();
  p.m(104, 217.5);
  p.c(102, 220.8, 94, 223.4, 89, 227);
  p.l(89, 229.5);
  p.c(96, 235.8, 144, 235.8, 151, 229.5);
  p.l(151, 227);
  p.c(146, 223.4, 138, 220.8, 136, 217.5);
  p.z();
  return p.build();
}

VPath cupStemKnopPath() => rrectPath(97, 211, 143, 222.4, 5.7);

VPath cupStemBalusterPath() {
  final P p = P();
  p.m(108.5, 167);
  p.c(111, 171, 113, 176, 113, 184);
  p.c(113, 194, 111, 202, 106, 209);
  p.c(103, 213, 102, 216, 103, 219);
  p.l(137, 219);
  p.c(138, 216, 137, 213, 134, 209);
  p.c(129, 202, 127, 194, 127, 184);
  p.c(127, 176, 129, 171, 131.5, 167);
  p.z();
  return p.build();
}

VPath cupStemNeckPath() => rrectPath(107, 160.6, 133, 169.2, 4.3);

VPath cupStemCollarPath() {
  final P p = P();
  p.m(104, 141);
  p.l(136, 141);
  p.c(141, 144, 145, 148, 145, 153);
  p.c(145, 158, 140, 161.5, 133, 162.5);
  p.l(107, 162.5);
  p.c(100, 161.5, 95, 158, 95, 153);
  p.c(95, 148, 99, 144, 104, 141);
  p.z();
  return p.build();
}

VPath cupBowlPath() {
  final P p = P();
  p.m(56, 56);
  p.c(56, 82, 64, 108, 82, 130);
  p.c(90, 139, 100, 145, 108, 147);
  p.l(132, 147);
  p.c(140, 145, 150, 139, 158, 130);
  p.c(176, 108, 184, 82, 184, 56);
  addArc(p, cx: 120, cy: 56, rx: 64, ry: 14.5, start: 0, sweep: -math.pi, moveToStart: false);
  p.z();
  return p.build();
}

VPath _bowlCubic(double x0, double y0, double x1, double y1, double x2, double y2, double x3, double y3) {
  final P p = P()
    ..m(x0, y0)
    ..c(x1, y1, x2, y2, x3, y3);
  return p.build();
}

List<VPath> cupEmblemShapes() {
  final P body = P();
  body.m(-12.8, 5.8);
  body.l(-15.4, -3.0);
  body.q(-16.4, -8.8, -17.0, -12.0);
  body.q(-12.6, -10.2, -10.8, -3.2);
  body.q(-10.2, -9.2, -8.0, -13.0);
  body.q(-4.6, -9.2, -4.0, -3.2);
  body.q(-2.6, -10.2, 0, -15.0);
  body.q(2.6, -10.2, 4.0, -3.2);
  body.q(4.6, -9.2, 8.0, -13.0);
  body.q(10.2, -9.2, 10.8, -3.2);
  body.q(12.6, -10.2, 17.0, -12.0);
  body.q(16.4, -8.8, 15.4, -3.0);
  body.l(12.8, 5.8);
  body.z();
  return <VPath>[
    body.build(),
    rrectPath(-13, 4.4, 13, 10.9, 2.2),
    ovalPath(-17, -12.5, 1.8, 1.8),
    ovalPath(-8, -13.5, 1.8, 1.8),
    ovalPath(0, -15.5, 2.0, 2.0),
    ovalPath(8, -13.5, 1.8, 1.8),
    ovalPath(17, -12.5, 1.8, 1.8),
  ];
}

Map<String, dynamic> buildCup(String tierName, Metal M, int pipCount) {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> tFrames = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  final List<double> theta = <double>[for (final double t in turn.t) t * kMaxTurn];
  final List<int> mCols = metalColors(M);

  final BaseGeometry baseGeom = BaseGeometry.cup();
  final VPath band = baseGeom.band;
  final VPath foot = cupStemFootPath();
  final VPath knop = cupStemKnopPath();
  final VPath baluster = cupStemBalusterPath();
  final VPath neck = cupStemNeckPath();
  final VPath collar = cupStemCollarPath();
  final VPath bowl = cupBowlPath();
  final VPath rimOval = ovalPath(120, 56, 64, 14.5);
  final VPath innerOval = ovalPath(120, 56.4, 53.5, 10);
  final List<VPath> emblem = cupEmblemShapes();
  final VPath plaqueRrect = rrectCenter(0, 0, 46, 17.4, 6.2);

  final int kTurnKeys = tFrames.length;
  final List<VPath> handleL = <VPath>[for (int i = 0; i < kTurnKeys; i++) cupHandlePath(1, sinT[i], cosT[i])];
  final List<VPath> handleR = <VPath>[for (int i = 0; i < kTurnKeys; i++) cupHandlePath(-1, sinT[i], cosT[i])];
  final List<List<List<VPath>>> handleDeco = <List<List<VPath>>>[];
  for (final double dir in <double>[1, -1]) {
    handleDeco.add(<List<VPath>>[
      <VPath>[for (int i = 0; i < kTurnKeys; i++) _handleCubic(dir, sinT[i], cosT[i], <double>[74, 77.5, 52, 65, 32, 70, 25.2, 86])],
      <VPath>[for (int i = 0; i < kTurnKeys; i++) _handleLine(dir, sinT[i], cosT[i], 22.6, 90, 23.8, 97.5)],
      <VPath>[for (int i = 0; i < kTurnKeys; i++) _handleCubic(dir, sinT[i], cosT[i], <double>[36, 120, 48, 128, 64, 127.5, 80, 123])],
      <VPath>[for (int i = 0; i < kTurnKeys; i++) _handleCubic(dir, sinT[i], cosT[i], <double>[76, 80.5, 52, 74, 36, 80, 33.2, 91])],
    ]);
  }

  final List<double> hs = <double>[for (final double s in sinT) s * 20];
  final List<VPath> streakSpec = <VPath>[
    for (int i = 0; i < kTurnKeys; i++)
      _bowlCubic(87 + hs[i] * 0.9, 68, 82 + hs[i], 88, 86 + hs[i], 108, 99 + hs[i] * 0.7, 130),
  ];
  final List<VPath> streakRefl = <VPath>[
    for (int i = 0; i < kTurnKeys; i++)
      _bowlCubic(161 + hs[i] * 0.9, 74, 166 + hs[i] * 0.9, 91, 163 + hs[i] * 0.8, 107, 151 + hs[i] * 0.7, 124),
  ];
  final List<VPath> streakCore = <VPath>[
    for (int i = 0; i < kTurnKeys; i++)
      _bowlCubic(148 + hs[i] * 0.9, 74, 152 + hs[i] * 0.9, 92, 147 + hs[i] * 0.8, 112, 133 + hs[i] * 0.7, 134),
  ];

  final List<VPath> rimArc1 = <VPath>[for (int i = 0; i < kTurnKeys; i++) arcPath(120, 56, 63, 14, 1.75 + theta[i] * 0.8, 0.88)];
  final List<VPath> rimArc2 = <VPath>[for (int i = 0; i < kTurnKeys; i++) arcPath(120, 56, 63, 14, 0.52 + theta[i] * 0.8, 0.56)];
  final List<VPath> rimArc3 = <VPath>[for (int i = 0; i < kTurnKeys; i++) arcPath(120, 56, 62.2, 13.2, math.pi + 0.25 + theta[i] * 0.8, 0.95)];
  final List<VPath> innerLip = <VPath>[for (int i = 0; i < kTurnKeys; i++) arcPath(120, 56.4, 52.4, 8.9, math.pi * 0.12 + sinT[i] * 0.2, math.pi * 0.5)];

  final List<double> bhs = <double>[for (final double s in sinT) 0.11 * s * 36];
  final List<VPath> balusterHi = <VPath>[
    for (int i = 0; i < kTurnKeys; i++)
      _bowlCubic(116.5 + bhs[i], 173.5, 117.3 + bhs[i], 182, 117.0 + bhs[i], 191, 114.6 + bhs[i] * 0.8, 203.5),
  ];
  final List<VPath> balusterCore = <VPath>[
    for (int i = 0; i < kTurnKeys; i++)
      _bowlCubic(123.8 + bhs[i], 172.5, 123.0 + bhs[i], 184, 123.4 + bhs[i], 197, 126.4 + bhs[i] * 0.8, 207),
  ];

  final List<List<Stop>> stemGrad = <List<Stop>>[
    for (final double s in sinT) shiftedStops(kMetalStops, mCols, 0.11 * s),
  ];
  final List<List<Stop>> bowlGrad = <List<Stop>>[
    for (final double s in sinT) shiftedStops(kMetalStops, mCols, 0.11 * s),
  ];
  final List<List<Stop>> rimGrad = <List<Stop>>[
    for (final double s in sinT) shiftedStops(kMetalStops, mCols, 0.11 * s),
  ];

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(ind: 0, metal: M, style: CelebrateStyle.cup, parent: 12);

  final List<Map<String, dynamic>> metalMatteShapes = <Map<String, dynamic>>[
    matteGroup('m-rim', <Map<String, dynamic>>[shStatic('rim', rimOval)]),
    matteGroup('m-bowl', <Map<String, dynamic>>[shStatic('bowl', bowl)]),
    matteGroup('m-hl', <Map<String, dynamic>>[shStatic('hl', cupHandlePath(1, 0, 1))]),
    matteGroup('m-hr', <Map<String, dynamic>>[shStatic('hr', cupHandlePath(-1, 0, 1))]),
    matteGroup('m-stem', <Map<String, dynamic>>[
      shStatic('foot', foot),
      shStatic('knop', knop),
      shStatic('baluster', baluster),
      shStatic('neck', neck),
      shStatic('collar', collar),
    ]),
    matteGroup('m-band', <Map<String, dynamic>>[shStatic('band', band)]),
    matteGroup('m-plaque', <Map<String, dynamic>>[shStatic('plaque', shifted(plaqueRrect, 120, 245.4))]),
  ];
  final Map<String, dynamic> layerMetalMatte = layer(ind: 2, nm: 'metal-matte', td: 1, parent: 12, shapes: metalMatteShapes);
  final Map<String, dynamic> layerGlint = buildCupGlintLayer(ind: 1, nm: 'glint', parent: 12);

  final List<Map<String, dynamic>> fluteDark = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> fluteLight = <Map<String, dynamic>>[];
  for (int i = -4; i <= 4; i++) {
    final double x = 120 + i * 11.6;
    final double t = clampd((x - 120) / 64.0, -1.0, 1.0);
    final double outerY = 56 + 14.5 * math.sqrt(math.max(0, 1 - t * t));
    final double it = clampd((x - 120) / 53.5, -1.0, 1.0);
    final double innerY = 56.4 + 10.0 * math.sqrt(math.max(0, 1 - it * it));
    fluteDark.add(shStatic('d$i', linePath(x, innerY + 0.6, x, outerY - 1.0)));
    fluteLight.add(shStatic('l$i', linePath(x + 0.9, innerY + 0.6, x + 0.9, outerY - 1.2)));
  }

  final List<Stop> openingStops = <Stop>[
    Stop(0, M.deep),
    Stop(0.42, toward(M.deep, M.shadow, 0.55)),
    Stop(0.78, M.shadow),
    Stop(1, M.mid),
  ];
  final List<double> openSx = <double>[for (final double s in sinT) 120 + (-0.9 + 0.35 * s) * 53.5];
  final List<double> openSy = <double>[for (int i = 0; i < kTurnKeys; i++) 46.4];
  final Map<String, dynamic> openingGrad = gfAnim(
    'og',
    tFrames,
    <List<Stop>>[for (int i = 0; i < kTurnKeys; i++) openingStops],
    const <double>[0, 0],
    const <double>[165.475, 66.4],
    sProp: anim2(tFrames, openSx, openSy),
    staticStops: true,
  );
  final Map<String, dynamic> layerRim = layer(
    ind: 3,
    nm: 'rim',
    parent: 12,
    shapes: <Map<String, dynamic>>[
      grp('rl', <Map<String, dynamic>>[
        shStatic('o', rimOval),
        st('s', M.deep, 0.92, 1.3, join: 2),
      ]),
      grp('th', <Map<String, dynamic>>[
        shStatic('p', arcPath(120, 56, 64, 14.5, math.pi, math.pi)),
        st('s', M.spec, 0.55, 1.15),
      ]),
      grp('a1', <Map<String, dynamic>>[
        shAnim('p', tFrames, rimArc1),
        st('s', M.spec, 0.82, 1.9),
      ]),
      grp('a2', <Map<String, dynamic>>[
        shAnim('p', tFrames, rimArc2),
        st('s', M.reflect, 0.58, 1.45),
      ]),
      grp('a3', <Map<String, dynamic>>[
        shAnim('p', tFrames, rimArc3),
        st('s', M.spec, 0.70, 1.35),
      ]),
      grp('lip', <Map<String, dynamic>>[
        shAnim('p', tFrames, innerLip),
        st('s', M.spec, 0.62, 1.2),
      ]),
      grp('fh', <Map<String, dynamic>>[...fluteLight, st('s', M.spec, 0.35, 0.65)]),
      grp('fd', <Map<String, dynamic>>[...fluteDark, st('s', M.deep, 0.42, 0.85)]),
      grp('il', <Map<String, dynamic>>[
        shStatic('o', innerOval),
        st('s', M.deep, 0.92, 1.9),
      ]),
      grp(
        'ig',
        <Map<String, dynamic>>[
          elShape('c', 0, 0, 50, 50),
          gfStatic('g', <Stop>[Stop(0, M.light, 0.42), Stop(1, M.light, 0.0)], const <double>[0, 0], const <double>[50, 0], radial: true),
        ],
        tr: tr(
          p: anim2(tFrames, <double>[for (final double s in sinT) 134 + 7 * s], <double>[for (int i = 0; i < kTurnKeys; i++) 60.0]),
          s: st2(0.38, 0.096),
        ),
      ),
      grp('in', <Map<String, dynamic>>[
        shStatic('o', innerOval),
        openingGrad,
      ]),
      grp('rf', <Map<String, dynamic>>[
        shStatic('o', rimOval),
        gfAnim('g', tFrames, rimGrad, const <double>[54, 53], const <double>[186, 53]),
      ]),
    ],
  );

  Map<String, dynamic> emblemCopy(String nm, double dx, double dy, int color, double alpha) => grp(
    nm,
    <Map<String, dynamic>>[
      for (int i = 0; i < emblem.length; i++) shStatic('e$i', shifted(emblem[i], dx, dy)),
      fl('f', color, alpha),
    ],
  );
  final Map<String, dynamic> emblemGroup = grp(
    'emblem',
    <Map<String, dynamic>>[
      grp('gl', <Map<String, dynamic>>[
        shStatic('l', linePath(-11.0, 8.7, 11.0, 8.7)),
        st('s', M.spec, 0.55, 0.7),
      ]),
      grp('gd', <Map<String, dynamic>>[
        shStatic('l', linePath(-11.5, 7.7, 11.5, 7.7)),
        st('s', M.deep, 0.52, 0.95),
      ]),
      grp('stones', <Map<String, dynamic>>[
        for (final double x in <double>[-7.4, 0, 7.4])
          grp('s$x', <Map<String, dynamic>>[
            grp('hi', <Map<String, dynamic>>[elShape('c', x - 0.4, 7.2, 0.55, 0.55), fl('f', M.spec, 0.8)]),
            grp('so', <Map<String, dynamic>>[elShape('c', x, 7.6, 1.35, 1.35), fl('f', M.deep, 0.8)]),
          ]),
      ]),
      grp('main', <Map<String, dynamic>>[
        for (int i = 0; i < emblem.length; i++) shStatic('e$i', emblem[i]),
        st('s', M.deep, 0.55, 0.75, join: 2),
        gfStatic(
          'g',
          <Stop>[Stop(0, M.spec), Stop(0.28, M.light), Stop(0.66, M.mid), Stop(1, M.shadow)],
          const <double>[-20, -18],
          const <double>[20, 12],
        ),
      ]),
      emblemCopy('spec', -0.8, -0.9, M.spec, 0.7),
      emblemCopy('shade', 1.25, 1.45, M.deep, 0.58),
    ],
    tr: tr(
      p: anim2(tFrames, <double>[for (final double s in sinT) 120 + 27 * s], <double>[for (int i = 0; i < kTurnKeys; i++) 104.0]),
      s: anim2(tFrames, <double>[for (final double c in cosT) 112 * c], <double>[for (int i = 0; i < kTurnKeys; i++) 112.0]),
    ),
  );

  final List<Stop> depthStops = <Stop>[
    Stop(0, M.deep, 0.0),
    Stop(0.44, M.deep, 0.0),
    Stop(0.78, M.deep, 0.28),
    Stop(1, M.deep, 0.58),
  ];
  final Map<String, dynamic> layerBowlDetails = layer(
    ind: 4,
    nm: 'bowl-details',
    tt: 1,
    parent: 12,
    shapes: <Map<String, dynamic>>[
      emblemGroup,
      grp('fb', <Map<String, dynamic>>[
        shStatic('p', (P()
          ..m(102, 142.6)
          ..q(120, 147.2, 138, 142.6))
            .build()),
        st('s', M.reflect, 0.48, 1.5),
      ]),
      grp('core', <Map<String, dynamic>>[
        shAnim('p', tFrames, streakCore),
        st('t', M.deep, 0.30, 1.35),
        st('k', M.deep, 0.20, 4.6),
      ]),
      grp('refl', <Map<String, dynamic>>[
        shAnim('p', tFrames, streakRefl),
        st('t', M.spec, 0.42, 1.15),
        st('k', M.reflect, 0.44, 3.2),
      ]),
      grp('spec', <Map<String, dynamic>>[
        shAnim('p', tFrames, streakSpec),
        st('t', M.spec, 0.62, 2.1),
        st('k', M.spec, 0.25, 5.6),
      ]),
      grp(
        'glow',
        <Map<String, dynamic>>[
          elShape('c', 0, 0, 50, 50),
          gfStatic('g', <Stop>[Stop(0, M.reflect, 0.46), Stop(1, M.reflect, 0.0)], const <double>[0, 0], const <double>[50, 0], radial: true),
        ],
        tr: tr(
          p: anim2(tFrames, <double>[for (final double s in sinT) 120 + 9 * s], <double>[for (int i = 0; i < kTurnKeys; i++) 143.5]),
          s: st2(0.74, 0.28),
        ),
      ),
      grp('depth', <Map<String, dynamic>>[
        rectShape('r', 120, 93.5, 132, 111),
        gfStatic('g', depthStops, const <double>[120, 38], const <double>[120, 149]),
      ]),
    ],
  );
  final Map<String, dynamic> layerBowlMatte = layer(
    ind: 5,
    nm: 'bowl-matte',
    td: 1,
    parent: 12,
    shapes: <Map<String, dynamic>>[matteGroup('mb', <Map<String, dynamic>>[shStatic('bowl', bowl)])],
  );
  final Map<String, dynamic> layerBowl = layer(
    ind: 6,
    nm: 'bowl',
    parent: 12,
    shapes: <Map<String, dynamic>>[
      grp('bf', <Map<String, dynamic>>[
        shStatic('p', bowl),
        st('s', M.deep, 0.92, 1.3, join: 2),
        gfAnim('g', tFrames, bowlGrad, const <double>[54, 93.5], const <double>[186, 93.5]),
      ]),
    ],
  );

  final List<Map<String, dynamic>> handleGroups = <Map<String, dynamic>>[];
  for (int k = 0; k < 2; k++) {
    final List<VPath> path = k == 0 ? handleL : handleR;
    final List<double> b = boundsOf(path.first);
    final double l = b[0] - 2, t = b[1] - 2, r = b[2] + 2, bt = b[3] + 2;
    final List<List<VPath>> deco = handleDeco[k];
    handleGroups.addAll(<Map<String, dynamic>>[
      grp('h${k}c', <Map<String, dynamic>>[
        shAnim('p', tFrames, deco[3]),
        st('s', M.deep, 0.36, 1.3),
      ]),
      grp('h${k}r', <Map<String, dynamic>>[
        shAnim('p', tFrames, deco[2]),
        st('s', M.reflect, 0.50, 1.6),
      ]),
      grp('h${k}h', <Map<String, dynamic>>[
        shAnim('p', tFrames, deco[1]),
        st('s', M.spec, 0.70, 1.25),
      ]),
      grp('h${k}b', <Map<String, dynamic>>[
        shAnim('p', tFrames, deco[0]),
        st('s', M.spec, 0.78, 2.2),
      ]),
      grp('h$k', <Map<String, dynamic>>[
        shAnim('p', tFrames, path),
        st('s', M.deep, 0.92, 1.25, join: 2),
        gfStatic(
          'g',
          <Stop>[
            Stop(0, M.spec),
            Stop(0.14, M.light),
            Stop(0.30, M.mid),
            Stop(0.48, M.shadow),
            Stop(0.67, M.deep),
            Stop(0.86, M.reflect),
            Stop(1, M.shadow),
          ],
          <double>[l, t],
          <double>[r, bt],
        ),
      ]),
    ]);
  }

  final Map<String, dynamic> layerStemHandles = layer(
    ind: 7,
    nm: 'stem-handles',
    parent: 12,
    shapes: <Map<String, dynamic>>[
      ...handleGroups,
      grp('cl', <Map<String, dynamic>>[
        shStatic('p', quadPath(101.5, 158.0, 120, 163.0, 138.5, 158.0)),
        st('s', M.reflect, 0.5, 0.95),
      ]),
      grp('cg', <Map<String, dynamic>>[
        shStatic('p', quadPath(99.5, 155.0, 120, 160.5, 140.5, 155.0)),
        st('s', M.deep, 0.58, 1.25),
      ]),
      grp('ca', <Map<String, dynamic>>[
        shStatic('p', arcPath(120, 151.5, 22, 7, math.pi * 1.08, math.pi * 0.55)),
        st('s', M.spec, 0.7, 1.7),
      ]),
      grp('nh', <Map<String, dynamic>>[
        shStatic('p', linePath(111, 162.7, 129, 162.7)),
        st('s', M.spec, 0.5, 1.0),
      ]),
      grp('bc', <Map<String, dynamic>>[
        shAnim('p', tFrames, balusterCore),
        st('s', M.deep, 0.38, 1.4),
      ]),
      grp('bh', <Map<String, dynamic>>[
        shAnim('p', tFrames, balusterHi),
        st('s', M.spec, 0.56, 1.7),
      ]),
      grp('kl', <Map<String, dynamic>>[
        shStatic('p', linePath(101, 219.8, 139, 219.8)),
        st('s', M.deep, 0.55, 1.2),
      ]),
      grp('kh', <Map<String, dynamic>>[
        shStatic('l', linePath(102, 213.2, 104.4, 213.2)),
        shStatic('r', linePath(135.6, 213.2, 138, 213.2)),
        st('s', M.spec, 0.6, 1.15),
      ]),
      grp('fr', <Map<String, dynamic>>[
        shStatic('p', arcPath(120, 228.5, 23, 7.5, math.pi * 0.1, math.pi * 0.55)),
        st('s', M.reflect, 0.42, 1.3),
      ]),
      grp('fs', <Map<String, dynamic>>[
        shStatic('p', arcPath(120, 231.5, 25, 7, math.pi * 1.08, math.pi * 0.52)),
        st('s', M.spec, 0.55, 1.25),
      ]),
      grp('sf', <Map<String, dynamic>>[
        shStatic('foot', foot),
        shStatic('knop', knop),
        shStatic('baluster', baluster),
        shStatic('neck', neck),
        shStatic('collar', collar),
        st('s', M.deep, 0.92, 1.15, join: 2),
        gfAnim('g', tFrames, stemGrad, const <double>[93, 188], const <double>[147, 188]),
      ]),
    ],
  );

  final Map<String, dynamic> layerBaseTop = buildBaseTopLayer(
    ind: 8,
    parent: 12,
    metal: M,
    pips: pipCount,
    turn: turn,
    style: PlaqueStyle.cup,
    geometry: baseGeom,
    nm: 'base-top',
  );
  final List<Map<String, dynamic>> baseBodyLayers = buildBaseBodyLayers(
    bodyInd: 9,
    parent: 12,
    metal: M,
    turn: turn,
    style: PlaqueStyle.cup,
    geometry: baseGeom,
    matteInd: 10,
    bodyNm: 'base-body',
    matteNm: 'base-body-matte',
  );

  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 11, style: CelebrateStyle.cup);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 12, style: CelebrateStyle.cup);

  return lottieDocument(
    nm: 'cup-$tierName',
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerMetalMatte,
      layerGlint,
      layerRim,
      layerBowlMatte,
      layerBowlDetails,
      layerBowl,
      layerStemHandles,
      layerBaseTop,
      ...baseBodyLayers,
      layerShadow,
      layerLift,
    ],
  );
}
