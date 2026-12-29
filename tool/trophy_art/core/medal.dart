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
// Medal geometry, disc, cradle ribbon arms and builder
// ---------------------------------------------------------------------------

const double kMedalCx = 120.0;
const double kDiscCy = 124.0;
const double kDiscR = 82.0;
const double kDiscT = 7.0;

final TurnTrack _medalTrack = TurnTrack.fine;
final List<MedalPose> _medalPoses = <MedalPose>[
  for (final double t in _medalTrack.times) MedalPose(yawAtFrame(t)),
];

class MedalPose {
  MedalPose(this.yaw)
      : sinY = math.sin(yaw),
        cosY = math.cos(yaw);
  final double yaw, sinY, cosY;
  double get faceCx => kMedalCx + kDiscT * sinY;
  double get backCx => kMedalCx - kDiscT * sinY;
  double get rx => kDiscR * cosY;
  double get faceShift => kDiscT * sinY;
  double get sgn => yaw >= 0 ? 1.0 : -1.0;
}

Map<String, dynamic> _turnProp(List<double> Function(MedalPose) f) {
  final List<double> times = _medalTrack.times;
  final List<List<double>> vals = <List<double>>[for (final MedalPose p in _medalPoses) f(p)];
  if (vals.first.length == 1) {
    return anim1(times, <double>[for (final List<double> v in vals) v[0]]);
  }
  return anim2(
    times,
    <double>[for (final List<double> v in vals) v[0]],
    <double>[for (final List<double> v in vals) v[1]],
  );
}

Map<String, dynamic> _turnPath(VPath Function(MedalPose) f) =>
    shAnim('p', _medalTrack.times, <VPath>[for (final MedalPose p in _medalPoses) f(p)]);

VPath _closedNodes(List<VNode> nodes) => VPath(List<VNode>.unmodifiable(nodes), true);

List<Stop> _stops(List<double> pos, List<int> cols, [List<double>? alphas]) => <Stop>[
  for (int i = 0; i < pos.length; i++) Stop(pos[i], cols[i], alphas == null ? 1.0 : alphas[i]),
];

// Struck rook relief (22 symmetric vertices), local to the face group.
const List<List<double>> kRookPts = <List<double>>[
  <double>[-21, -29], <double>[-10.5, -29], <double>[-10.5, -20.5], <double>[-5.25, -20.5], <double>[-5.25, -29],
  <double>[5.25, -29], <double>[5.25, -20.5], <double>[10.5, -20.5], <double>[10.5, -29], <double>[21, -29],
  <double>[21, -15.5], <double>[17.5, -11.5], <double>[15, -11.5], <double>[16.5, 18], <double>[22, 24],
  <double>[22, 29], <double>[-22, 29], <double>[-22, 24], <double>[-16.5, 18], <double>[-15, -11.5],
  <double>[-17.5, -11.5], <double>[-21, -15.5],
];

VPath rookLocalPath() => poly(<List<double>>[for (final List<double> p in kRookPts) <double>[p[0], p[1] - 1.0]]);

VPath rookLayerPath() => shifted(poly(kRookPts), kMedalCx, kDiscCy - 1.0);

// Cradle arm centreline.
const List<List<double>> kArmLocal = <List<double>>[
  <double>[27.0, 234.0], <double>[27.5, 222.0], <double>[31.0, 209.0], <double>[40.0, 197.0],
  <double>[53.0, 188.0], <double>[63.0, 180.0], <double>[70.0, 171.0], <double>[72.5, 162.0],
  <double>[71.5, 154.5],
];
const List<double> kArmHalfW = <double>[3.9, 3.7, 3.5, 3.3, 3.0, 2.8, 2.5, 2.2, 0.8];
const List<double> kArmBlend = <double>[0.0, 0.0, 0.05, 0.35, 0.70, 1.0, 1.0, 1.0, 1.0];

