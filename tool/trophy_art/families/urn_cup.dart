import 'dart:math' as math;

import '../art.dart';
import '../core/base.dart';
import '../core/celebrate.dart';
import '../core/glint.dart';
import '../core/lottie.dart';
import '../core/num.dart';
import '../core/palette.dart';
import '../core/path.dart';
import '../core/turn.dart';

// ---------------------------------------------------------------------------
// Urn-cup family: lidded urn, plinth cup, crown-lid cup, presentation cup.
// ---------------------------------------------------------------------------

const Metal kCoolSilver = Metal(
  deep: 0xFF1B2837,
  shadow: 0xFF4A5E75,
  mid: 0xFF98AFC7,
  light: 0xFFD1E1F0,
  spec: 0xFFF7FBFF,
  reflect: 0xFFC0D6EC,
  engrDark: 0xFF263748,
  engrLight: 0xFFEAF4FF,
);

const Metal kPolishSilver = Metal(
  deep: 0xFF1E242C,
  shadow: 0xFF535F6D,
  mid: 0xFFA8B3BF,
  light: 0xFFE3E9EF,
  spec: 0xFFFFFFFF,
  reflect: 0xFFD9E3EC,
  engrDark: 0xFF2B333C,
  engrLight: 0xFFF9FCFF,
);

const int kEbonyDeep = 0xFF050506;
const int kEbonyShadow = 0xFF0E0D12;
const int kEbonyMid = 0xFF1E1C24;
const int kEbonyLight = 0xFF393545;
const int kEbonyHi = 0xFF928AA8;
const int kEbonyRim = 0xFFB4ADC6;
const int kEbonyGrain = 0xFF040405;

// ---------------------------------------------------------------------------
// Geometry helpers
// ---------------------------------------------------------------------------

VPath _symClosed(VPath half, {double cx = 120}) {
  final List<VNode> ns = half.nodes;
  final List<VNode> out = <VNode>[];
  for (final VNode n in ns) {
    final VNode v = VNode(n.x, n.y);
    v.ix = n.ix;
    v.iy = n.iy;
    v.ox = n.ox;
    v.oy = n.oy;
    out.add(v);
  }
  for (int i = ns.length - 2; i >= 1; i--) {
    final VNode o = ns[i];
    final VNode v = VNode(2 * cx - o.x, o.y);
    v.ix = -o.ox;
    v.iy = o.oy;
    v.ox = -o.ix;
    v.oy = o.iy;
    out.add(v);
  }
  out.first.ix = -out.first.ox;
  out.first.iy = out.first.oy;
  out.last.ox = -out.last.ix;
  out.last.oy = out.last.iy;
  return VPath(List<VNode>.unmodifiable(out), true);
}

VPath _latheAt(VPath src, double c, double z, double s) {
  final List<VNode> out = <VNode>[];
  for (final VNode n in src.nodes) {
    final VNode v = VNode(120 + (n.x - 120) * c + z * s, n.y);
    v.ix = n.ix * c;
    v.iy = n.iy;
    v.ox = n.ox * c;
    v.oy = n.oy;
    out.add(v);
  }
  return VPath(List<VNode>.unmodifiable(out), src.closed);
}

VPath _smoothClosed(List<List<double>> pts) {
  final int n = pts.length;
  final List<VNode> nodes = <VNode>[];
  for (int i = 0; i < n; i++) {
    final List<double> p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n];
    final VNode v = VNode(p1[0], p1[1]);
    v.ix = -(p2[0] - p0[0]) / 6;
    v.iy = -(p2[1] - p0[1]) / 6;
    v.ox = (p2[0] - p0[0]) / 6;
    v.oy = (p2[1] - p0[1]) / 6;
    nodes.add(v);
  }
  return VPath(List<VNode>.unmodifiable(nodes), true);
}

VPath _smoothOpen(List<List<double>> pts) {
  final int n = pts.length;
  final List<VNode> nodes = <VNode>[];
  for (int i = 0; i < n; i++) {
    final List<double> p0 = pts[i == 0 ? 0 : i - 1], p1 = pts[i], p2 = pts[i == n - 1 ? n - 1 : i + 1];
    final VNode v = VNode(p1[0], p1[1]);
    v.ix = -(p2[0] - p0[0]) / 6;
    v.iy = -(p2[1] - p0[1]) / 6;
    v.ox = (p2[0] - p0[0]) / 6;
    v.oy = (p2[1] - p0[1]) / 6;
    nodes.add(v);
  }
  return VPath(List<VNode>.unmodifiable(nodes), false);
}

List<VPath> _animLathe(VPath src, TurnTrack turn, {double z = 0}) => <VPath>[
      for (int i = 0; i < turn.times.length; i++) _latheAt(src, turn.cosT[i], z, turn.sinT[i]),
    ];

List<VPath> _animArc(double cx, double cy, double rx, double ry, double start, double sweep, TurnTrack turn, {double z = 0}) => <VPath>[
      for (int i = 0; i < turn.times.length; i++) arcPath(cx + z * turn.sinT[i], cy, rx * turn.cosT[i], ry, start, sweep),
    ];

List<VPath> _animPath3(VPath src, TurnTrack turn, double z) => <VPath>[
      for (int i = 0; i < turn.times.length; i++) _latheAt(src, turn.cosT[i], z, turn.sinT[i]),
    ];

Map<String, dynamic> _gradH(
  Metal m,
  TurnTrack turn,
  double halfW, {
  double cy = 0,
  double shift = 12,
  double alpha = 1,
  List<double>? pos,
  List<int>? cols,
}) {
  final List<double> t = turn.times, s = turn.sinT, c = turn.cosT;
  final List<double> ps = pos ?? kMetalStops;
  final List<int> cs = cols ?? metalColors(m);
  return gfStatic(
    'g',
    <Stop>[for (int i = 0; i < ps.length; i++) Stop(ps[i], cs[i], alpha)],
    <double>[0, cy],
    <double>[0, cy],
    sProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 - halfW * c[i] + shift * s[i]], <double>[for (int i = 0; i < t.length; i++) cy]),
    eProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 + halfW * c[i] + shift * s[i]], <double>[for (int i = 0; i < t.length; i++) cy]),
  );
}

Map<String, dynamic> _handleGrad(Metal m, VPath rest, {double pad = 3}) {
  final List<double> b = boundsOf(rest);
  return gfStatic(
    'g',
    <Stop>[
      Stop(0, m.spec),
      Stop(0.14, m.light),
      Stop(0.32, m.mid),
      Stop(0.50, m.shadow),
      Stop(0.68, m.deep),
      Stop(0.86, m.reflect),
      Stop(1, m.shadow),
    ],
    <double>[b[0] - pad, b[1] - pad],
    <double>[b[2] + pad, b[3] + pad],
  );
}

Map<String, dynamic> _latheEl(
  String nm,
  double cx,
  double cy,
  double rx,
  double ry,
  TurnTrack turn, {
  double z = 0,
}) {
  final List<double> t = turn.times;
  return elShape(
    nm,
    cx,
    cy,
    rx,
    ry,
    pAnim: z == 0 ? null : anim2(t, <double>[for (final double s in turn.sinT) cx + z * s], <double>[for (int i = 0; i < t.length; i++) cy]),
    sAnim: anim2(t, <double>[for (final double c in turn.cosT) rx * 2 * c], <double>[for (int i = 0; i < t.length; i++) ry * 2]),
  );
}

class _HWay {
  const _HWay(this.x, this.y, this.z, this.w);
  final double x, y, z, w;
}

List<List<double>> _projWays(List<_HWay> ways, double side, double s, double c) => <List<double>>[
      for (final _HWay w in ways) <double>[120 + side * w.x * c + w.z * s, w.y],
    ];

VPath _ribbonPath(List<_HWay> ways, double side, double s, double c) {
  final List<List<double>> p = _projWays(ways, side, s, c);
  final int n = p.length;
  final List<List<double>> left = <List<double>>[], right = <List<double>>[];
  for (int i = 0; i < n; i++) {
    final List<double> a = p[i == 0 ? 0 : i - 1], b = p[i == n - 1 ? n - 1 : i + 1];
    double tx = b[0] - a[0], ty = b[1] - a[1];
    final double len = math.sqrt(tx * tx + ty * ty);
    if (len < 1e-6) {
      tx = 0;
      ty = 1;
    } else {
      tx /= len;
      ty /= len;
    }
    final double nx = -ty, ny = tx, w = ways[i].w;
    left.add(<double>[p[i][0] + nx * w, p[i][1] + ny * w]);
    right.add(<double>[p[i][0] - nx * w, p[i][1] - ny * w]);
  }
  return _smoothClosed(<List<double>>[...left, ...right.reversed]);
}

VPath _handleLine(List<_HWay> ways, double side, double s, double c, {double dx = 0, double dy = 0}) => _smoothOpen(<List<double>>[
      for (final List<double> p in _projWays(ways, side, s, c)) <double>[p[0] + dx, p[1] + dy],
    ]);

