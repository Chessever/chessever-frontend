import 'dart:math' as math;

import 'lottie.dart';
import 'palette.dart';
import 'path.dart';
import 'turn.dart';

// ---------------------------------------------------------------------------
// Shared turned wooden base with metal foot band and pip plaque.
// ---------------------------------------------------------------------------

class BaseGeometry {
  const BaseGeometry({
    required this.body,
    required this.band,
    required this.topRx,
    required this.topRy,
    required this.topY,
    required this.topGradS,
    required this.topGradE,
    required this.woodGradS,
    required this.woodGradE,
    required this.bandGradS,
    required this.bandGradE,
  });

  final VPath body;
  final VPath band;
  final double topRx;
  final double topRy;
  final double topY;
  final List<double> topGradS;
  final List<double> topGradE;
  final List<double> woodGradS;
  final List<double> woodGradE;
  final List<double> bandGradS;
  final List<double> bandGradE;

  static BaseGeometry cup() => BaseGeometry(
        body: cupBaseBodyPath(),
        band: cupBandVisiblePath(),
        topRx: 32,
        topRy: 7.52,
        topY: 231,
        topGradS: const <double>[88, 223.48],
        topGradE: const <double>[152, 238.52],
        woodGradS: const <double>[62, 247],
        woodGradE: const <double>[178, 247],
        bandGradS: const <double>[52, 257.5],
        bandGradE: const <double>[188, 257.5],
      );

  static BaseGeometry turned({double topRx = 42}) {
    final double topRy = topRx * 0.235;
    final bool exact = topRx == 42;
    return BaseGeometry(
      body: turnedBaseBodyPath(topRx: topRx),
      band: turnedBaseBandPath(),
      topRx: topRx,
      topRy: topRy,
      topY: 231,
      topGradS: exact ? const <double>[78, 221.1] : <double>[120 - topRx, 231 - topRy],
      topGradE: exact ? const <double>[162, 240.9] : <double>[120 + topRx, 231 + topRy],
      woodGradS: const <double>[74, 0],
      woodGradE: const <double>[190, 0],
      bandGradS: const <double>[58, 0],
      bandGradE: const <double>[182, 0],
    );
  }
}

enum PlaqueStyle { cup, medal }

// ---- cup base geometry (ported from the reference cup) --------------------

double _bandTopY(double x) {
  final double t = (x - 52) / 136;
  return 250.2 + 21.2 * t * (1 - t);
}