List<List<double>> armCenter(int side, MedalPose p) => <List<double>>[
  for (int i = 0; i < kArmLocal.length; i++)
    <double>[
      kMedalCx + side * kArmLocal[i][0] * p.cosY + p.faceShift * kArmBlend[i],
      kArmLocal[i][1],
    ],
];

VPath armRibbon(int side, MedalPose p) {
  final List<List<double>> pts = armCenter(side, p);
  final List<List<double>> left = <List<double>>[];
  final List<List<double>> right = <List<double>>[];
  for (int i = 0; i < pts.length; i++) {
    final List<double> prev = pts[math.max(i - 1, 0)];
    final List<double> next = pts[math.min(i + 1, pts.length - 1)];
    final double tx = next[0] - prev[0], ty = next[1] - prev[1];
    final double len = math.sqrt(tx * tx + ty * ty);
    final double nx = -ty / len, ny = tx / len;
    final double w = kArmHalfW[i];
    left.add(<double>[pts[i][0] + nx * w, pts[i][1] + ny * w]);
    right.add(<double>[pts[i][0] - nx * w, pts[i][1] - ny * w]);
  }
  return poly(<List<double>>[...left, ...right.reversed]);
}

VPath armRidge(int side, MedalPose p) => poly(armCenter(side, p).sublist(1, 8), closed: false);

VPath armClawHi(int side, MedalPose p) {
  final double s = side.toDouble();
  final double shift = p.faceShift;
  return quadPath(
    kMedalCx + s * 63 * p.cosY + shift,
    181,
    kMedalCx + s * 73 * p.cosY + shift,
    171,
    kMedalCx + s * 71.5 * p.cosY + shift,
    155,
  );
}

// Union silhouette of the front and back ellipses for the disc side wall.
VPath sidewallPath(MedalPose p) {
  final double kx = kKappa * p.rx, ky = kKappa * kDiscR;
  final double cxR = math.max(p.faceCx, p.backCx);
  final double cxL = math.min(p.faceCx, p.backCx);
  VNode v(double x, double y, double ix, double iy, double ox, double oy) {
    final VNode n = VNode(x, y);
    n.ix = ix;
    n.iy = iy;
    n.ox = ox;
    n.oy = oy;
    return n;
  }

  return _closedNodes(<VNode>[
    v(cxR, kDiscCy - kDiscR, 0, 0, kx, 0),
    v(cxR + p.rx, kDiscCy, 0, -ky, 0, ky),
    v(cxR, kDiscCy + kDiscR, kx, 0, 0, 0),
    v(cxL, kDiscCy + kDiscR, 0, 0, -kx, 0),
    v(cxL - p.rx, kDiscCy, 0, ky, 0, -ky),
    v(cxL, kDiscCy - kDiscR, -kx, 0, 0, 0),
  ]);
}

List<double> sideGradStart(MedalPose p) => <double>[p.backCx - p.sgn * p.rx, kDiscCy];
List<double> sideGradEnd(MedalPose p) {
  final double sx = p.backCx - p.sgn * p.rx;
  double ex = p.faceCx - p.sgn * p.rx;
  if ((ex - sx).abs() < 0.75) ex = sx + 0.75 * p.sgn;
  return <double>[ex, kDiscCy];
}

VPath reedPath(MedalPose p, double gammaDeg, int half) {
  final double g = gammaDeg * kDeg;
  final double y = kDiscCy + half * kDiscR * math.sin(g);
  final double x0 = p.backCx - p.sgn * p.rx * math.cos(g);
  final double x1 = p.faceCx - p.sgn * p.rx * math.cos(g);
  return poly(<List<double>>[<double>[x0, y], <double>[x1, y]], closed: false);
}

List<double> faceLocal(MedalPose p, double x, double y) => <double>[
  (x - p.faceCx) / p.cosY,
  y - kDiscCy,
];