List<Map<String, dynamic>> _handleGroups(
  List<_HWay> ways,
  Metal m,
  TurnTrack turn, {
  double highlightW = 1.2,
  double highlightAlpha = 0.58,
  double dx = -0.6,
  double dy = -0.6,
  List<Map<String, dynamic>> Function(double side)? extras,
}) {
  final List<double> t = turn.times, sT = turn.sinT, cT = turn.cosT;
  final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
  for (int k = 0; k < 2; k++) {
    final double side = k == 0 ? 1 : -1;
    final List<VPath> path = <VPath>[for (int i = 0; i < t.length; i++) _ribbonPath(ways, side, sT[i], cT[i])];
    out.addAll(<Map<String, dynamic>>[
      if (extras != null) ...extras(side),
      grp('h${k}l', <Map<String, dynamic>>[
        shAnim('p', t, <VPath>[for (int i = 0; i < t.length; i++) _handleLine(ways, side, sT[i], cT[i], dx: dx, dy: dy)]),
        st('s', m.spec, highlightAlpha, highlightW),
      ]),
      grp('h$k', <Map<String, dynamic>>[
        shAnim('p', t, path),
        st('s', m.deep, 0.92, 1.25, join: 2),
        _handleGrad(m, path.first),
      ]),
    ]);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Dark round stepped plinth
// ---------------------------------------------------------------------------

VPath _roundPlinthBody() {
  final P p = P();
  p.m(120, 220.1);
  p.c(144.3, 220.1, 164, 223.6, 164, 228.5);
  p.c(166.8, 229.5, 166.8, 234.8, 164.2, 236.2);
  p.c(163.2, 236.8, 163.2, 237.8, 164.4, 238.5);
  p.c(166.4, 244.0, 166.6, 252.0, 165.2, 257.2);
  p.c(169.5, 258.4, 172.0, 260.0, 172.0, 262.0);
  p.c(172.0, 264.4, 148.5, 265.5, 120, 265.5);
  return _symClosed(p.build());
}

Map<String, dynamic> _roundPlinthLayer({
  required int ind,
  required int parent,
  required Metal metal,
  required int pips,
  required TurnTrack turn,
}) {
  final List<double> t = turn.times, sT = turn.sinT, cT = turn.cosT;
  final VPath body = _roundPlinthBody();
  final List<VPath> bodyFrames = <VPath>[for (int i = 0; i < t.length; i++) _latheAt(body, cT[i], 0, 0)];

  final VPath streak = cubicPath(<double>[96, 239.6], <List<double>>[<double>[93.5, 245, 93.5, 251, 96.5, 256.5]]);
  final VPath streak2 = cubicPath(<double>[146, 240.0], <List<double>>[<double>[148.2, 245, 148.0, 251, 145.8, 256.5]]);
  final VPath baseStreak = cubicPath(<double>[84, 259.6], <List<double>>[<double>[98, 262.0, 112, 262.6, 126, 262.4]]);

  final Map<String, dynamic> plaque = buildPlaqueGroup(
    metal: metal,
    pips: pips,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: medalPaletteFromMetal(metal),
  );

  return layer(
    ind: ind,
    nm: 'plinth',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      plaque,
      grp('streak', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(streak, turn, 34)),
        st('s', kEbonyRim, 0.28, 3.2),
      ]),
      grp('streakCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(streak, turn, 34)),
        st('s', kEbonyRim, 0.42, 0.95),
      ]),
      grp('streak2', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(streak2, turn, 30)),
        st('s', kEbonyHi, 0.22, 2.0),
      ]),
      grp('baseStreak', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(baseStreak, turn, 38)),
        st('s', kEbonyRim, 0.36, 1.2),
      ]),
      grp('lipHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 230.2, 42.2, 6.2, math.pi * 1.06, math.pi * 0.42, turn)),
        st('s', kEbonyRim, 0.66, 1.3),
      ]),
      grp('lipSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 235.9, 44.4, 6.6, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', kEbonyGrain, 0.7, 1.6),
      ]),
      grp('baseHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 258.6, 45.8, 6.4, math.pi * 1.06, math.pi * 0.42, turn)),
        st('s', kEbonyRim, 0.52, 1.2),
      ]),
      grp('baseSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 261.6, 48.8, 3.0, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', kEbonyGrain, 0.55, 1.4),
      ]),
      grp('contact', <Map<String, dynamic>>[
        _latheElFix('e', 120, 229.9, 27, 5.2, turn),
        gfStatic('g', const <Stop>[Stop(0, 0xFF020203, 0.6), Stop(0.7, kEbonyGrain, 0.32), Stop(1, kEbonyGrain, 0)], const <double>[0, 0], const <double>[30, 0], radial: true),
      ]),
      grp('topRing', <Map<String, dynamic>>[
        _latheEl('e', 120, 228.5, 37, 6.8, turn),
        st('s', kEbonyGrain, 0.45, 0.9),
      ]),
      grp('topFace', <Map<String, dynamic>>[
        _latheEl('e', 120, 228.5, 44, 8.4, turn),
        gfStatic(
          'g',
          const <Stop>[Stop(0, kEbonyHi), Stop(0.25, kEbonyLight), Stop(0.58, kEbonyMid), Stop(1, kEbonyShadow)],
          const <double>[80, 221],
          const <double>[164, 237],
        ),
      ]),
      grp('bodyFill', <Map<String, dynamic>>[
        shAnim('p', t, bodyFrames),
        st('s', kEbonyGrain, 0.95, 1.3, join: 2),
        gfStatic(
          'g',
          const <Stop>[
            Stop(0, kEbonyDeep),
            Stop(0.08, kEbonyMid),
            Stop(0.17, kEbonyLight),
            Stop(0.23, kEbonyHi),
            Stop(0.30, kEbonyLight),
            Stop(0.46, kEbonyMid),
            Stop(0.70, kEbonyShadow),
            Stop(0.86, kEbonyDeep),
            Stop(0.95, kEbonyMid),
            Stop(1, kEbonyDeep),
          ],
          <double>[0, 246],
          <double>[0, 246],
          sProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 - 50 * cT[i] + 9 * sT[i]], <double>[for (int i = 0; i < t.length; i++) 246]),
          eProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 + 50 * cT[i] + 9 * sT[i]], <double>[for (int i = 0; i < t.length; i++) 246]),
        ),
      ]),
    ],
  );
}

Map<String, dynamic> _latheElFix(String nm, double cx, double cy, double rx, double ry, TurnTrack turn) => _latheEl(nm, cx, cy, rx, ry, turn);

// ---------------------------------------------------------------------------
// Dark rectangular box plinth with metal corner columns
// ---------------------------------------------------------------------------

const double _kBoxDepthK = 0.30;

List<double> _bp(double x, double z, double y, double s, double c, double d) => <double>[
      120 + x * c + z * s,
      y - (d - z) * _kBoxDepthK,
    ];

VPath _quad3(List<List<double>> pts, double s, double c, double d) {
  final P p = P();
  final List<double> a = _bp(pts[0][0], pts[0][1], pts[0][2], s, c, d);
  p.m(a[0], a[1]);
  for (int i = 1; i < pts.length; i++) {
    final List<double> q = _bp(pts[i][0], pts[i][1], pts[i][2], s, c, d);
    p.l(q[0], q[1]);
  }
  p.z();
  return p.build();
}

List<VPath> _animQuad3(List<List<double>> pts, TurnTrack turn, double d) => <VPath>[
      for (int i = 0; i < turn.times.length; i++) _quad3(pts, turn.sinT[i], turn.cosT[i], d),
    ];

VPath _line3(double x1, double z1, double y1, double x2, double z2, double y2, double s, double c, double d) {
  final List<double> a = _bp(x1, z1, y1, s, c, d), b = _bp(x2, z2, y2, s, c, d);
  return linePath(a[0], a[1], b[0], b[1]);
}

VPath _columnPath(double topY, double baseY) {
  final P p = P();
  p.m(0, topY);
  p.c(2.4, topY, 3.8, topY + 1.5, 3.8, topY + 3.6);
  p.c(3.8, topY + 5.2, 2.6, topY + 6.3, 1.9, topY + 7.2);
  p.c(1.9, topY + 8.2, 3.2, topY + 8.8, 4.8, topY + 9.6);
  p.c(6.2, topY + 11.0, 6.4, topY + 15.0, 5.0, topY + 17.4);
  p.c(4.4, topY + 18.6, 4.4, topY + 19.6, 4.9, topY + 20.6);
  p.c(5.6, topY + 23.0, 5.0, baseY - 22.0, 4.4, baseY - 12.0);
  p.c(4.8, baseY - 7.0, 6.0, baseY - 3.0, 7.2, baseY);
  p.c(4.6, baseY + 1.4, -4.6, baseY + 1.4, -7.2, baseY);
  p.c(-6.0, baseY - 3.0, -4.8, baseY - 7.0, -4.4, baseY - 12.0);
  p.c(-5.0, baseY - 22.0, -5.6, topY + 23.0, -4.9, topY + 20.6);
  p.c(-4.4, topY + 19.6, -4.4, topY + 18.6, -5.0, topY + 17.4);
  p.c(-6.4, topY + 15.0, -6.2, topY + 11.0, -4.8, topY + 9.6);
  p.c(-3.2, topY + 8.8, -1.9, topY + 8.2, -1.9, topY + 7.2);
  p.c(-2.6, topY + 6.3, -3.8, topY + 5.2, -3.8, topY + 3.6);
  p.c(-3.8, topY + 1.5, -2.4, topY, 0, topY);
  p.z();
  return p.build();
}