List<List<List<double>>> _splitCubic(List<List<double>> p, double t) {
  List<double> l(List<double> a, List<double> b) => <double>[a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
  final List<double> a = l(p[0], p[1]), b = l(p[1], p[2]), c = l(p[2], p[3]);
  final List<double> d = l(a, b), e = l(b, c);
  final List<double> f = l(d, e);
  return <List<List<double>>>[
    <List<double>>[p[0], a, d, f],
    <List<double>>[f, e, c, p[3]],
  ];
}

List<List<List<double>>> _splitQuad(List<List<double>> p, double t) {
  List<double> l(List<double> a, List<double> b) => <double>[a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
  final List<double> a = l(p[0], p[1]), b = l(p[1], p[2]);
  final List<double> c = l(a, b);
  return <List<List<double>>>[
    <List<double>>[p[0], a, c],
    <List<double>>[c, b, p[2]],
  ];
}

List<double> _evalCubic(List<List<double>> p, double t) {
  final double u = 1 - t;
  return <double>[
    u * u * u * p[0][0] + 3 * u * u * t * p[1][0] + 3 * u * t * t * p[2][0] + t * t * t * p[3][0],
    u * u * u * p[0][1] + 3 * u * u * t * p[1][1] + 3 * u * t * t * p[2][1] + t * t * t * p[3][1],
  ];
}

VPath cupBaseBodyPath() {
  final P p = P();
  p.m(88, 231);
  p.c(79, 231.5, 69, 236, 66, 242);
  p.c(63, 246, 61, 250, 62.5, 254);
  p.c(63.5, 257, 68, 258.5, 73, 259.3);
  p.q(120, 264.7, 167, 259.3);
  p.c(172, 258.5, 176.5, 257, 177.5, 254);
  p.c(179, 250, 177, 246, 174, 242);
  p.c(171, 236, 161, 231.5, 152, 231);
  p.z();
  return p.build();
}

VPath cupBandVisiblePath() {
  const List<List<double>> seg2L = <List<double>>[
    <double>[66, 242],
    <double>[63, 246],
    <double>[61, 250],
    <double>[62.5, 254],
  ];
  const List<List<double>> seg3L = <List<double>>[
    <double>[62.5, 254],
    <double>[63.5, 257],
    <double>[68, 258.5],
    <double>[73, 259.3],
  ];
  const List<List<double>> seg2R = <List<double>>[
    <double>[174, 242],
    <double>[177, 246],
    <double>[179, 250],
    <double>[177.5, 254],
  ];
  const List<List<double>> seg3R = <List<double>>[
    <double>[167, 259.3],
    <double>[172, 258.5],
    <double>[176.5, 257],
    <double>[177.5, 254],
  ];
  const List<List<double>> topQ = <List<double>>[
    <double>[52, 250.2],
    <double>[120, 260.8],
    <double>[188, 250.2],
  ];
  const List<List<double>> botQ = <List<double>>[
    <double>[52, 254.4],
    <double>[120, 265.0],
    <double>[188, 254.4],
  ];
  double solve(double Function(double u) f, double lo, double hi) {
    for (int i = 0; i < 60; i++) {
      final double mid = (lo + hi) / 2;
      if (f(mid) > 0) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2;
  }

  final double uL = solve((double u) {
    final List<double> q = _evalCubic(seg2L, u);
    return _bandTopY(q[0]) - q[1];
  }, 0.3, 1.0);
  final List<List<double>> leftTop = _splitCubic(seg2L, uL)[1];
  final List<double> pl = leftTop[0];
  final double tL = (pl[0] - 52) / 136;
  final double tR = 1 - tL;
  final List<List<double>> topRight = _splitQuad(topQ, tL)[1];
  final List<List<double>> topMid = _splitQuad(topRight, (tR - tL) / (1 - tL))[0];
  final double uB = solve((double u) {
    final List<double> q = _evalCubic(seg3L, u);
    return _bandTopY(q[0]) + 4.2 - q[1];
  }, 0.0, 1.0);
  final List<List<double>> leftBot = _splitCubic(seg3L, uB)[0];
  final List<double> pbl = leftBot[3];
  final double tbL = (pbl[0] - 52) / 136;
  final double tbR = 1 - tbL;
  final List<List<double>> botRight = _splitQuad(botQ, tbL)[1];
  final List<List<double>> botMid = _splitQuad(botRight, (tbR - tbL) / (1 - tbL))[0];
  final List<List<double>> botRev = botMid.reversed.toList();
  final List<List<double>> rightTop = _splitCubic(seg2R, uL)[1];
  final List<List<double>> rightBot = _splitCubic(seg3R, uB)[0];
  final List<List<double>> rightBotRev = rightBot.reversed.toList();
  final List<List<double>> leftTopRev = leftTop.reversed.toList();
  final List<List<double>> leftBotRev = leftBot.reversed.toList();
  final P p = P();
  p.m(pl[0], pl[1]);
  p.q(topMid[1][0], topMid[1][1], topMid[2][0], topMid[2][1]);
  p.c(rightTop[1][0], rightTop[1][1], rightTop[2][0], rightTop[2][1], rightTop[3][0], rightTop[3][1]);
  p.c(rightBotRev[1][0], rightBotRev[1][1], rightBotRev[2][0], rightBotRev[2][1], rightBotRev[3][0], rightBotRev[3][1]);
  p.q(botRev[1][0], botRev[1][1], botRev[2][0], botRev[2][1]);
  p.c(leftBotRev[1][0], leftBotRev[1][1], leftBotRev[2][0], leftBotRev[2][1], leftBotRev[3][0], leftBotRev[3][1]);
  p.c(leftTopRev[1][0], leftTopRev[1][1], leftTopRev[2][0], leftTopRev[2][1], leftTopRev[3][0], leftTopRev[3][1]);
  p.z();
  return p.build();
}

// ---- turned base geometry (medal / standard) -------------------------------

VPath _closedNodes(List<VNode> nodes) => VPath(List<VNode>.unmodifiable(nodes), true);

VPath turnedBaseBodyPath({double topRx = 42}) {
  const double kCx = 120;
  const double l1 = kCx - 58, r1 = kCx + 58;
  const double t = 231, sb = 259.3, bc = 264.7;
  final double l0 = kCx - topRx, r0 = kCx + topRx;
  const double qx = (2 / 3) * (kCx - (l1 + 7));
  const double qy = (2 / 3) * (bc - sb);
  final List<VNode> n = <VNode>[];
  VNode v(double x, double y, double ix, double iy, double ox, double oy) {
    final VNode node = VNode(x, y);
    node.ix = ix;
    node.iy = iy;
    node.ox = ox;
    node.oy = oy;
    return node;
  }

  n
    ..add(v(l0, t, 0, 0, -9, 0.5))
    ..add(v(l1, t + 11, 3, -6, -3, 4))
    ..add(v(l1 - 3.5, t + 23, -1.5, -4, 1, 3))
    ..add(v(l1 + 7, sb, -5, -0.8, qx, qy))
    ..add(v(r1 - 7, sb, -qx, qy, 5, -0.8))
    ..add(v(r1 + 3.5, t + 23, -1, 3, 1.5, -4))
    ..add(v(r1, t + 11, 3, 4, -3, -6))
    ..add(v(r0, t, 9, 0.5, 0, 0));
  return _closedNodes(n);
}

VPath turnedBaseBandPath() {
  const double top = 250.2, h = 4.2;
  const double o1 = (2 / 3) * (120 - 52), o2 = (2 / 3) * (120 - 188);
  final List<VNode> n = <VNode>[];
  VNode v(double x, double y, double ix, double iy, double ox, double oy) {
    final VNode node = VNode(x, y);
    node.ix = ix;
    node.iy = iy;
    node.ox = ox;
    node.oy = oy;
    return node;
  }

  n
    ..add(v(52, top, 0, 0, o1, (2 / 3) * 10.6))
    ..add(v(188, top, o2, (2 / 3) * 10.6, 0, h))
    ..add(v(188, top + h, 0, 0, o2, (2 / 3) * 10.6))
    ..add(v(52, top + h, o1, (2 / 3) * 10.6, 0, -h));
  return _closedNodes(n);
}

// ---- plaque with tier pips -------------------------------------------------

Map<String, dynamic> buildPlaqueGroup({
  required Metal metal,
  required int pips,
  required TurnTrack turn,
  PlaqueStyle style = PlaqueStyle.medal,
  MedalPalette? medalPalette,
}) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  if (style == PlaqueStyle.cup) {
    final double spacing = pips == 3 ? 12.4 : 12.8;
    for (int i = 0; i < pips; i++) {
      final double x = (i - (pips - 1) / 2) * spacing;
      items.add(grp('p$i', <Map<String, dynamic>>[
        grp('lip', <Map<String, dynamic>>[
          shStatic('a', arcPath(x + 0.25, 0.8, 3.0, 3.0, 0.25, math.pi * 0.9)),
          st('s', metal.engrLight, 0.92, 1.05),
        ]),
        grp('rim', <Map<String, dynamic>>[
          shStatic('a', arcPath(x - 0.15, 0.3, 3.55, 3.55, math.pi * 1.05, math.pi * 0.75)),
          st('s', metal.deep, 0.7, 0.85),
        ]),
        grp('sock', <Map<String, dynamic>>[
          elShape('c', x, 0.5, 3.85, 3.85),
          fl('f', metal.engrDark, 0.92),
        ]),
      ]));
    }
    items.addAll(<Map<String, dynamic>>[
      grp('ph', <Map<String, dynamic>>[
        shStatic('l', linePath(-18, -6.9, 18, -6.9)),
        st('s', metal.spec, 0.75, 0.9),
      ]),
      grp('pi', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 43, 14.4, 4.7)),
        st('s', metal.deep, 0.35, 0.8, join: 2),
      ]),
      grp('po', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 46, 17.4, 6.2)),
        st('s', metal.deep, 0.95, 1.15, join: 2),
      ]),
      grp('pf', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 46, 17.4, 6.2)),
        gfStatic(
          'g',
          <Stop>[Stop(0, metal.spec), Stop(0.2, metal.light), Stop(0.48, metal.mid), Stop(0.78, metal.shadow), Stop(1, metal.reflect)],
          const <double>[-23, -8.7],
          const <double>[23, 8.7],
        ),
      ]),
      grp('seat', <Map<String, dynamic>>[
        shStatic('r', shifted(rrectCenter(0, 0, 46, 17.4, 6.2), 0, 1.2)),
        fl('f', kWoodGrain, 0.55),
      ]),
    ]);
  } else {
    final MedalPalette p = medalPalette ?? medalPaletteFromMetal(metal);
    final double spacing = pips == 3 ? 12.2 : 12.8;
    final List<Map<String, dynamic>> pipItems = <Map<String, dynamic>>[];
    for (int i = 0; i < pips; i++) {
      final double x = (i - (pips - 1) / 2) * spacing;
      const double y = 0.5;
      pipItems.addAll(<Map<String, dynamic>>[
        grp('pip${i}s', <Map<String, dynamic>>[
          elShape('e', x, y, 4.3, 4.3),
          fl('f', p.engrDark, 0.95),
        ]),
        grp('pip${i}r', <Map<String, dynamic>>[
          elShape('e', x, y, 3.5, 3.5),
          st('s', p.engrLight, 0.8, 0.9, cap: 1, join: 1),
        ]),
        grp('pip${i}i', <Map<String, dynamic>>[
          elShape('e', x, y, 2.4, 2.4),
          gfStatic(
            'g',
            <Stop>[Stop(0, p.hi), Stop(0.32, p.bright), Stop(0.68, p.mid), Stop(1, p.shade)],
            <double>[x - 0.9, y - 1.0],
            <double>[x + 1.7, y + 1.6],
            radial: true,
          ),
        ]),
        grp('pip${i}h', <Map<String, dynamic>>[
          elShape('e', x - 0.8, y - 0.9, 0.75, 0.75),
          fl('f', p.hi, 0.95),
        ]),
      ]);
    }
    items.addAll(<Map<String, dynamic>>[
      ...pipItems.reversed,
      grp('plateHi', <Map<String, dynamic>>[
        shStatic('p', poly(<List<double>>[<double>[-18, -6.9], <double>[18, -6.9]], closed: false)),
        st('s', p.spec, 0.75, 0.9, cap: 2, join: 1),
      ]),
      grp('plateIn', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 43, 14.4, 4.7)),
        st('s', p.deep, 0.35, 0.8, cap: 1, join: 1),
      ]),
      grp('plate', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 0, 46, 17.4, 6.2)),
        st('s', p.deep, 0.95, 1.15, cap: 1, join: 2),
        gfStatic(
          'g',
          <Stop>[Stop(0, p.spec), Stop(0.2, p.light), Stop(0.48, p.mid), Stop(0.78, p.shadow), Stop(1, p.reflect)],
          const <double>[-21, -7.5],
          const <double>[21, 7.5],
        ),
      ]),
      grp('seat', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(0, 1.2, 46, 17.4, 6.2)),
        fl('f', kWoodGrain, 0.55),
      ]),
    ]);
  }
  final List<double> times = turn.times;
  return grp(
    'plaque',
    items,
    tr: tr(
      p: anim2(times, <double>[for (final double s in turn.sinT) 120 + 10 * s], <double>[for (int i = 0; i < times.length; i++) 245.4]),
      s: anim2(times, <double>[for (final double c in turn.cosT) 100 * c], <double>[for (int i = 0; i < times.length; i++) 100]),
    ),
  );
}