List<double> _bandS(MedalPose ps) {
  final double psi = -125 * kDeg + ps.yaw * 0.75;
  final List<double> c = faceLocal(ps, ps.faceCx + 0.40 * ps.rx * math.cos(psi), kDiscCy + 0.40 * kDiscR * math.sin(psi));
  return <double>[c[0] + math.sin(psi) * 62 / ps.cosY, c[1] - math.cos(psi) * 62];
}

List<double> _bandE(MedalPose ps) {
  final double psi = -125 * kDeg + ps.yaw * 0.75;
  final List<double> c = faceLocal(ps, ps.faceCx + 0.40 * ps.rx * math.cos(psi), kDiscCy + 0.40 * kDiscR * math.sin(psi));
  return <double>[c[0] - math.sin(psi) * 62 / ps.cosY, c[1] + math.cos(psi) * 62];
}

// ---------------------------------------------------------------------------
// Layers
// ---------------------------------------------------------------------------

Map<String, dynamic> buildMedalDiscFaceLayer(MedalPalette p, {required int ind, required int parent, String nm = 'disc-face'}) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  final VPath rook = rookLocalPath();

  items.add(grp('base', <Map<String, dynamic>>[
    elShape('e', 0, 0, 82, 82),
    gfStatic(
      'g',
      _stops(const <double>[0, 0.12, 0.30, 0.48, 0.62, 0.74, 0.88, 1], <int>[p.hi, p.bright, p.mid, p.shade, p.deep, p.shade, p.refl, p.mid]),
      const <double>[-66, -76],
      const <double>[66, 76],
    ),
  ]));

  items.add(grp('sheen', <Map<String, dynamic>>[
    elShape('e', 0, 0, 82, 82),
    gfStatic(
      'g',
      _stops(const <double>[0, 0.22, 0.42, 0.60, 0.80, 1], <int>[p.hi, p.hi, p.hi, p.core, p.core, p.core], const <double>[0.56, 0.24, 0, 0, 0.30, 0.48]),
      const <double>[-58, -68],
      const <double>[58, 68],
    ),
  ]));

  items.add(grp('band', <Map<String, dynamic>>[
    elShape('e', 0, 0, 82, 82),
    gfStatic(
      'g',
      _stops(const <double>[0, 0.26, 0.40, 0.50, 0.60, 0.74, 1], <int>[p.hi, p.hi, p.hi, p.hi, p.hi, p.hi, p.hi], const <double>[0, 0, 0.22, 0.60, 0.22, 0, 0]),
      const <double>[-30, -60],
      const <double>[30, 0],
      sProp: _turnProp(_bandS),
      eProp: _turnProp(_bandE),
    ),
  ]));

  const List<double> ringR = <double>[11, 17.9, 24.8, 31.7, 38.6, 45.5, 52.4, 59.3, 66.2, 73.1];
  for (int i = 0; i < ringR.length; i++) {
    items.add(grp('br$i', <Map<String, dynamic>>[
      elShape('e', 0, 0, ringR[i], ringR[i]),
      st('s', i.isEven ? p.hi : p.core, i.isEven ? 0.075 : 0.06, 0.85, cap: 1, join: 1),
    ]));
  }

  items.add(grp('bevel', <Map<String, dynamic>>[
    elShape('e', 0, 0, 78.75, 78.75),
    gsStatic(
      'g',
      _stops(const <double>[0, 0.10, 0.24, 0.38, 0.5, 0.62, 0.76, 0.9, 1], <int>[p.hi, p.bright, p.mid, p.shade, p.deep, p.shade, p.refl, p.bright, p.hi]),
      const <double>[-62, -62],
      const <double>[62, 62],
      6.5,
      sProp: _turnProp((MedalPose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.6;
        return <double>[-88 * math.cos(phi), -88 * math.sin(phi)];
      }),
      eProp: _turnProp((MedalPose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.6;
        return <double>[88 * math.cos(phi), 88 * math.sin(phi)];
      }),
    ),
  ]));

  items.add(grp('mint', <Map<String, dynamic>>[
    elShape('e', 0, 0, 78.5, 78.5),
    st('s', p.core, 0.34, 3.8, cap: 1, join: 1, dash: const <double>[1.25, 9.0]),
  ]));

  items.add(grp('bevD', <Map<String, dynamic>>[
    elShape('e', 0, 0, 75.5, 75.5),
    st('s', p.core, 0.62, 1.5, cap: 1, join: 1),
  ]));
  items.add(grp('bevH', <Map<String, dynamic>>[
    elShape('e', 0, 0, 74.4, 74.4),
    st('s', p.hi, 0.45, 1.0, cap: 1, join: 1),
  ]));

  items.add(grp('grvD', <Map<String, dynamic>>[
    elShape('e', 0, 0, 56, 56),
    st('s', p.core, 0.36, 1.3, cap: 1, join: 1),
  ]));
  items.add(grp('grvH', <Map<String, dynamic>>[
    elShape('e', 0.6, 0.8, 56, 56),
    st('s', p.hi, 0.30, 1.0, cap: 1, join: 1),
  ]));

  items.add(grp('platSh', <Map<String, dynamic>>[
    elShape('e', 2.2, 3.2, 51, 51),
    fl('f', p.core, 0.40),
  ]));
  items.add(grp('plateau', <Map<String, dynamic>>[
    elShape('e', 0, 0, 50, 50),
    gfStatic(
      'g',
      _stops(const <double>[0, 0.5, 1], <int>[p.hi, p.hi, p.core], const <double>[0.22, 0.04, 0.10]),
      const <double>[-50, -50],
      const <double>[50, 50],
    ),
  ]));
  items.add(grp('platRim', <Map<String, dynamic>>[
    elShape('e', 0, 0, 50, 50),
    gsStatic(
      'g',
      _stops(const <double>[0, 0.24, 0.40, 0.60, 0.76, 1], <int>[p.hi, p.hi, p.hi, p.core, p.core, p.core], const <double>[0.85, 0.85, 0, 0, 0.55, 0.55]),
      const <double>[-50, -50],
      const <double>[50, 50],
      2.0,
    ),
  ]));

  items.add(grp('rookHi', <Map<String, dynamic>>[
    shStatic('p', shifted(rook, 0, 1.8)),
    st('s', p.hi, 0.58, 1.6, cap: 1, join: 1),
  ]));
  items.add(grp('rookCav', <Map<String, dynamic>>[
    shStatic('p', rook),
    gfStatic(
      'g',
      _stops(const <double>[0, 0.35, 0.7, 1], <int>[toward(p.mid, p.shade, 0.35), p.shade, toward(p.shade, p.deep, 0.6), p.deep]),
      const <double>[-20, -31],
      const <double>[20, 29],
    ),
  ]));
  items.add(grp('rookD', <Map<String, dynamic>>[
    shStatic('p', rook),
    st('s', p.core, 0.92, 2.4, cap: 1, join: 1),
  ]));

  items.add(grp('rimD', <Map<String, dynamic>>[
    elShape('e', 0, 0, 81.35, 81.35),
    st('s', p.edge, 0.62, 1.3, cap: 1, join: 1),
  ]));
  items.add(grp('rimH', <Map<String, dynamic>>[
    elShape('e', 0, 0, 80.5, 80.5),
    gsStatic(
      'g',
      _stops(const <double>[0, 0.24, 0.40, 0.60, 0.78, 1], <int>[p.hi, p.hi, p.hi, p.hi, p.reflHi, p.reflHi], const <double>[0.9, 0.9, 0, 0, 0.65, 0.65]),
      const <double>[-64, -64],
      const <double>[64, 64],
      1.8,
      sProp: _turnProp((MedalPose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.5;
        return <double>[-90 * math.cos(phi), -90 * math.sin(phi)];
      }),
      eProp: _turnProp((MedalPose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.5;
        return <double>[90 * math.cos(phi), 90 * math.sin(phi)];
      }),
    ),
  ]));

  return layer(
    ind: ind,
    nm: nm,
    parent: parent,
    shapes: <Map<String, dynamic>>[
      grp(
        'face',
        items.reversed.toList(),
        tr: tr(
          p: _turnProp((MedalPose ps) => <double>[ps.faceCx, kDiscCy]),
          s: _turnProp((MedalPose ps) => <double>[100 * ps.cosY, 100]),
        ),
      ),
    ],
  );
}