Map<String, dynamic> _columnGroup({
  required String nm,
  required double x,
  required double z,
  required double topY,
  required double baseY,
  required Metal metal,
  required TurnTrack turn,
}) {
  final List<double> t = turn.times, sT = turn.sinT, cT = turn.cosT;
  final VPath col = _columnPath(topY, baseY);
  return grp(
    nm,
    <Map<String, dynamic>>[
      grp('cHi', <Map<String, dynamic>>[
        shStatic('p', linePath(-1.7, topY + 21.5, -1.7, baseY - 10.0)),
        st('s', metal.spec, 0.62, 1.2),
      ]),
      grp('cSh', <Map<String, dynamic>>[
        shStatic('p', linePath(2.6, topY + 22.0, 2.6, baseY - 10.5)),
        st('s', metal.deep, 0.45, 1.1),
      ]),
      grp('cTwist', <Map<String, dynamic>>[
        for (int i = 0; i < 6; i++)
          shStatic('t$i', linePath(-4.2, topY + 28.0 + i * 13.5, 4.2, topY + 37.5 + i * 13.5)),
        st('s', metal.deep, 0.3, 1.0),
      ]),
      grp('cCap', <Map<String, dynamic>>[
        shStatic('p', quadPath(-5.4, topY + 20.2, 0, topY + 22.6, 5.4, topY + 20.2)),
        st('s', metal.deep, 0.5, 1.0),
      ]),
      grp('cBase', <Map<String, dynamic>>[
        shStatic('p', quadPath(-6.8, baseY - 1.2, 0, baseY + 1.0, 6.8, baseY - 1.2)),
        st('s', metal.deep, 0.45, 1.0),
      ]),
      grp('cFin', <Map<String, dynamic>>[
        elShape('c', -1.6, topY + 12.4, 1.5, 2.4),
        fl('f', metal.spec, 0.75),
      ]),
      grp('cFill', <Map<String, dynamic>>[
        shStatic('p', col),
        st('s', metal.deep, 0.9, 1.05, join: 2),
        gfStatic(
          'g',
          <Stop>[
            Stop(0, metal.deep),
            Stop(0.14, metal.light),
            Stop(0.28, metal.spec),
            Stop(0.44, metal.mid),
            Stop(0.64, metal.shadow),
            Stop(0.82, metal.deep),
            Stop(0.93, metal.reflect),
            Stop(1, metal.deep),
          ],
          const <double>[-6, 0],
          const <double>[6, 0],
        ),
      ]),
    ],
    tr: tr(
      p: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 + x * cT[i] + z * sT[i]], <double>[for (int i = 0; i < t.length; i++) 0]),
      s: anim2(t, <double>[for (int i = 0; i < t.length; i++) 100 * cT[i]], <double>[for (int i = 0; i < t.length; i++) 100]),
    ),
  );
}

List<Map<String, dynamic>> _boxBaseShapes({
  required TurnTrack turn,
  required double a,
  required double d,
  required double yT,
  required double yB,
  required double topOv,
  required double topH,
  required double botOv,
  required double botH,
  required Map<String, dynamic> plaque,
  required Metal metal,
  double plaqueDy = -18,
  bool bottomSlab = true,
}) {
  final List<double> t = turn.times, sT = turn.sinT, cT = turn.cosT;
  final double y1 = yT + topH, y2 = bottomSlab ? yB - botH : yB;
  final double hwT = a + topOv, hwB = a + botOv;
  final double cy = (yT + yB) / 2;

  List<List<double>> front(double hw, double yt, double yb) => <List<double>>[
        <double>[-hw, d, yt],
        <double>[hw, d, yt],
        <double>[hw, d, yb],
        <double>[-hw, d, yb],
      ];
  List<List<double>> side(double x, double yt, double yb) => <List<double>>[
        <double>[x, d, yt],
        <double>[x, d, yb],
        <double>[x, -d, yb],
        <double>[x, -d, yt],
      ];
  List<List<double>> top(double hw, double y) => <List<double>>[
        <double>[-hw, d, y],
        <double>[hw, d, y],
        <double>[hw, -d, y],
        <double>[-hw, -d, y],
      ];

  final List<Map<String, dynamic>> leftSides = <Map<String, dynamic>>[
    for (final List<List<double>> q in <List<List<double>>>[
      side(-hwT, yT, y1),
      side(-a, y1, y2),
      if (bottomSlab) side(-hwB, y2, yB),
    ])
      shAnim('p', t, _animQuad3(q, turn, d)),
  ];
  final List<Map<String, dynamic>> rightSides = <Map<String, dynamic>>[
    for (final List<List<double>> q in <List<List<double>>>[
      side(hwT, yT, y1),
      side(a, y1, y2),
      if (bottomSlab) side(hwB, y2, yB),
    ])
      shAnim('p', t, _animQuad3(q, turn, d)),
  ];
  final List<Map<String, dynamic>> slabFronts = <Map<String, dynamic>>[
    shAnim('p', t, _animQuad3(front(hwT, yT, y1), turn, d)),
    if (bottomSlab) shAnim('p', t, _animQuad3(front(hwB, y2, yB), turn, d)),
  ];
  final List<Stop> bodyStops = <Stop>[
    Stop(0, kEbonyDeep),
    Stop(0.07, kEbonyMid),
    Stop(0.15, kEbonyLight),
    Stop(0.21, kEbonyHi),
    Stop(0.28, kEbonyLight),
    Stop(0.43, kEbonyMid),
    Stop(0.68, kEbonyShadow),
    Stop(0.86, kEbonyDeep),
    Stop(0.95, kEbonyMid),
    Stop(1, kEbonyDeep),
  ];
  final List<Stop> slabStops = <Stop>[
    Stop(0, kEbonyDeep),
    Stop(0.12, kEbonyLight),
    Stop(0.26, kEbonyHi),
    Stop(0.42, kEbonyMid),
    Stop(0.68, kEbonyShadow),
    Stop(0.9, kEbonyDeep),
    Stop(1, kEbonyShadow),
  ];

  return <Map<String, dynamic>>[
    grp('plaque', <Map<String, dynamic>>[plaque], tr: tr(p: st2(0, plaqueDy))),
    grp('trimTop', <Map<String, dynamic>>[
      shAnim('p', t, <VPath>[for (int i = 0; i < t.length; i++) _line3(-hwT, d, yT + 0.7, hwT, d, yT + 0.7, sT[i], cT[i], d)]),
      st('s', metal.light, 0.78, 1.05),
    ]),
    if (bottomSlab)
      grp('trimBot', <Map<String, dynamic>>[
        shAnim('p', t, <VPath>[for (int i = 0; i < t.length; i++) _line3(-hwB, d, y2 + 0.7, hwB, d, y2 + 0.7, sT[i], cT[i], d)]),
        st('s', metal.mid, 0.66, 1.0),
      ]),
    grp('streak', <Map<String, dynamic>>[
      shAnim('p', t, _animQuad3(
        <List<double>>[
          <double>[-0.40 * a, d, y1 + 4],
          <double>[-0.20 * a, d, y1 + 4],
          <double>[-0.20 * a, d, y2 - 4],
          <double>[-0.40 * a, d, y2 - 4],
        ],
        turn,
        d,
      )),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0xFFFFFF, 0.0), Stop(0.5, 0xFFFFFF, 0.10), Stop(1, 0xFFFFFF, 0.0)],
        const <double>[-0.4, 0],
        const <double>[-0.2, 0],
      ),
    ]),
    grp('topFace', <Map<String, dynamic>>[
      shAnim('p', t, _animQuad3(top(hwT, yT), turn, d)),
      st('s', kEbonyGrain, 0.8, 1.0, join: 2),
      gfStatic(
        'g',
        const <Stop>[Stop(0, kEbonyHi), Stop(0.28, kEbonyLight), Stop(0.64, kEbonyMid), Stop(1, kEbonyShadow)],
        const <double>[88, 150],
        const <double>[178, 170],
      ),
    ]),
    grp('slabFronts', <Map<String, dynamic>>[
      ...slabFronts,
      gfStatic(
        'g',
        slabStops,
        <double>[0, cy],
        <double>[0, cy],
        sProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 - hwT * cT[i] + d * sT[i] + 5 * sT[i]], <double>[for (int i = 0; i < t.length; i++) cy]),
        eProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 + hwT * cT[i] + d * sT[i] + 5 * sT[i]], <double>[for (int i = 0; i < t.length; i++) cy]),
      ),
    ]),
    grp('bodyFront', <Map<String, dynamic>>[
      shAnim('p', t, _animQuad3(front(a, y1, y2), turn, d)),
      st('s', kEbonyGrain, 0.9, 1.1, join: 2),
      gfStatic(
        'g',
        bodyStops,
        <double>[0, cy],
        <double>[0, cy],
        sProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 - a * cT[i] + d * sT[i] + 7 * sT[i]], <double>[for (int i = 0; i < t.length; i++) cy]),
        eProp: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 + a * cT[i] + d * sT[i] + 7 * sT[i]], <double>[for (int i = 0; i < t.length; i++) cy]),
      ),
    ]),
    grp('sideL', <Map<String, dynamic>>[
      ...leftSides,
      gfStatic(
        'g',
        const <Stop>[Stop(0, kEbonyLight), Stop(0.4, kEbonyMid), Stop(0.78, kEbonyShadow), Stop(1, kEbonyDeep)],
        <double>[0, yT],
        <double>[0, yB],
      ),
    ]),
    grp('sideR', <Map<String, dynamic>>[
      ...rightSides,
      gfStatic(
        'g',
        const <Stop>[Stop(0, kEbonyMid), Stop(0.45, kEbonyShadow), Stop(1, kEbonyDeep)],
        <double>[0, yT],
        <double>[0, yB],
      ),
    ]),
  ];
}

// ---------------------------------------------------------------------------
// Urn-lidded (tall silver lidded urn, Hamilton Russell type)
// ---------------------------------------------------------------------------

VPath _urnBody() {
  final P p = P();
  p.m(120, 35.0);
  p.c(131.0, 35.0, 140.5, 41.5, 142.0, 52.5);
  p.c(143.6, 53.2, 143.8, 55.8, 142.4, 56.8);
  p.c(136.5, 57.6, 135.2, 60.8, 135.2, 65.4);
  p.c(135.0, 69.8, 146.5, 74.8, 157.5, 79.6);
  p.c(166.5, 83.4, 174.2, 85.8, 175.8, 88.2);
  p.c(177.4, 90.4, 177.4, 94.0, 175.8, 96.2);
  p.c(176.8, 105.0, 175.8, 117.0, 172.8, 130.0);
  p.c(168.2, 147.0, 159.5, 162.5, 147.0, 172.5);
  p.c(139.0, 179.0, 129.5, 183.2, 120, 183.4);
  return _symClosed(p.build());
}

VPath _urnFinial() {
  final P p = P();
  p.m(120, 9.0);
  p.c(123.0, 9.0, 124.4, 10.6, 124.4, 12.8);
  p.c(124.4, 14.8, 122.8, 16.0, 121.7, 16.9);
  p.c(121.0, 17.6, 121.6, 18.2, 122.6, 18.6);
  p.c(127.8, 20.4, 129.0, 24.6, 127.4, 27.6);
  p.c(126.0, 30.2, 123.6, 31.4, 123.0, 32.8);
  p.c(125.2, 33.2, 127.8, 33.8, 127.8, 35.2);
  p.c(127.8, 36.4, 125.2, 37.0, 120, 37.0);
  return _symClosed(p.build());
}