// ---- base top face layer ---------------------------------------------------

Map<String, dynamic> buildBaseTopLayer({
  required int ind,
  required int parent,
  required Metal metal,
  required int pips,
  required TurnTrack turn,
  PlaqueStyle style = PlaqueStyle.medal,
  MedalPalette? medalPalette,
  BaseGeometry? geometry,
  String nm = 'base-top',
}) {
  final BaseGeometry g = geometry ?? (style == PlaqueStyle.cup ? BaseGeometry.cup() : BaseGeometry.turned());
  final Map<String, dynamic> plaque = buildPlaqueGroup(
    metal: metal,
    pips: pips,
    turn: turn,
    style: style,
    medalPalette: medalPalette,
  );
  final VPath topFace = ovalPath(120, g.topY, g.topRx, g.topRy);
  if (style == PlaqueStyle.cup) {
    return layer(
      ind: ind,
      nm: nm,
      parent: parent,
      shapes: <Map<String, dynamic>>[
        plaque,
        grp('bl', <Map<String, dynamic>>[
          shStatic('p', g.body),
          st('s', kWoodGrain, 0.9, 1.25, join: 2),
        ]),
        grp('rl', <Map<String, dynamic>>[
          shStatic('l', (P()
                ..m(86.5, 233.5)
                ..c(81, 235, 68, 238, 66.5, 242))
              .build()),
          shStatic('r', (P()
                ..m(153.5, 233.5)
                ..c(159, 235, 172, 238, 173.5, 242))
              .build()),
          st('s', kWoodRim, 0.5, 1.1),
        ]),
        grp('ta', <Map<String, dynamic>>[
          shStatic('p', arcPath(120, g.topY, g.topRx - 1.3, g.topRy - 1.3, math.pi * 1.02, math.pi * 0.62)),
          st('s', kWoodRim, 0.7, 1.15),
        ]),
        grp('tl', <Map<String, dynamic>>[
          shStatic('p', topFace),
          st('s', kWoodGrain, 0.9, 1.25, join: 2),
        ]),
        grp('rings', <Map<String, dynamic>>[
          for (int i = 1; i <= 3; i++)
            shStatic('r$i', ovalPath(120 + i * 1.2, g.topY + 0.4, g.topRx * (1 - i * 0.21), g.topRy * (1 - i * 0.21))),
          st('s', kWoodGrain, 0.24, 0.8, join: 2),
        ]),
        grp('tf', <Map<String, dynamic>>[
          shStatic('p', topFace),
          gfStatic(
            'g',
            const <Stop>[Stop(0, kWoodHi), Stop(0.28, kWoodLight), Stop(0.62, kWoodMid), Stop(1, kWoodDark)],
            g.topGradS,
            g.topGradE,
          ),
        ]),
      ],
    );
  }

  final List<Map<String, dynamic>> shapes = <Map<String, dynamic>>[
    plaque,
    grp('topHi', <Map<String, dynamic>>[
      elShape('e', 120, g.topY, g.topRx - 1.3, g.topRy - 1.3),
      gsStatic(
        'g',
        const <Stop>[Stop(0, kWoodRim, 0), Stop(0.58, kWoodRim, 0), Stop(0.72, kWoodRim, 0.78), Stop(1, kWoodRim, 0.78)],
        g.topGradS,
        g.topGradE,
        1.15,
      ),
    ]),
    grp('topOutline', <Map<String, dynamic>>[
      elShape('e', 120, g.topY, g.topRx, g.topRy),
      st('s', kWoodGrain, 0.9, 1.25, cap: 1, join: 1),
    ]),
    for (int i = 3; i >= 1; i--)
      grp('ring$i', <Map<String, dynamic>>[
        elShape('e', 120 + i * 1.2, g.topY + 0.4, g.topRx * (1 - i * 0.21), g.topRy * (1 - i * 0.21)),
        st('s', kWoodGrain, 0.24, 0.8, cap: 1, join: 1),
      ]),
    grp('topFace', <Map<String, dynamic>>[
      elShape('e', 120, g.topY, g.topRx, g.topRy),
      gfStatic(
        'g',
        const <Stop>[Stop(0, kWoodHi), Stop(0.28, kWoodLight), Stop(0.62, kWoodMid), Stop(1, kWoodDark)],
        g.topGradS,
        g.topGradE,
      ),
    ]),
    grp('rimLight', <Map<String, dynamic>>[
      shStatic('p', cubicPath(const <double>[72.0, 233.2], const <List<double>>[
        <double>[67.2, 234.7, 64.3, 237.5, 62.9, 240.8],
      ])),
      st('s', kWoodRim, 0.6, 1.1, cap: 2, join: 1),
    ]),
    grp('bodyOutline', <Map<String, dynamic>>[
      shStatic('p', g.body),
      st('s', kWoodGrain, 0.9, 1.25, cap: 1, join: 2),
    ]),
  ];
  return layer(ind: ind, nm: nm, parent: parent, shapes: shapes);
}