Map<String, dynamic> buildMedalDiscEdgeLayer(MedalPalette p, {required int ind, required int parent, String nm = 'disc-edge'}) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  items.add(grp('edge', <Map<String, dynamic>>[
    _turnPath(sidewallPath),
    flAnim('f', p.core, _turnProp((MedalPose ps) => <double>[tidy(30 * math.max(0.0, -ps.sinY) / math.sin(kMaxYawDeg * kDeg), 1).toDouble()])),
    gfStatic(
      'g',
      _stops(const <double>[0, 0.16, 0.40, 0.68, 0.86, 1], <int>[toward(p.edge, p.core, 0.3), p.deep, p.shade, p.bright, p.hi, p.bright]),
      const <double>[52, 124],
      const <double>[56, 124],
      sProp: _turnProp(sideGradStart),
      eProp: _turnProp(sideGradEnd),
    ),
  ]));

  final Map<String, dynamic> knurlStyle = st('s', p.hi, 0.62, 2.4, cap: 1, join: 1, dash: const <double>[1.4, 3.2]);
  final Map<String, dynamic> knurlR = grp('knurlR', <Map<String, dynamic>>[
    shStatic('p', ellipseArcPath(0, 0, 78.5, 78.5, -42 * kDeg, 42 * kDeg, 3)),
    knurlStyle,
  ]);
  final Map<String, dynamic> knurlL = grp('knurlL', <Map<String, dynamic>>[
    shStatic('p', ellipseArcPath(0, 0, 78.5, 78.5, 138 * kDeg, 222 * kDeg, 3)),
    knurlStyle,
  ]);
  items.add(grp(
    'knurl',
    <Map<String, dynamic>>[knurlL, knurlR],
    tr: tr(
      p: _turnProp((MedalPose ps) => <double>[ps.backCx, kDiscCy]),
      s: _turnProp((MedalPose ps) => <double>[100 * ps.cosY, 100]),
    ),
  ));

  return layer(ind: ind, nm: nm, parent: parent, shapes: items.reversed.toList());
}