VPath _urnStem() {
  final P p = P();
  p.m(120, 183.4);
  p.c(124.8, 183.4, 126.2, 185.2, 126.2, 188.0);
  p.c(126.2, 190.8, 131.6, 191.6, 131.6, 194.8);
  p.c(131.6, 197.8, 126.4, 198.6, 126.4, 201.2);
  p.c(126.6, 205.2, 141.0, 208.2, 149.5, 212.2);
  p.c(156.2, 215.2, 159.0, 217.6, 158.8, 220.2);
  p.c(158.8, 221.6, 155.5, 222.4, 153.5, 223.4);
  p.c(156.8, 224.4, 158.2, 226.4, 157.2, 228.6);
  p.c(148.0, 230.6, 133.5, 231.4, 120, 231.4);
  return _symClosed(p.build());
}

const List<_HWay> _urnHandleWays = <_HWay>[
  _HWay(55, 89, 0, 3.3),
  _HWay(65, 75, -2, 3.8),
  _HWay(80, 70, -4, 3.9),
  _HWay(96, 83, -5, 3.9),
  _HWay(101, 101, -6, 3.6),
  _HWay(93, 132, -5, 3.1),
  _HWay(68, 159, -3, 2.6),
  _HWay(46, 171, -2, 2.3),
  _HWay(22, 178, 0, 2.0),
];

Map<String, dynamic> _buildUrn(String tier, Metal metal, int pips) {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> t = turn.times, cT = turn.cosT;
  final VPath body = _urnBody();
  final VPath finial = _urnFinial();
  final VPath stem = _urnStem();
  final VPath bodyRest = _latheAt(body, 1, 0, 0);
  final VPath finialRest = _latheAt(finial, 1, 0, 0);
  final VPath stemRest = _latheAt(stem, 1, 0, 0);
  final VPath handleRRest = _ribbonPath(_urnHandleWays, 1, 0, 1);
  final VPath handleLRest = _ribbonPath(_urnHandleWays, -1, 0, 1);

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(ind: 0, metal: metal, style: CelebrateStyle.cup, parent: 8);
  final Map<String, dynamic> layerGlint = buildGlintLayer(
    ind: 1,
    nm: 'glint',
    parent: 8,
    masks: <VPath>[bodyRest, finialRest, stemRest, handleRRest, handleLRest],
  );

  // Beaded band under the rim.
  final List<Map<String, dynamic>> ticks = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> ticksHi = <Map<String, dynamic>>[];
  for (int i = 0; i < 17; i++) {
    final double x = 66.5 + i * 6.7;
    final double tt = (x - 62.6) / 114.8;
    final double sag = 7.0 * tt * (1 - tt);
    ticks.add(shStatic('t$i', linePath(x, 88.6 + sag, x, 95.8 + sag)));
    ticksHi.add(shStatic('u$i', linePath(x + 0.9, 88.8 + sag, x + 0.9, 95.6 + sag)));
  }
  final VPath bandStrip = (P()
        ..m(62.6, 88.2)
        ..q(120, 95.2, 177.4, 88.2)
        ..l(177.4, 96.2)
        ..q(120, 103.2, 62.6, 96.2)
        ..z())
      .build();

  final Map<String, dynamic> layerMetal = layer(
    ind: 2,
    nm: 'metal-main',
    parent: 8,
    shapes: <Map<String, dynamic>>[
      grp('domeHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(117, 47.2, 8.5, 3.4, math.pi * 1.15, math.pi * 0.3, turn)),
        st('s', metal.spec, 0.62, 1.5),
      ]),
      grp('domeSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 56.0, 23.5, 4.2, math.pi * 0.06, math.pi * 0.88, turn)),
        st('s', metal.deep, 0.5, 1.4),
      ]),
      grp('shoulderHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(118, 83.4, 33, 5.8, math.pi * 1.14, math.pi * 0.28, turn)),
        st('s', metal.spec, 0.52, 1.8),
      ]),
      grp('waistSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 66.8, 14.2, 2.8, math.pi * 0.05, math.pi * 0.9, turn)),
        st('s', metal.deep, 0.48, 1.5),
      ]),
      grp('waistHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(118, 63.4, 11.2, 2.6, math.pi * 1.1, math.pi * 0.34, turn)),
        st('s', metal.light, 0.52, 1.15),
      ]),
      grp(
        'band',
        <Map<String, dynamic>>[
          grp('bandTicks', <Map<String, dynamic>>[...ticks, st('s', metal.deep, 0.42, 0.8)]),
          grp('bandTicksHi', <Map<String, dynamic>>[...ticksHi, st('s', metal.spec, 0.48, 0.7)]),
          grp('bandEdges', <Map<String, dynamic>>[
            shStatic('a', quadPath(62.6, 88.2, 120, 95.2, 177.4, 88.2)),
            shStatic('b', quadPath(62.6, 96.2, 120, 103.2, 177.4, 96.2)),
            st('s', metal.deep, 0.6, 1.2),
          ]),
          grp('bandFill', <Map<String, dynamic>>[
            shStatic('p', bandStrip),
            st('s', metal.deep, 0.5, 1.0, join: 2),
            gfStatic(
              'g',
              <Stop>[Stop(0, metal.shadow), Stop(0.16, metal.light), Stop(0.30, metal.spec), Stop(0.46, metal.mid), Stop(0.66, metal.shadow), Stop(0.84, metal.reflect), Stop(1, metal.deep)],
              const <double>[62, 92],
              const <double>[178, 96],
            ),
          ]),
        ],
        tr: tr(
          a: st2(120, 0),
          p: st2(120, 0),
          s: anim2(t, <double>[for (final double c in cT) 100 * c], <double>[for (int i = 0; i < t.length; i++) 100]),
        ),
      ),
      grp('bowlCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[140, 100], <List<double>>[<double>[146, 118, 144, 140, 130, 160]]), turn, 26)),
        st('s', metal.deep, 0.28, 1.3),
        st('k', metal.deep, 0.15, 4.0),
      ]),
      grp('bowlRefl', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[151, 104], <List<double>>[<double>[157, 122, 155, 146, 140, 165]]), turn, 30)),
        st('s', metal.spec, 0.36, 1.1),
        st('k', metal.reflect, 0.32, 3.2),
      ]),
      grp('bowlSpec', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[96, 100], <List<double>>[<double>[90, 119, 92, 142, 106, 164]]), turn, 32)),
        st('s', metal.spec, 0.58, 1.9),
        st('k', metal.spec, 0.20, 5.2),
      ]),
      grp('footBounce', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 175.5, 22, 6.5, math.pi * 0.14, math.pi * 0.72, turn)),
        st('s', metal.reflect, 0.42, 1.4),
      ]),
      grp('bodyFill', <Map<String, dynamic>>[
        shAnim('p', t, <VPath>[for (int i = 0; i < t.length; i++) _latheAt(body, cT[i], 0, 0)]),
        st('s', metal.deep, 0.94, 1.35, join: 2),
        _gradH(metal, turn, 58, cy: 122, shift: 13),
      ]),
    ],
  );

  final Map<String, dynamic> layerFinial = layer(
    ind: 3,
    nm: 'finial',
    parent: 8,
    shapes: <Map<String, dynamic>>[
      grp('fHi', <Map<String, dynamic>>[
        _latheEl('e', 116.6, 23.6, 1.4, 3.0, turn, z: 4),
        fl('f', metal.spec, 0.72),
      ]),
      grp('fFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(finial, turn)),
        st('s', metal.deep, 0.92, 1.25, join: 2),
        _gradH(metal, turn, 9.5, cy: 23, shift: 4),
      ]),
    ],
  );

  final Map<String, dynamic> layerStem = layer(
    ind: 4,
    nm: 'stem-foot',
    parent: 8,
    shapes: <Map<String, dynamic>>[
      grp('knopHi', <Map<String, dynamic>>[
        _latheEl('e', 116.0, 194.4, 1.6, 2.2, turn, z: 9),
        fl('f', metal.spec, 0.7),
      ]),
      grp('footHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 219.4, 36, 6.2, math.pi * 1.05, math.pi * 0.42, turn)),
        st('s', metal.spec, 0.58, 1.45),
      ]),
      grp('footSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 224.8, 34, 4.0, math.pi * 0.05, math.pi * 0.9, turn)),
        st('s', metal.deep, 0.45, 1.3),
      ]),
      grp('baseRim', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 229.2, 35.5, 3.8, math.pi * 0.12, math.pi * 0.76, turn)),
        st('s', metal.reflect, 0.46, 1.25),
      ]),
      grp('footCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[111.5, 204.5], <List<double>>[<double>[108, 210, 100, 215, 91, 219]]), turn, 22)),
        st('s', metal.spec, 0.5, 1.5),
      ]),
      grp('stemFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(stem, turn)),
        st('s', metal.deep, 0.92, 1.25, join: 2),
        _gradH(metal, turn, 39, cy: 207, shift: 9),
      ]),
    ],
  );

  final Map<String, dynamic> layerHandles = layer(
    ind: 5,
    nm: 'handles',
    parent: 8,
    shapes: _handleGroups(_urnHandleWays, metal, turn, highlightW: 1.25, highlightAlpha: 0.56),
  );

  final Map<String, dynamic> layerPlinth = _roundPlinthLayer(ind: 6, parent: 8, metal: metal, pips: pips, turn: turn);
  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 7, style: CelebrateStyle.cup);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 8, style: CelebrateStyle.cup);

  return lottieDocument(
    nm: 'urn-lidded-$tier',
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerGlint,
      layerMetal,
      layerFinial,
      layerStem,
      layerHandles,
      layerPlinth,
      layerShadow,
      layerLift,
    ],
  );
}