// ---- base body layers ------------------------------------------------------

List<Map<String, dynamic>> buildBaseBodyLayers({
  required int bodyInd,
  required int parent,
  required Metal metal,
  required TurnTrack turn,
  PlaqueStyle style = PlaqueStyle.medal,
  MedalPalette? medalPalette,
  BaseGeometry? geometry,
  int? matteInd,
  String bodyNm = 'base-body',
  String matteNm = 'base-body-matte',
}) {
  final BaseGeometry g = geometry ?? (style == PlaqueStyle.cup ? BaseGeometry.cup() : BaseGeometry.turned());
  final VPath body = g.body;
  final VPath band = g.band;
  final List<double> times = turn.times;

  if (style == PlaqueStyle.cup) {
    final List<int> mCols = metalColors(metal);
    final List<List<Stop>> woodGrad = <List<Stop>>[
      for (final double s in turn.sinT) shiftedStops(kWoodStops, woodColors, 0.06 * s),
    ];
    final List<List<Stop>> bandGrad = <List<Stop>>[
      for (final double s in turn.sinT) shiftedStops(kMetalStops, mCols, 0.11 * s * 0.7),
    ];
    final List<Map<String, dynamic>> grainItems = <Map<String, dynamic>>[];
    for (int i = 0; i < 7; i++) {
      final double y = 234.0 + i * 4.1;
      final P grain = P()
        ..m(46, y + 1.5)
        ..c(76, y - 2.4 + i * 0.3, 98, y + 4.6 - i * 0.45, 126, y + 2.4)
        ..c(152, y + 0.4 + (i.isEven ? 0.8 : -0.5), 174, y + 3.2, 196, y + 0.6);
      grainItems.add(shStatic('g$i', grain.build()));
    }
    final Map<String, dynamic> bodyLayer = layer(
      ind: bodyInd,
      nm: bodyNm,
      tt: 1,
      parent: parent,
      shapes: <Map<String, dynamic>>[
        grp('bh', <Map<String, dynamic>>[
          shStatic('p', quadPath(64, 253.0, 120, 263.0, 176, 253.0)),
          st('s', metal.spec, 0.35, 0.8),
        ]),
        grp('band', <Map<String, dynamic>>[
          shStatic('p', band),
          st('s', metal.deep, 0.85, 0.9, join: 2),
          gfAnim('g', times, bandGrad, g.bandGradS, g.bandGradE),
        ]),
        grp('bounce', <Map<String, dynamic>>[
          shStatic('p', quadPath(61, 250.5, 78, 256.0, 104, 258.0)),
          st('s', kWoodRim, 0.28, 1.5),
        ]),
        grp('vsh', <Map<String, dynamic>>[
          rectShape('r', 120, 247, 144, 32),
          gfStatic(
            'g',
            const <Stop>[
              Stop(0, kWoodGrain, 0.0),
              Stop(0.22, kWoodGrain, 0.24),
              Stop(0.55, kWoodGrain, 0.0),
              Stop(1, kWoodGrain, 0.55),
            ],
            const <double>[120, 231],
            const <double>[120, 263],
          ),
        ]),
        grp('gh', <Map<String, dynamic>>[
          shStatic('p', shifted(quadPath(50, 236.4, 120, 247.2, 190, 236.4), 0, 1.25)),
          st('s', kWoodRim, 0.26, 0.85),
        ]),
        grp('gr', <Map<String, dynamic>>[
          shStatic('p', quadPath(50, 236.4, 120, 247.2, 190, 236.4)),
          st('s', kWoodGrain, 0.42, 1.15),
        ]),
        grp('grain', <Map<String, dynamic>>[
          ...grainItems,
          st('s', kWoodGrain, 0.30, 0.85),
        ]),
        grp('wood', <Map<String, dynamic>>[
          shStatic('p', body),
          gfAnim('g', times, woodGrad, g.woodGradS, g.woodGradE),
        ]),
      ],
    );
    final int mInd = matteInd ?? bodyInd + 1;
    final Map<String, dynamic> matte = layer(
      ind: mInd,
      nm: matteNm,
      td: 1,
      parent: parent,
      shapes: <Map<String, dynamic>>[matteGroup('mb', <Map<String, dynamic>>[shStatic('body', body)])],
    );
    return <Map<String, dynamic>>[matte, bodyLayer];
  }

  final MedalPalette p = medalPalette ?? medalPaletteFromMetal(metal);
  final List<int> cols = <int>[p.deep, p.mid, p.light, p.spec, p.light, p.mid, p.shadow, p.deep, p.reflect, p.shadow, p.deep];
  final List<Stop> bandStops = <Stop>[for (int i = 0; i < kMetalStops.length; i++) Stop(kMetalStops[i], cols[i])];
  final List<Stop> woodStops = <Stop>[for (int i = 0; i < kWoodStops.length; i++) Stop(kWoodStops[i], woodColors[i])];
  final List<double> sinT = turn.sinT;

  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  items.add(grp('wood', <Map<String, dynamic>>[
    shStatic('p', body),
    gfStatic(
      'g',
      woodStops,
      g.woodGradS,
      g.woodGradE,
      sProp: anim2(times, <double>[for (final double s in sinT) g.woodGradS[0] - 7 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
      eProp: anim2(times, <double>[for (final double s in sinT) g.woodGradE[0] - 7 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
    ),
  ]));
  for (int i = 0; i < 7; i++) {
    final double y = 234.0 + i * 4.1;
    final VPath grain = cubicPath(<double>[46, y + 1.5], <List<double>>[
      <double>[76, y - 2.4 + i * 0.3, 98, y + 4.6 - i * 0.45, 126, y + 2.4],
      <double>[152, y + 0.4 + (i.isEven ? 0.8 : -0.5), 174, y + 3.2, 196, y + 0.6],
    ]);
    items.add(grp('g$i', <Map<String, dynamic>>[
      shStatic('p', grain),
      st('s', kWoodGrain, 0.18 + (i % 3) * 0.05, 0.75, cap: 1, join: 1),
    ]));
  }
  final VPath groove = quadPath(50, 236.4, 120, 247.2, 190, 236.4);
  items.add(grp('groove', <Map<String, dynamic>>[
    shStatic('p', groove),
    st('s', kWoodGrain, 0.42, 1.15, cap: 1, join: 1),
  ]));
  items.add(grp('grooveHi', <Map<String, dynamic>>[
    shStatic('p', shifted(groove, 0, 1.25)),
    st('s', kWoodRim, 0.26, 0.85, cap: 1, join: 1),
  ]));
  items.add(grp('falloff', <Map<String, dynamic>>[
    rectShape('r', 120, 247, 146, 34),
    gfStatic(
      'g',
      const <Stop>[Stop(0, kWoodGrain, 0), Stop(0.22, kWoodGrain, 0.18), Stop(0.55, kWoodGrain, 0), Stop(1, kWoodGrain, 0.42)],
      const <double>[0, 231],
      const <double>[0, 263],
    ),
  ]));
  items.add(grp('bounce', <Map<String, dynamic>>[
    shStatic('p', quadPath(61, 250.5, 78, 256.0, 104, 258.0)),
    st('s', kWoodRim, 0.30, 1.5, cap: 2, join: 1),
  ]));
  items.add(grp('band', <Map<String, dynamic>>[
    shStatic('p', band),
    st('s', p.deep, 0.85, 0.9, cap: 1, join: 1),
    gfStatic(
      'g',
      bandStops,
      g.bandGradS,
      g.bandGradE,
      sProp: anim2(times, <double>[for (final double s in sinT) g.bandGradS[0] - 5 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
      eProp: anim2(times, <double>[for (final double s in sinT) g.bandGradE[0] - 5 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
    ),
  ]));

  final Map<String, dynamic> bodyLayer = layer(
    ind: bodyInd,
    nm: bodyNm,
    parent: parent,
    masks: <Map<String, dynamic>>[maskItem('a', body)],
    shapes: items.reversed.toList(),
  );
  return <Map<String, dynamic>>[bodyLayer];
}