Map<String, dynamic> buildMedalArmsLayer(MedalPalette p, {required int ind, required int parent, String nm = 'arms'}) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  final List<double> times = _medalTrack.times;

  for (final int side in const <int>[-1, 1]) {
    final double s = side.toDouble();
    final double lit = side == -1 ? 0.92 : 0.84;
    int dim(int c) => toward(p.core, c, lit);
    final String tag = side == -1 ? 'L' : 'R';

    items.add(grp('pad$tag', <Map<String, dynamic>>[
      elShape('e', 0, 0, 8.5, 3.7, pAnim: _turnProp((MedalPose ps) => <double>[kMedalCx + s * 27 * ps.cosY, 234.5])),
      st('s', p.core, 0.85, 1.2, cap: 1, join: 1),
      gfStatic(
        'g',
        _stops(const <double>[0, 0.45, 1], <int>[dim(p.bright), dim(p.mid), dim(p.deep)]),
        <double>[kMedalCx + s * 27 - 8.5, 230.8],
        <double>[kMedalCx + s * 27 + 8.5, 238.2],
      ),
    ]));

    items.add(grp('arm$tag', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (final MedalPose ps in _medalPoses) armRibbon(side, ps)]),
      st('s', p.edge, 0.78, 1.1, cap: 1, join: 2),
      gfStatic(
        'g',
        _stops(const <double>[0, 0.34, 0.70, 1], <int>[dim(p.bright), dim(p.mid), dim(p.shade), dim(p.deep)]),
        <double>[kMedalCx + s * 71.5, 154],
        <double>[kMedalCx + s * 27, 236],
      ),
    ]));

    items.add(grp('ridge$tag', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (final MedalPose ps in _medalPoses) armRidge(side, ps)]),
      st('s', dim(p.hi), 0.42, 1.7, cap: 2, join: 2),
    ]));

    items.add(grp('claw$tag', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (final MedalPose ps in _medalPoses) armClawHi(side, ps)]),
      st('s', dim(p.hi), 0.74, 1.5, cap: 2, join: 1),
    ]));

    items.add(grp('rivet$tag', <Map<String, dynamic>>[
      elShape('e', 0, 0, 2.2, 2.2, pAnim: _turnProp((MedalPose ps) => <double>[kMedalCx + s * 71.5 * ps.cosY + ps.faceShift, 158.5])),
      st('s', p.core, 0.85, 0.9, cap: 1, join: 1),
      gfStatic(
        'g',
        _stops(const <double>[0, 0.55, 1], <int>[dim(p.hi), dim(p.bright), dim(p.mid)]),
        <double>[kMedalCx + s * 71.5 - 0.8, 157.6],
        <double>[kMedalCx + s * 71.5 + 1.2, 159.8],
        radial: true,
      ),
    ]));
  }

  return layer(ind: ind, nm: nm, parent: parent, shapes: items.reversed.toList());
}