Map<String, dynamic> _openingGrad(Metal metal, TurnTrack turn, double cx, double cy, double rx, double ry) {
  final List<double> t = turn.times, s = turn.sinT;
  final List<Stop> stops = <Stop>[
    Stop(0, metal.deep),
    Stop(0.42, toward(metal.deep, metal.shadow, 0.55)),
    Stop(0.78, metal.shadow),
    Stop(1, metal.mid),
  ];
  return gfStatic(
    'g',
    stops,
    const <double>[0, 0],
    const <double>[0, 0],
    sProp: anim2(t, <double>[for (final double v in s) cx - rx + 4 * v], <double>[for (int i = 0; i < t.length; i++) cy - ry]),
    eProp: anim2(t, <double>[for (final double v in s) cx + rx + 4 * v], <double>[for (int i = 0; i < t.length; i++) cy + ry]),
  );
}

// ---------------------------------------------------------------------------
// Cup on tall black plinth with metal corner columns (Russian superfinal type)
// ---------------------------------------------------------------------------

VPath _plinthBowl() {
  final P p = P();
  p.m(120, 34);
  p.c(149.8, 34, 174, 38.7, 174, 44.5);
  p.c(174.8, 46.6, 174.4, 49.4, 173.4, 52.2);
  p.c(171.6, 68, 167.5, 88, 157.5, 104);
  p.c(150.5, 116, 139, 125.5, 127, 130.2);
  p.c(125, 130.8, 122.5, 131, 120, 131);
  return _symClosed(p.build());
}

VPath _plinthStem() {
  final P p = P();
  p.m(120, 130.5);
  p.c(124.2, 130.5, 125.4, 131.8, 125.4, 134.0);
  p.c(125.4, 135.6, 123.0, 136.4, 122.6, 138.0);
  p.c(128.0, 139.2, 130.8, 141.8, 130.8, 144.6);
  p.c(130.8, 147.4, 126.4, 148.6, 126.4, 150.6);
  p.c(131.5, 151.6, 140.0, 152.2, 140.0, 153.8);
  p.c(140.0, 155.0, 137.0, 155.5, 135.2, 156.2);
  p.c(137.2, 157.0, 137.6, 158.4, 136.2, 159.2);
  p.c(130.0, 160.0, 125.0, 160.2, 120, 160.2);
  return _symClosed(p.build());
}

const List<_HWay> _plinthHandleWays = <_HWay>[
  _HWay(50, 49, 0, 4.0),
  _HWay(59, 39, -1, 4.5),
  _HWay(72, 32, -2, 4.7),
  _HWay(85, 35, -3, 4.3),
  _HWay(90, 50, -4, 3.9),
  _HWay(86, 72, -4, 3.5),
  _HWay(73, 92, -3, 3.1),
  _HWay(55, 103, -2, 2.8),
  _HWay(39, 108, 0, 2.5),
];

Map<String, dynamic> _buildPlinthCup(String tier, Metal metal, int pips) {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> t = turn.times;
  final VPath bowl = _plinthBowl();
  final VPath stem = _plinthStem();
  final VPath bowlRest = _latheAt(bowl, 1, 0, 0);
  final VPath stemRest = _latheAt(stem, 1, 0, 0);
  final VPath handleRRest = _ribbonPath(_plinthHandleWays, 1, 0, 1);
  final VPath handleLRest = _ribbonPath(_plinthHandleWays, -1, 0, 1);

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(ind: 0, metal: metal, style: CelebrateStyle.cup, parent: 9);
  final Map<String, dynamic> layerGlint = buildGlintLayer(
    ind: 1,
    nm: 'glint',
    parent: 9,
    masks: <VPath>[bowlRest, stemRest, handleRRest, handleLRest],
  );

  final Map<String, dynamic> layerRim = layer(
    ind: 2,
    nm: 'rim',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      grp('lipHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 44.5, 52.8, 10.2, math.pi * 1.05, math.pi * 0.44, turn)),
        st('s', metal.spec, 0.62, 1.5),
      ]),
      grp('inHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 46.0, 42.5, 6.9, math.pi * 0.12, math.pi * 0.8, turn)),
        st('s', metal.light, 0.5, 1.1),
      ]),
      grp('inFill', <Map<String, dynamic>>[
        _latheEl('e', 120, 45.0, 44.5, 7.6, turn),
        st('s', metal.deep, 0.94, 1.9),
        _openingGrad(metal, turn, 120, 45.0, 44.5, 7.6),
      ]),
      grp('rimFill', <Map<String, dynamic>>[
        _latheEl('e', 120, 44.5, 54, 10.5, turn),
        st('s', metal.deep, 0.94, 1.35),
        _gradH(metal, turn, 54, cy: 44.5, shift: 10),
      ]),
    ],
  );

  final Map<String, dynamic> layerDetails = layer(
    ind: 3,
    nm: 'bowl-details',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      grp('underLip', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 51.6, 52, 8.8, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.deep, 0.5, 1.5),
      ]),
      grp('bowlCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[140, 62], <List<double>>[<double>[145, 82, 141, 104, 128, 122]]), turn, 24)),
        st('s', metal.deep, 0.28, 1.3),
        st('k', metal.deep, 0.15, 4.2),
      ]),
      grp('bowlRefl', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[151, 64], <List<double>>[<double>[156, 84, 151, 106, 137, 123]]), turn, 28)),
        st('s', metal.spec, 0.38, 1.15),
        st('k', metal.reflect, 0.34, 3.4),
      ]),
      grp('bowlSpec', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[94, 58], <List<double>>[<double>[87, 76, 88, 98, 100, 120]]), turn, 30)),
        st('s', metal.spec, 0.62, 2.1),
        st('k', metal.spec, 0.22, 5.6),
      ]),
      grp('bowlBounce', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 124.5, 22, 6.0, math.pi * 0.14, math.pi * 0.72, turn)),
        st('s', metal.reflect, 0.42, 1.4),
      ]),
      grp('bowlFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(bowl, turn)),
        st('s', metal.deep, 0.94, 1.35, join: 2),
        _gradH(metal, turn, 55, cy: 82, shift: 12),
      ]),
    ],
  );

  final Map<String, dynamic> layerStem = layer(
    ind: 4,
    nm: 'stem',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      grp('knopHi', <Map<String, dynamic>>[
        _latheEl('e', 116.0, 144.0, 1.5, 2.2, turn, z: 9),
        fl('f', metal.spec, 0.72),
      ]),
      grp('footHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 153.4, 19, 3.4, math.pi * 1.05, math.pi * 0.42, turn)),
        st('s', metal.spec, 0.58, 1.3),
      ]),
      grp('stemLine', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[117.4, 140.0], <List<double>>[<double>[116.4, 144, 116.6, 149, 117.2, 153]]), turn, 8)),
        st('s', metal.spec, 0.5, 1.3),
      ]),
      grp('stemFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(stem, turn)),
        st('s', metal.deep, 0.92, 1.2, join: 2),
        _gradH(metal, turn, 21, cy: 145, shift: 6),
      ]),
    ],
  );

  final Map<String, dynamic> layerHandles = layer(
    ind: 5,
    nm: 'handles',
    parent: 9,
    shapes: _handleGroups(
      _plinthHandleWays,
      metal,
      turn,
      highlightW: 1.3,
      highlightAlpha: 0.58,
    ),
  );

  final Map<String, dynamic> plaque = buildPlaqueGroup(
    metal: metal,
    pips: pips,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: medalPaletteFromMetal(metal),
  );
  final List<Map<String, dynamic>> baseShapes = _boxBaseShapes(
    turn: turn,
    a: 52,
    d: 10,
    yT: 158,
    yB: 258,
    topOv: 4,
    topH: 6,
    botOv: 4,
    botH: 6,
    plaque: plaque,
    metal: metal,
    plaqueDy: -26,
  );
  final Map<String, dynamic> layerBase = layer(
    ind: 6,
    nm: 'plinth',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      _columnGroup(nm: 'colFL', x: -46.5, z: 10, topY: 137, baseY: 253, metal: metal, turn: turn),
      _columnGroup(nm: 'colFR', x: 46.5, z: 10, topY: 137, baseY: 253, metal: metal, turn: turn),
      ...baseShapes,
      _columnGroup(nm: 'colBL', x: -34, z: -10, topY: 137, baseY: 252, metal: metal, turn: turn),
      _columnGroup(nm: 'colBR', x: 34, z: -10, topY: 137, baseY: 252, metal: metal, turn: turn),
    ],
  );

  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 7, style: CelebrateStyle.cup);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 9, style: CelebrateStyle.cup);
  // Shift the shadow index numbering: shadow 8, lift 9 (parent used above).
  return lottieDocument(
    nm: 'cup-plinth-$tier',
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerGlint,
      layerRim,
      layerDetails,
      layerStem,
      layerHandles,
      layerBase,
      layerShadow,
      layerLift,
    ],
  );
}

// ---------------------------------------------------------------------------
// Silver lidded cup with a crown lid on a square dark base (Grand Swiss type)
// ---------------------------------------------------------------------------

VPath _crownFinial() {
  final P p = P();
  p.m(120, 9.2);
  p.c(123.4, 9.2, 125.4, 11.0, 125.4, 13.0);
  p.c(125.4, 15.0, 123.4, 16.2, 122.0, 17.2);
  p.c(121.3, 18.0, 122.0, 18.7, 123.2, 19.2);
  p.c(128.6, 21.2, 129.8, 25.6, 128.2, 28.8);
  p.c(126.8, 31.4, 124.2, 32.6, 123.6, 34.0);
  p.c(126.4, 34.6, 130.6, 35.2, 130.6, 36.6);
  p.c(130.6, 37.8, 126.6, 38.2, 120, 38.2);
  return _symClosed(p.build());
}

VPath _crownDome() {
  final P p = P();
  p.m(120, 35.5);
  p.c(128.5, 35.5, 136.0, 41.0, 140.0, 49.5);
  p.c(142.5, 54.5, 143.5, 60.0, 142.5, 66.0);
  p.c(140.5, 69.5, 133.0, 71.0, 120, 71.0);
  return _symClosed(p.build());
}

VPath _crownBand() {
  final P p = P();
  p.m(120, 49.5);
  p.q(124.2, 59.5, 129.2, 64.2);
  p.q(132.5, 56.5, 136.8, 53.5);
  p.q(141.0, 59.8, 146.2, 64.2);
  p.q(150.5, 56.8, 155.2, 55.2);
  p.q(158.2, 60.0, 159.6, 66.0);
  p.c(161.2, 69.5, 161.2, 78.0, 159.2, 81.5);
  p.c(160.0, 84.2, 157.5, 86.2, 154.5, 87.2);
  p.c(146.5, 90.2, 134.0, 91.5, 120, 91.5);
  return _symClosed(p.build());
}

VPath _crownBowl() {
  final P p = P();
  p.m(120, 86);
  p.c(140, 86, 155.5, 89.0, 157.5, 94.5);
  p.c(158.0, 112, 154.5, 132, 148.0, 148);
  p.c(142.0, 162, 137.5, 174, 135.5, 186);
  p.c(135.0, 190.5, 130, 192.0, 120, 192.0);
  return _symClosed(p.build());
}

VPath _crownFoot() {
  final P p = P();
  p.m(120, 199.5);
  p.c(126.5, 199.5, 132.5, 200.8, 133.4, 203.6);
  p.c(134.5, 206.4, 141.5, 208.0, 143.4, 211.0);
  p.c(144.4, 213.0, 143.4, 214.6, 141.6, 215.6);
  p.c(146.6, 216.6, 147.6, 219.0, 146.0, 221.0);
  p.c(143.0, 222.0, 132.0, 222.4, 120, 222.4);
  return _symClosed(p.build());
}

const List<_HWay> _crownHandleWays = <_HWay>[
  _HWay(38, 84, 0, 2.3),
  _HWay(44, 68, -1, 2.4),
  _HWay(56, 54, -2, 2.5),
  _HWay(68, 61, -3, 2.5),
  _HWay(74, 84, -4, 2.4),
  _HWay(70, 116, -4, 2.3),
  _HWay(61, 148, -3, 2.2),
  _HWay(46, 174, -2, 2.1),
  _HWay(27, 190, 0, 2.0),
];

Map<String, dynamic> _buildCrownLid(String tier, Metal metal, int pips) {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> t = turn.times, cT = turn.cosT;
  final VPath finial = _crownFinial();
  final VPath dome = _crownDome();
  final VPath band = _crownBand();
  final VPath bowl = _crownBowl();
  final VPath foot = _crownFoot();
  final VPath finialRest = _latheAt(finial, 1, 0, 0);
  final VPath domeRest = _latheAt(dome, 1, 0, 0);
  final VPath bandRest = _latheAt(band, 1, 0, 0);
  final VPath bowlRest = _latheAt(bowl, 1, 0, 0);
  final VPath footRest = _latheAt(foot, 1, 0, 0);
  final VPath handleRRest = _ribbonPath(_crownHandleWays, 1, 0, 1);
  final VPath handleLRest = _ribbonPath(_crownHandleWays, -1, 0, 1);

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(ind: 0, metal: metal, style: CelebrateStyle.cup, parent: 10);
  final Map<String, dynamic> layerGlint = buildGlintLayer(
    ind: 1,
    nm: 'glint',
    parent: 10,
    masks: <VPath>[bandRest, domeRest, finialRest, bowlRest, footRest, handleRRest, handleLRest],
  );

  final Map<String, dynamic> layerCrown = layer(
    ind: 2,
    nm: 'crown-lid',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp('finHi', <Map<String, dynamic>>[
        _latheEl('e', 116.0, 25.2, 1.5, 3.2, turn, z: 4.5),
        fl('f', metal.spec, 0.72),
      ]),
      grp('finFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(finial, turn)),
        st('s', metal.deep, 0.92, 1.25, join: 2),
        _gradH(metal, turn, 10, cy: 24, shift: 4),
      ]),
      grp(
        'bandDetails',
        <Map<String, dynamic>>[
          grp('pearls', <Map<String, dynamic>>[
            for (final List<double> pp in const <List<double>>[
              <double>[120, 56.4],
              <double>[136.8, 60.2],
              <double>[155.2, 62.6],
            ])
              elShape('c', pp[0], pp[1], 2.4, 2.4),
            st('s', metal.deep, 0.6, 0.85),
            gfStatic(
              'g',
              <Stop>[Stop(0, metal.spec), Stop(0.45, metal.light), Stop(1, metal.shadow)],
              const <double>[116, 55],
              const <double>[158, 68],
              radial: true,
            ),
          ]),
          grp('bandRoll', <Map<String, dynamic>>[
            shStatic('p', arcPath(120, 82.0, 39.2, 9.2, math.pi * 0.08, math.pi * 0.84)),
            st('s', metal.deep, 0.48, 1.35),
          ]),
          grp('bandRollHi', <Map<String, dynamic>>[
            shStatic('p', arcPath(120, 80.2, 37.2, 8.8, math.pi * 1.06, math.pi * 0.32)),
            st('s', metal.spec, 0.58, 1.35),
          ]),
          grp('bandLines', <Map<String, dynamic>>[
            for (final double x in const <double>[124.8, 140.2, 151.4])
              shStatic('l$x', linePath(x, 71.0 + (x - 120).abs() * 0.10, x, 82.5 + (x - 120).abs() * 0.06)),
            st('s', metal.deep, 0.34, 1.0),
          ]),
          grp('bandEdge', <Map<String, dynamic>>[
            shStatic('p', cubicPath(<double>[129.2, 64.2], <List<double>>[
              <double>[132.5, 56.5, 135.2, 54.2, 136.8, 53.5],
              <double>[138.4, 54.2, 141.0, 59.8, 146.2, 64.2],
              <double>[150.5, 56.8, 153.2, 55.8, 155.2, 55.2],
            ])),
            st('s', metal.spec, 0.55, 1.1),
          ]),
          grp('bandEcho', <Map<String, dynamic>>[
            shStatic('p', cubicPath(<double>[129.2, 68.4], <List<double>>[
              <double>[132.5, 60.8, 135.2, 58.6, 136.8, 58.0],
              <double>[138.4, 58.6, 141.0, 64.0, 146.2, 68.4],
              <double>[150.5, 61.2, 153.2, 60.2, 155.2, 59.8],
            ])),
            st('s', metal.deep, 0.3, 0.95),
          ]),
        ],
        tr: tr(
          a: st2(120, 0),
          p: st2(120, 0),
          s: anim2(t, <double>[for (final double c in cT) 100 * c], <double>[for (int i = 0; i < t.length; i++) 100]),
        ),
      ),
      grp('bandFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(band, turn)),
        st('s', metal.deep, 0.94, 1.3, join: 2),
        _gradH(metal, turn, 41, cy: 74, shift: 9),
      ]),
      grp('domeRib', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[120, 36.5], <List<double>>[<double>[132, 44, 138, 54, 139.5, 67]]), turn, 0)),
        shAnim('p', t, _animPath3(cubicPath(<double>[120, 36.5], <List<double>>[<double>[108, 44, 102, 54, 100.5, 67]]), turn, 0)),
        st('s', metal.deep, 0.26, 1.0),
      ]),
      grp('domeHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(116.5, 46.0, 7.5, 3.2, math.pi * 1.15, math.pi * 0.3, turn)),
        st('s', metal.spec, 0.62, 1.5),
      ]),
      grp('domeFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(dome, turn)),
        st('s', metal.deep, 0.94, 1.3, join: 2),
        _gradH(metal, turn, 25, cy: 55, shift: 7),
      ]),
    ],
  );

  // Collar band under the crown.
  final List<Map<String, dynamic>> collarTicks = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> collarTicksHi = <Map<String, dynamic>>[];
  for (int i = 0; i < 17; i++) {
    final double x = 83.5 + i * 4.6;
    final double tt = (x - 80.8) / 78.4;
    final double sag = 6.6 * tt * (1 - tt);
    collarTicks.add(shStatic('t$i', linePath(x, 88.4 + sag, x, 96.4 + sag)));
    collarTicksHi.add(shStatic('u$i', linePath(x + 0.65, 88.6 + sag, x + 0.65, 96.2 + sag)));
  }
  final VPath collarStrip = (P()
        ..m(80.8, 87.6)
        ..q(120, 94.2, 159.2, 87.6)
        ..l(158.4, 97.4)
        ..q(120, 104.0, 81.6, 97.4)
        ..z())
      .build();
  final Map<String, dynamic> layerCollar = layer(
    ind: 3,
    nm: 'collar',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp(
        'collar',
        <Map<String, dynamic>>[
          grp('ct', <Map<String, dynamic>>[...collarTicks, st('s', metal.deep, 0.36, 0.75)]),
          grp('cth', <Map<String, dynamic>>[...collarTicksHi, st('s', metal.spec, 0.46, 0.65)]),
          grp('ce', <Map<String, dynamic>>[
            shStatic('a', quadPath(80.8, 87.6, 120, 94.2, 159.2, 87.6)),
            shStatic('b', quadPath(81.6, 97.4, 120, 104.0, 158.4, 97.4)),
            st('s', metal.deep, 0.62, 1.15),
          ]),
          grp('cf', <Map<String, dynamic>>[
            shStatic('p', collarStrip),
            st('s', metal.deep, 0.55, 1.05, join: 2),
            gfStatic(
              'g',
              <Stop>[Stop(0, metal.shadow), Stop(0.16, metal.light), Stop(0.30, metal.spec), Stop(0.46, metal.mid), Stop(0.66, metal.shadow), Stop(0.84, metal.reflect), Stop(1, metal.deep)],
              const <double>[80, 93],
              const <double>[160, 97],
            ),
          ]),
        ],
        tr: tr(
          a: st2(120, 0),
          p: st2(120, 0),
          s: anim2(t, <double>[for (final double c in cT) 100 * c], <double>[for (int i = 0; i < t.length; i++) 100]),
        ),
      ),
    ],
  );

  final Map<String, dynamic> layerBowl = layer(
    ind: 4,
    nm: 'bowl',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp('bowlCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[133, 96], <List<double>>[<double>[137, 118, 133, 144, 123, 172]]), turn, 18)),
        st('s', metal.deep, 0.3, 1.3),
        st('k', metal.deep, 0.17, 4.4),
      ]),
      grp('bowlRefl', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[145, 98], <List<double>>[<double>[148, 120, 144, 148, 133, 174]]), turn, 21)),
        st('s', metal.spec, 0.42, 1.1),
        st('k', metal.reflect, 0.36, 3.0),
      ]),
      grp('bowlSpec', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[106, 96], <List<double>>[<double>[102, 118, 102, 146, 108, 172]]), turn, 24)),
        st('s', metal.spec, 0.64, 1.9),
        st('k', metal.spec, 0.24, 5.0),
      ]),
      grp('bowlFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(bowl, turn)),
        st('s', metal.deep, 0.94, 1.3, join: 2),
        _gradH(metal, turn, 39, cy: 130, shift: 10),
      ]),
    ],
  );

  // Lower embossed band around the bowl foot.
  final List<Map<String, dynamic>> lbTicks = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> lbTicksHi = <Map<String, dynamic>>[];
  for (int i = 0; i < 15; i++) {
    final double x = 98.2 + i * 3.1;
    final double tt = (x - 96.4) / 47.2;
    final double sag = 4.0 * tt * (1 - tt);
    lbTicks.add(shStatic('t$i', linePath(x, 188.4 + sag, x, 201.2 + sag)));
    lbTicksHi.add(shStatic('u$i', linePath(x + 0.7, 188.6 + sag, x + 0.7, 201.0 + sag)));
  }
  final VPath lbStrip = (P()
        ..m(96.4, 187.6)
        ..q(120, 191.8, 143.6, 187.6)
        ..l(144.8, 201.6)
        ..q(120, 205.8, 95.2, 201.6)
        ..z())
      .build();
  final Map<String, dynamic> layerLowerBand = layer(
    ind: 5,
    nm: 'lower-band',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp(
        'lowerBand',
        <Map<String, dynamic>>[
          grp('lt', <Map<String, dynamic>>[...lbTicks, st('s', metal.deep, 0.36, 0.75)]),
          grp('lth', <Map<String, dynamic>>[...lbTicksHi, st('s', metal.spec, 0.46, 0.65)]),
          grp('le', <Map<String, dynamic>>[
            shStatic('a', quadPath(96.4, 187.6, 120, 191.8, 143.6, 187.6)),
            shStatic('b', quadPath(95.2, 201.6, 120, 205.8, 144.8, 201.6)),
            st('s', metal.deep, 0.65, 1.2),
          ]),
          grp('lf', <Map<String, dynamic>>[
            shStatic('p', lbStrip),
            st('s', metal.deep, 0.55, 1.05, join: 2),
            gfStatic(
              'g',
              <Stop>[Stop(0, metal.shadow), Stop(0.16, metal.light), Stop(0.30, metal.spec), Stop(0.46, metal.mid), Stop(0.66, metal.shadow), Stop(0.84, metal.reflect), Stop(1, metal.deep)],
              const <double>[95, 194],
              const <double>[145, 199],
            ),
          ]),
        ],
        tr: tr(
          a: st2(120, 0),
          p: st2(120, 0),
          s: anim2(t, <double>[for (final double c in cT) 100 * c], <double>[for (int i = 0; i < t.length; i++) 100]),
        ),
      ),
    ],
  );

  final Map<String, dynamic> layerFoot = layer(
    ind: 6,
    nm: 'foot',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp('footHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 212.4, 20.5, 4.6, math.pi * 1.05, math.pi * 0.42, turn)),
        st('s', metal.spec, 0.6, 1.4),
      ]),
      grp('footSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 215.8, 21.5, 2.8, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.deep, 0.48, 1.2),
      ]),
      grp('footBounce', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 220.0, 23.0, 3.0, math.pi * 0.12, math.pi * 0.76, turn)),
        st('s', metal.reflect, 0.46, 1.2),
      ]),
      grp('footFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(foot, turn)),
        st('s', metal.deep, 0.92, 1.25, join: 2),
        _gradH(metal, turn, 25, cy: 214, shift: 7),
      ]),
    ],
  );

  final Map<String, dynamic> layerHandles = layer(
    ind: 7,
    nm: 'handles',
    parent: 10,
    shapes: _handleGroups(_crownHandleWays, metal, turn, highlightW: 0.95, highlightAlpha: 0.62, dx: -0.5, dy: -0.5),
  );

  final Map<String, dynamic> plaque = buildPlaqueGroup(
    metal: metal,
    pips: pips,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: medalPaletteFromMetal(metal),
  );
  final List<Map<String, dynamic>> baseShapes = _boxBaseShapes(
    turn: turn,
    a: 42,
    d: 10,
    yT: 222,
    yB: 263,
    topOv: 2.5,
    topH: 4,
    botOv: 0,
    botH: 0,
    plaque: plaque,
    metal: metal,
    plaqueDy: 0,
    bottomSlab: false,
  );
  final Map<String, dynamic> layerBase = layer(
    ind: 8,
    nm: 'base',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp('contact', <Map<String, dynamic>>[
        _latheEl('e', 120, 219.8, 22, 4.2, turn),
        gfStatic('g', const <Stop>[Stop(0, 0xFF020203, 0.6), Stop(0.7, kEbonyGrain, 0.3), Stop(1, kEbonyGrain, 0)], const <double>[0, 0], const <double>[25, 0], radial: true),
      ]),
      ...baseShapes,
    ],
  );

  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 9, style: CelebrateStyle.cup);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 10, style: CelebrateStyle.cup);

  return lottieDocument(
    nm: 'cup-crownlid-$tier',
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerGlint,
      layerCrown,
      layerCollar,
      layerBowl,
      layerLowerBand,
      layerFoot,
      layerHandles,
      layerBase,
      layerShadow,
      layerLift,
    ],
  );
}