Map<String, dynamic> buildMedal(MedalPalette p, int pipCount) {
  final VPath faceMaskEllipse = ovalPath(kMedalCx, kDiscCy, kDiscR, kDiscR);
  final VPath rookMask = rookLayerPath();
  final VPath leftArm = armRibbon(-1, MedalPose(0));
  final VPath rightArm = armRibbon(1, MedalPose(0));
  final TurnTrack turn = _medalTrack;
  final BaseGeometry geom = BaseGeometry.turned();

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(
    ind: 1,
    metal: kGold,
    style: CelebrateStyle.medal,
    medalPalette: p,
  );
  final Map<String, dynamic> layerGlintArms = buildGlintLayer(
    ind: 2,
    nm: 'glint-arms',
    parent: 10,
    masks: <VPath>[leftArm, rightArm],
  );
  final Map<String, dynamic> layerGlintFace = buildGlintLayer(
    ind: 3,
    nm: 'glint-face',
    parent: 10,
    maskItems: <Map<String, dynamic>>[maskItem('a', faceMaskEllipse), maskItem('s', rookMask)],
  );
  final Map<String, dynamic> layerArms = buildMedalArmsLayer(p, ind: 4, parent: 10);
  final Map<String, dynamic> layerFace = buildMedalDiscFaceLayer(p, ind: 5, parent: 10);
  final Map<String, dynamic> layerEdge = buildMedalDiscEdgeLayer(p, ind: 6, parent: 10);
  final Map<String, dynamic> layerBaseTop = buildBaseTopLayer(
    ind: 7,
    parent: 10,
    metal: kGold,
    pips: pipCount,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: p,
    geometry: geom,
    nm: 'base-top',
  );
  final List<Map<String, dynamic>> baseBodyLayers = buildBaseBodyLayers(
    bodyInd: 8,
    parent: 10,
    metal: kGold,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: p,
    geometry: geom,
    bodyNm: 'base-body',
  );
  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 9, style: CelebrateStyle.medal);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 10, style: CelebrateStyle.medal);

  return lottieDocument(
    nm: 'medal-${p.name}',
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerGlintArms,
      layerGlintFace,
      layerArms,
      layerFace,
      layerEdge,
      layerBaseTop,
      ...baseBodyLayers,
      layerShadow,
      layerLift,
    ],
  );
}