// ---------------------------------------------------------------------------
// Polished silver presentation cup with scroll handles (Sinquefield type)
// ---------------------------------------------------------------------------

VPath _presBowl() {
  final P p = P();
  p.m(120, 30.5);
  p.c(146.5, 30.5, 168, 34.5, 168, 40);
  p.c(168.6, 42.4, 167.8, 45.2, 166.6, 48.0);
  p.c(163.0, 55.0, 158.0, 65.0, 158.0, 78.0);
  p.c(159.0, 95.0, 158.5, 118.0, 154.0, 140.0);
  p.c(151.5, 153.0, 147.5, 165.0, 143.0, 173.0);
  p.c(138.5, 180.5, 131.5, 187.0, 120, 187.0);
  return _symClosed(p.build());
}

VPath _presStem() {
  final P p = P();
  p.m(120, 186.0);
  p.c(125.0, 186.0, 127.5, 188.0, 127.5, 190.5);
  p.c(127.5, 192.5, 135.0, 193.0, 135.0, 196.5);
  p.c(135.0, 200.0, 130.5, 201.5, 130.5, 204.5);
  p.c(130.5, 208.5, 137.0, 212.0, 140.0, 216.0);
  p.c(140.5, 218.5, 134.0, 220.2, 120, 220.6);
  return _symClosed(p.build());
}

VPath _presFoot() {
  final P p = P();
  p.m(120, 214.8);
  p.c(135.5, 214.8, 148.0, 216.8, 148.0, 219.5);
  p.c(149.0, 220.4, 149.0, 224.0, 148.0, 225.0);
  p.c(153.5, 225.3, 157.5, 226.2, 158.5, 228.0);
  p.c(159.5, 229.0, 159.5, 231.2, 158.5, 232.4);
  p.c(162.5, 232.6, 165.8, 233.2, 166.2, 234.8);
  p.c(167.0, 237.0, 167.0, 257.5, 166.2, 259.2);
  p.c(168.8, 260.0, 169.6, 261.4, 169.6, 262.6);
  p.c(169.6, 264.6, 148.0, 265.6, 120, 265.6);
  return _symClosed(p.build());
}

const List<_HWay> _presHandleWays = <_HWay>[
  _HWay(44, 47, 0, 3.4),
  _HWay(54, 38, -1, 3.8),
  _HWay(67, 36, -2, 3.8),
  _HWay(78, 45, -3, 3.6),
  _HWay(82, 66, -4, 3.4),
  _HWay(80, 94, -4, 3.2),
  _HWay(71, 122, -4, 3.0),
  _HWay(58, 140, -3, 2.9),
  _HWay(44, 151, -2, 3.0),
  _HWay(30, 156, -1, 3.1),
];

Map<String, dynamic> _buildPresentation(String tier, Metal metal, int pips) {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> t = turn.times, sT = turn.sinT, cT = turn.cosT;
  final VPath bowl = _presBowl();
  final VPath stem = _presStem();
  final VPath foot = _presFoot();
  final VPath bowlRest = _latheAt(bowl, 1, 0, 0);
  final VPath stemRest = _latheAt(stem, 1, 0, 0);
  final VPath footRest = _latheAt(foot, 1, 0, 0);
  final VPath handleRRest = _ribbonPath(_presHandleWays, 1, 0, 1);
  final VPath handleLRest = _ribbonPath(_presHandleWays, -1, 0, 1);

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(ind: 0, metal: metal, style: CelebrateStyle.cup, parent: 9);
  final Map<String, dynamic> layerGlint = buildGlintLayer(
    ind: 1,
    nm: 'glint',
    parent: 9,
    masks: <VPath>[bowlRest, stemRest, footRest, handleRRest, handleLRest],
  );

  final Map<String, dynamic> layerRim = layer(
    ind: 2,
    nm: 'rim',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      grp('lipHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 40, 46.8, 9.2, math.pi * 1.05, math.pi * 0.44, turn)),
        st('s', metal.spec, 0.66, 1.5),
      ]),
      grp('inHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 41.4, 37.5, 6.0, math.pi * 0.12, math.pi * 0.8, turn)),
        st('s', metal.light, 0.5, 1.0),
      ]),
      grp('inFill', <Map<String, dynamic>>[
        _latheEl('e', 120, 40.6, 39.5, 6.8, turn),
        st('s', metal.deep, 0.94, 1.8),
        _openingGrad(metal, turn, 120, 40.6, 39.5, 6.8),
      ]),
      grp('rimFill', <Map<String, dynamic>>[
        _latheEl('e', 120, 40, 48, 9.5, turn),
        st('s', metal.deep, 0.94, 1.35),
        _gradH(metal, turn, 48, cy: 40, shift: 10),
      ]),
    ],
  );

  final Map<String, dynamic> layerDetails = layer(
    ind: 3,
    nm: 'bowl-details',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      grp('underLip', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 47.6, 45.5, 8.4, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.deep, 0.55, 1.6),
      ]),
      grp('beltSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 65.0, 39.4, 8.0, math.pi * 0.04, math.pi * 0.92, turn)),
        st('s', metal.deep, 0.34, 1.0),
      ]),
      grp('beltHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 66.8, 39.0, 8.0, math.pi * 0.04, math.pi * 0.92, turn)),
        st('s', metal.spec, 0.4, 0.9),
      ]),
      grp('bowlCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[130, 54], <List<double>>[<double>[136, 86, 133, 126, 118, 172]]), turn, 24)),
        st('s', metal.deep, 0.34, 1.4),
        st('k', metal.deep, 0.22, 6.2),
      ]),
      grp('bowlRefl', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[147, 56], <List<double>>[<double>[153, 86, 149, 122, 133, 164]]), turn, 30)),
        st('s', metal.spec, 0.48, 1.2),
        st('k', metal.reflect, 0.42, 3.6),
      ]),
      grp('bowlSpec', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[93, 54], <List<double>>[<double>[87, 82, 90, 116, 103, 150]]), turn, 32)),
        st('s', metal.spec, 0.72, 2.3),
        st('k', metal.spec, 0.28, 6.6),
      ]),
      grp('bowlSpec2', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[110, 70], <List<double>>[<double>[107, 96, 109, 124, 117, 154]]), turn, 34)),
        st('s', metal.spec, 0.4, 1.3),
      ]),
      grp('lowerLine', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 162.0, 28.5, 6.2, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.deep, 0.26, 0.95),
      ]),
      grp('lowerLineHi', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 163.4, 28.2, 6.2, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.spec, 0.3, 0.85),
      ]),
      grp('bowlBounce', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 176.0, 18, 4.8, math.pi * 0.18, math.pi * 0.64, turn)),
        st('s', metal.reflect, 0.42, 1.2),
      ]),
      grp('bowlFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(bowl, turn)),
        st('s', metal.deep, 0.94, 1.35, join: 2),
        _gradH(metal, turn, 49, cy: 112, shift: 12),
      ]),
    ],
  );

  final Map<String, dynamic> layerStem = layer(
    ind: 4,
    nm: 'stem',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      grp('knopHi', <Map<String, dynamic>>[
        _latheEl('e', 116.0, 198.8, 1.6, 2.4, turn, z: 10),
        fl('f', metal.spec, 0.75),
      ]),
      grp('stemLine', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(cubicPath(<double>[117.2, 191.0], <List<double>>[<double>[116.0, 196, 116.4, 204, 117.2, 212]]), turn, 9)),
        st('s', metal.spec, 0.52, 1.4),
      ]),
      grp('stemFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(stem, turn)),
        st('s', metal.deep, 0.92, 1.25, join: 2),
        _gradH(metal, turn, 18, cy: 204, shift: 6),
      ]),
    ],
  );

  final VPath drumStreak = cubicPath(<double>[94, 239.5], <List<double>>[<double>[91.5, 245, 91.5, 252, 94.5, 258]]);
  final VPath drumStreak2 = cubicPath(<double>[148, 240.0], <List<double>>[<double>[150.2, 245, 150.0, 252, 147.8, 258]]);
  final VPath drumCore = cubicPath(<double>[124, 238.0], <List<double>>[<double>[128, 246, 128, 252, 125, 259]]);
  final Map<String, dynamic> plaque = buildPlaqueGroup(
    metal: metal,
    pips: pips,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: medalPaletteFromMetal(metal),
  );

  final Map<String, dynamic> layerFoot = layer(
    ind: 5,
    nm: 'foot',
    parent: 9,
    shapes: <Map<String, dynamic>>[
      plaque,
      grp('drumCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(drumCore, turn, 22)),
        st('s', metal.deep, 0.3, 4.2),
      ]),
      grp('drumStreak', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(drumStreak, turn, 36)),
        st('s', metal.spec, 0.56, 3.2),
      ]),
      grp('drumStreakCore', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(drumStreak, turn, 36)),
        st('s', metal.spec, 0.7, 1.0),
      ]),
      grp('drumStreak2', <Map<String, dynamic>>[
        shAnim('p', t, _animPath3(drumStreak2, turn, 32)),
        st('s', metal.reflect, 0.34, 2.2),
      ]),
      grp('step1Top', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 219.5, 27.2, 4.8, math.pi * 1.05, math.pi * 0.44, turn)),
        st('s', metal.spec, 0.62, 1.35),
      ]),
      grp('step1Front', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 221.0, 27.6, 4.8, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.deep, 0.46, 1.3),
      ]),
      grp('step2Front', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 228.6, 37.6, 6.4, math.pi * 0.06, math.pi * 0.88, turn)),
        st('s', metal.deep, 0.42, 1.3),
      ]),
      grp('drumTop', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 235.2, 45.4, 8.0, math.pi * 0.06, math.pi * 0.88, turn)),
        st('s', metal.spec, 0.62, 1.5),
      ]),
      grp('drumTopSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 235.6, 45.4, 8.0, math.pi * 0.09, math.pi * 0.82, turn)),
        st('s', metal.deep, 0.4, 1.3),
      ]),
      grp('baseLip', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 260.2, 47.6, 3.2, math.pi * 1.05, math.pi * 0.42, turn)),
        st('s', metal.reflect, 0.5, 1.25),
      ]),
      grp('baseSh', <Map<String, dynamic>>[
        shAnim('p', t, _animArc(120, 261.4, 48.0, 3.4, math.pi * 0.08, math.pi * 0.84, turn)),
        st('s', metal.deep, 0.46, 1.35),
      ]),
      grp('footFill', <Map<String, dynamic>>[
        shAnim('p', t, _animLathe(foot, turn)),
        st('s', metal.deep, 0.94, 1.35, join: 2),
        _gradH(metal, turn, 48, cy: 248, shift: 10),
      ]),
    ],
  );

  final Map<String, dynamic> layerHandles = layer(
    ind: 6,
    nm: 'handles',
    parent: 9,
    shapes: _handleGroups(
      _presHandleWays,
      metal,
      turn,
      highlightW: 1.25,
      highlightAlpha: 0.62,
      extras: (double side) {
        return <Map<String, dynamic>>[
          grp(
            'ball',
            <Map<String, dynamic>>[
              grp('bs', <Map<String, dynamic>>[
                elShape('c', 0, 0, 4.8, 4.8),
                st('s', metal.deep, 0.85, 1.1),
              ]),
              grp('bf', <Map<String, dynamic>>[
                elShape('c', 0, 0, 4.4, 4.4),
                gfStatic(
                  'g',
                  <Stop>[Stop(0, metal.spec), Stop(0.4, metal.light), Stop(0.75, metal.mid), Stop(1, metal.shadow)],
                  const <double>[-2.2, -2.2],
                  const <double>[2.6, 2.6],
                  radial: true,
                ),
              ]),
              grp('bh', <Map<String, dynamic>>[
                elShape('c', -1.4, -1.5, 1.2, 1.2),
                fl('f', metal.spec, 0.9),
              ]),
            ],
            tr: tr(
              p: anim2(t, <double>[for (int i = 0; i < t.length; i++) 120 + side * 30 * cT[i] - 1 * sT[i]], <double>[for (int i = 0; i < t.length; i++) 156]),
            ),
          ),
        ];
      },
    ),
  );

  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 7, style: CelebrateStyle.cup);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 9, style: CelebrateStyle.cup);
  return lottieDocument(
    nm: 'cup-presentation-$tier',
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerGlint,
      layerRim,
      layerDetails,
      layerStem,
      layerFoot,
      layerHandles,
      layerShadow,
      layerLift,
    ],
  );
}

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'urn-lidded-1', build: () => _buildUrn('1', kSilver, 1)),
  TrophyArt(key: 'urn-lidded-2', build: () => _buildUrn('2', kCoolSilver, 2)),
  TrophyArt(key: 'urn-lidded-3', build: () => _buildUrn('3', kBronze, 3)),
  TrophyArt(key: 'urn-gold-1', build: () => _buildUrn('gold-1', kGold, 1)),
  TrophyArt(key: 'urn-gold-2', build: () => _buildUrn('gold-2', kGold, 2)),
  TrophyArt(key: 'urn-gold-3', build: () => _buildUrn('gold-3', kGold, 3)),
  TrophyArt(key: 'cup-plinth-1', build: () => _buildPlinthCup('1', kGold, 1)),
  TrophyArt(key: 'cup-plinth-2', build: () => _buildPlinthCup('2', kSilver, 2)),
  TrophyArt(key: 'cup-plinth-3', build: () => _buildPlinthCup('3', kBronze, 3)),
  TrophyArt(key: 'cup-crownlid-1', build: () => _buildCrownLid('1', kSilver, 1)),
  TrophyArt(key: 'cup-presentation-1', build: () => _buildPresentation('1', kPolishSilver, 1)),
];

