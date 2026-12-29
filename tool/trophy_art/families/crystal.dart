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
// Clear crystal and glass awards. Thick polished glass on a near-black field:
// bevelled edges, inner refraction facets, bright edge lines, cool tint.
// ---------------------------------------------------------------------------

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'crystal-obelisk-1', build: _buildObelisk),
  TrophyArt(key: 'crystal-pane-1', build: _buildPane),
  TrophyArt(key: 'crystal-norway-1', build: _buildNorway),
  TrophyArt(key: 'crystal-block-1', build: _buildCube),
  TrophyArt(key: 'glass-slab-1', build: () => _buildSlab(1.0, kGold, 1, 238.0, 3.9, 11.5)),
  TrophyArt(key: 'glass-slab-2', build: () => _buildSlab(0.86, kSilver, 2, 241.0, 3.5, 11.0)),
  TrophyArt(key: 'glass-slab-3', build: () => _buildSlab(0.74, kBronze, 3, 243.5, 3.1, 10.4)),
];

// ---------------------------------------------------------------------------
// Palette
// ---------------------------------------------------------------------------

const int _ink = 0xFF050C12;
const int _deep = 0xFF0A151D;
const int _dark = 0xFF122530;
const int _shade = 0xFF1D3744;
const int _mid = 0xFF2F5566;
const int _steel = 0xFF4C7A8D;
const int _light = 0xFF7EA9BA;
const int _pale = 0xFFB4D4E0;
const int _bright = 0xFFDDF0F6;
const int _white = 0xFFF8FDFF;
const int _blue = 0xFF8FC2DC;

const int _sInk = 0xFF070F0D;
const int _sDeep = 0xFF15211E;
const int _sMid = 0xFF3D5650;
const int _sLight = 0xFF6C8A80;
const int _sPale = 0xFFA9C2B7;
const int _sWhite = 0xFFDCEAE3;

const Metal _kCrystalMetal = Metal(
  deep: _ink,
  shadow: _mid,
  mid: _steel,
  light: _pale,
  spec: _white,
  reflect: _bright,
  engrDark: _dark,
  engrLight: _white,
);

const MedalPalette _kCrystalPalette = MedalPalette(
  name: 'crystal',
  hi: _white,
  bright: _bright,
  mid: _pale,
  shade: _light,
  deep: _steel,
  core: _ink,
  refl: _bright,
  reflHi: _white,
  edge: _ink,
  spec: _white,
  light: _pale,
  shadow: _steel,
  reflect: _bright,
  engrDark: _dark,
  engrLight: _white,
);

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

typedef _Grad = ({List<double> pos, List<int> cols, List<double> gs, List<double> ge});

double _px(double x, double z, double d, double s, double c) => 120 + (x - 120) * c + (z - d * 0.5) * s;

/// Projects a constant-z path through a yaw pose about x = 120.
VPath _turnX(VPath p, double s, double c, {double z = 0, double d = 0}) {
  final double shift = (z - d * 0.5) * s;
  final List<VNode> out = <VNode>[];
  for (final VNode n in p.nodes) {
    final VNode o = VNode(120 + (n.x - 120) * c + shift, n.y);
    o.ix = n.ix * c;
    o.iy = n.iy;
    o.ox = n.ox * c;
    o.oy = n.oy;
    out.add(o);
  }
  return VPath(List<VNode>.unmodifiable(out), p.closed);
}

List<VPath> _turnFrames(TurnTrack turn, VPath Function(double s, double c) f) =>
    <VPath>[for (int i = 0; i < turn.times.length; i++) f(turn.sinT[i], turn.cosT[i])];

VPath _poly3(List<List<double>> pts, double d, double s, double c) {
  final List<VNode> out = <VNode>[];
  for (int i = 0; i < pts.length; i++) {
    final List<double> q = pts[i];
    out.add(VNode(_px(q[0], q[2], d, s, c), q[1]));
  }
  return VPath(List<VNode>.unmodifiable(out), true);
}

VPath _line3(List<double> a, List<double> b, double d, double s, double c) =>
    linePath(_px(a[0], a[2], d, s, c), a[1], _px(b[0], b[2], d, s, c), b[1]);

VPath _polyline3(List<List<double>> pts, double d, double s, double c) {
  final P p = P();
  for (int i = 0; i < pts.length; i++) {
    final List<double> q = pts[i];
    final double x = _px(q[0], q[2], d, s, c);
    if (i == 0) {
      p.m(x, q[1]);
    } else {
      p.l(x, q[1]);
    }
  }
  return p.build();
}

List<Stop> _stopsAt(List<double> pos, List<int> cols, double shift, {List<double>? alphas}) {
  final List<Stop> out = <Stop>[];
  for (int i = 0; i < pos.length; i++) {
    final double v = i == 0 ? 0.0 : (i == pos.length - 1 ? 1.0 : clampd(pos[i] + shift, 0.012, 0.988));
    out.add(Stop(v, cols[i], alphas == null ? 1.0 : alphas[i]));
  }
  return out;
}

Map<String, dynamic> _animFill(
  String nm,
  TurnTrack turn,
  VPath Function(double s, double c) fn, {
  required List<double> pos,
  required List<int> cols,
  required List<double> gs,
  required List<double> ge,
  double shift = 0.05,
  List<double>? alphas,
  int? stroke,
  double sa = 0.9,
  double sw = 1.3,
  bool radial = false,
}) {
  return grp(nm, <Map<String, dynamic>>[
    shAnim('p', turn.times, _turnFrames(turn, fn)),
    if (stroke != null) st('s', stroke, sa, sw, join: 2),
    if (shift == 0 || radial)
      gfStatic('g', _stopsAt(pos, cols, 0, alphas: alphas), gs, ge, radial: radial)
    else
      gfAnim('g', turn.times, <List<Stop>>[for (final double s in turn.sinT) _stopsAt(pos, cols, shift * s, alphas: alphas)], gs, ge),
  ]);
}

Map<String, dynamic> _animStroke(
  String nm,
  TurnTrack turn,
  VPath Function(double s, double c) fn,
  int color,
  double alpha,
  double width, {
  int cap = 2,
  int? join,
}) =>
    grp(nm, <Map<String, dynamic>>[
      shAnim('p', turn.times, _turnFrames(turn, fn)),
      st('s', color, alpha, width, cap: cap, join: join),
    ]);

/// Shared cup-style gold plaque, pinned to a turning front face at z = 0.
Map<String, dynamic> _frontPlaque({
  required TurnTrack turn,
  required Metal metal,
  required int pips,
  required double cx,
  required double cy,
  required double k,
  required double depth,
}) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  return grp(
    'plaqueWrap',
    <Map<String, dynamic>>[
      buildPlaqueGroup(metal: metal, pips: pips, turn: turn, style: PlaqueStyle.cup),
    ],
    tr: tr(
      p: anim2(
        times,
        <double>[for (int i = 0; i < times.length; i++) cx + (cx - 120) * cosT[i] - depth * 0.5 * sinT[i] - k * (120 + 10 * sinT[i])],
        <double>[for (int i = 0; i < times.length; i++) cy - k * 245.4],
      ),
      s: st2(k * 100, k * 100),
    ),
  );
}

/// Rectangular prism base (black lacquer, dark green lacquer or clear glass).
({Map<String, dynamic> top, Map<String, dynamic> body}) _boxBase({
  required TurnTrack turn,
  required int topInd,
  required int bodyInd,
  required int parent,
  required double x0,
  required double x1,
  required double frontTop,
  required double bottom,
  required double backY,
  required double backX0,
  required double backX1,
  required double d,
  required _Grad topG,
  required _Grad frontG,
  required _Grad sideG,
  required int contour,
  required int edgeHi,
  required int bounceHi,
  int? topBevel,
  Map<String, dynamic>? plaque,
  List<Map<String, dynamic>>? extraTop,
  List<Map<String, dynamic>>? extraFront,
  String nm = 'base',
}) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  final List<List<double>> topPts = <List<double>>[
    <double>[x0, frontTop, 0],
    <double>[x1, frontTop, 0],
    <double>[backX1, backY, d],
    <double>[backX0, backY, d],
  ];
  final List<List<double>> frontPts = <List<double>>[
    <double>[x0, frontTop, 0],
    <double>[x1, frontTop, 0],
    <double>[x1, bottom, 0],
    <double>[x0, bottom, 0],
  ];
  final List<List<double>> sideRPts = <List<double>>[
    <double>[x1, frontTop, 0],
    <double>[backX1, backY, d],
    <double>[backX1, bottom, d],
    <double>[x1, bottom, 0],
  ];
  final List<List<double>> sideLPts = <List<double>>[
    <double>[x0, frontTop, 0],
    <double>[backX0, backY, d],
    <double>[backX0, bottom, d],
    <double>[x0, bottom, 0],
  ];
  final List<List<double>> topInset = <List<double>>[
    <double>[x0 + 5, frontTop - 2.0, 0],
    <double>[x1 - 5, frontTop - 2.0, 0],
    <double>[backX1 - 5, backY + 2.0, d],
    <double>[backX0 + 5, backY + 2.0, d],
  ];

  List<VPath> frames(List<List<double>> pts) =>
      <VPath>[for (int i = 0; i < times.length; i++) _poly3(pts, d, sinT[i], cosT[i])];

  Map<String, dynamic> polyGroup(
    String name,
    List<List<double>> pts,
    _Grad g, {
    int? stroke,
    double sw = 1.3,
    double sa = 0.95,
    double shift = 0.03,
  }) =>
      grp(name, <Map<String, dynamic>>[
        shAnim('p', times, frames(pts)),
        if (stroke != null) st('s', stroke, sa, sw, join: 2),
        gfAnim('g', times, <List<Stop>>[for (final double s in sinT) _stopsAt(g.pos, g.cols, shift * s)], g.gs, g.ge),
      ]);

  final List<Map<String, dynamic>> bodyShapes = <Map<String, dynamic>>[
    grp('frontOl', <Map<String, dynamic>>[
      shAnim('p', times, frames(frontPts)),
      st('s', contour, 0.95, 1.4, join: 2),
    ]),
    grp('topEdge', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (int i = 0; i < times.length; i++) _line3(<double>[x0 + 1.5, frontTop + 0.6, 0], <double>[x1 - 1.5, frontTop + 0.6, 0], d, sinT[i], cosT[i])]),
      st('s', edgeHi, 0.62, 1.15, cap: 2),
    ]),
    grp('bounce', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (int i = 0; i < times.length; i++) _line3(<double>[x0 + 8, bottom - 2.0, 0], <double>[x0 + 38, bottom - 2.0, 0], d, sinT[i], cosT[i])]),
      st('s', bounceHi, 0.4, 1.3, cap: 2),
    ]),
    ...?extraFront,
    polyGroup('frontFill', frontPts, frontG, shift: 0.04),
    grp('sideRHi', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (int i = 0; i < times.length; i++) _line3(<double>[backX1, backY + 2, d], <double>[backX1, bottom - 2, d], d, sinT[i], cosT[i])]),
      st('s', edgeHi, 0.45, 1.15, cap: 2),
    ]),
    polyGroup('sideRFill', sideRPts, sideG, stroke: contour, sw: 1.2, shift: 0.02),
    grp('sideLHi', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (int i = 0; i < times.length; i++) _line3(<double>[backX0, backY + 2, d], <double>[backX0, bottom - 2, d], d, sinT[i], cosT[i])]),
      st('s', edgeHi, 0.45, 1.15, cap: 2),
    ]),
    polyGroup('sideLFill', sideLPts, sideG, stroke: contour, sw: 1.2, shift: 0.02),
  ];
  final Map<String, dynamic> bodyLayer = layer(ind: bodyInd, nm: '$nm-body', parent: parent, shapes: bodyShapes);

  final List<Map<String, dynamic>> topShapes = <Map<String, dynamic>>[
    grp('topOl', <Map<String, dynamic>>[
      shAnim('p', times, frames(topPts)),
      st('s', contour, 0.95, 1.35, join: 2),
    ]),
    if (topBevel != null)
      grp('topBevel', <Map<String, dynamic>>[
        shAnim('p', times, frames(topInset)),
        st('s', topBevel, 0.45, 0.9, cap: 2, join: 2),
      ]),
    grp('topHi', <Map<String, dynamic>>[
      shAnim('p', times, <VPath>[for (int i = 0; i < times.length; i++) _line3(<double>[backX0 + 2, backY + 0.8, d], <double>[x0 + 2, frontTop - 0.8, 0], d, sinT[i], cosT[i])]),
      st('s', edgeHi, 0.5, 1.15, cap: 2),
    ]),
    ?plaque,
    ...?extraTop,
    polyGroup('topFill', topPts, topG, shift: 0.035),
  ];
  final Map<String, dynamic> topLayer = layer(ind: topInd, nm: '$nm-top', parent: parent, shapes: topShapes);
  return (top: topLayer, body: bodyLayer);
}

Map<String, dynamic> _pipGroup(String nm, double x, double y, double r, Metal m) => grp(nm, <Map<String, dynamic>>[
      grp('hi', <Map<String, dynamic>>[
        elShape('e', x - r * 0.34, y - r * 0.36, r * 0.3, r * 0.3),
        fl('f', m.spec, 0.95),
      ]),
      grp('body', <Map<String, dynamic>>[
        elShape('e', x, y, r, r),
        gfStatic(
          'g',
          <Stop>[Stop(0, m.spec), Stop(0.34, m.light), Stop(0.72, m.mid), Stop(1, m.shadow)],
          <double>[x - r * 0.85, y - r * 0.9],
          <double>[x + r * 0.9, y + r * 0.95],
        ),
      ]),
      grp('rim', <Map<String, dynamic>>[
        elShape('e', x, y, r + 0.35, r + 0.35),
        st('s', m.engrLight, 0.9, 0.75, cap: 1, join: 1),
      ]),
      grp('frost', <Map<String, dynamic>>[
        elShape('e', x, y, r + 1.0, r + 1.0),
        st('s', 0xFFFFFF, 0.3, 0.9, cap: 1, join: 1),
      ]),
      grp('sock', <Map<String, dynamic>>[
        elShape('e', x, y, r + 1.35, r + 1.35),
        fl('f', 0xFF08110F, 0.55),
      ]),
    ]);

// ---------------------------------------------------------------------------
// crystal-obelisk-1: tall faceted clear obelisk on a black rectangular base
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildObelisk() {
  final TurnTrack turn = TurnTrack.standard;
  const double d = 24.0;
  const int liftInd = 10;

  const List<List<double>> frontPts = <List<double>>[
    <double>[120, 36],
    <double>[150, 62],
    <double>[140, 240.5],
    <double>[136, 246],
    <double>[104, 246],
    <double>[100, 240.5],
    <double>[90, 62],
  ];
  final VPath frontRest = poly(frontPts);
  final VPath leftBody = poly(const <List<double>>[<double>[119, 64], <double>[90, 62], <double>[100, 240.5], <double>[104, 246], <double>[116, 246]]);
  final VPath rightBody = poly(const <List<double>>[<double>[119, 64], <double>[150, 62], <double>[140, 240.5], <double>[136, 246], <double>[116, 246]]);
  final VPath capLeft = poly(const <List<double>>[<double>[120, 36], <double>[90, 62], <double>[119, 64]]);
  final VPath capRight = poly(const <List<double>>[<double>[120, 36], <double>[119, 64], <double>[150, 62]]);

  const List<List<double>> sideRPts = <List<double>>[
    <double>[150, 62, 0], <double>[140, 240.5, 0], <double>[136, 246, 0],
    <double>[136, 246, d], <double>[140, 240.5, d], <double>[150, 62, d],
  ];
  const List<List<double>> sideLPts = <List<double>>[
    <double>[90, 62, 0], <double>[100, 240.5, 0], <double>[104, 246, 0],
    <double>[104, 246, d], <double>[100, 240.5, d], <double>[90, 62, d],
  ];

  VPath Function(double, double) at(VPath p, double z) => (double s, double c) => _turnX(p, s, c, z: z, d: d);

  final List<Map<String, dynamic>> crystal = <Map<String, dynamic>>[
    _animStroke('ol', turn, at(frontRest, 0), _ink, 0.95, 1.5, join: 2),
    _animStroke('eTopL', turn, (double s, double c) => _line3(const <double>[120, 36, 0], const <double>[90, 62, 0], d, s, c), _white, 0.92, 2.3),
    _animStroke('eTopR', turn, (double s, double c) => _line3(const <double>[120, 36, 0], const <double>[150, 62, 0], d, s, c), _bright, 0.62, 1.5),
    _animStroke('eLeft', turn, (double s, double c) => _line3(const <double>[90, 62, 0], const <double>[100, 240.5, 0], d, s, c), _white, 0.82, 1.8),
    _animStroke('eRidge', turn, (double s, double c) => _line3(const <double>[119, 64, 0], const <double>[116, 246, 0], d, s, c), _white, 0.58, 1.15),
    _animStroke('eBottom', turn, (double s, double c) => _line3(const <double>[104, 246, 0], const <double>[136, 246, 0], d, s, c), _bright, 0.72, 1.5),
    _animStroke('eBevelL', turn, (double s, double c) => _line3(const <double>[96, 70, 0], const <double>[106, 236, 0], d, s, c), _pale, 0.38, 0.9),
    _animFill('rShard', turn, at(poly(const <List<double>>[<double>[128, 96], <double>[141, 114], <double>[136, 154], <double>[126, 132]]), 14),
        pos: const <double>[0, 1], cols: const <int>[_blue, _light], alphas: const <double>[0.36, 0.16], gs: const <double>[126, 94], ge: const <double>[141, 156], shift: 0),
    _animFill('rShard2', turn, at(poly(const <List<double>>[<double>[128, 166], <double>[136, 180], <double>[133, 216], <double>[126, 200]]), 10),
        pos: const <double>[0, 1], cols: const <int>[_pale, _blue], alphas: const <double>[0.24, 0.08], gs: const <double>[126, 166], ge: const <double>[136, 218], shift: 0),
    _animStroke('rDiag', turn, (double s, double c) => _line3(const <double>[124, 210, 12], const <double>[137, 228, 12], d, s, c), _pale, 0.5, 1.2),
    _animStroke('rDiag2', turn, (double s, double c) => _line3(const <double>[131, 84, 10], const <double>[142, 100, 10], d, s, c), _bright, 0.45, 1.0),
    _animFill('lStreak', turn, at(poly(const <List<double>>[<double>[108, 82], <double>[113, 82], <double>[110, 220], <double>[105, 220]]), 8),
        pos: const <double>[0, 0.5, 1], cols: const <int>[_white, _bright, _pale], alphas: const <double>[0.6, 0.42, 0.12], gs: const <double>[107, 82], ge: const <double>[111, 224], shift: 0),
    _animFill('lPlane', turn, at(poly(const <List<double>>[<double>[97, 78], <double>[106, 70], <double>[104, 168], <double>[96, 186]]), 5),
        pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.22, 0.04], gs: const <double>[96, 70], ge: const <double>[104, 186], shift: 0),
    _animFill('lFoot', turn, at(poly(const <List<double>>[<double>[105, 203], <double>[113, 196], <double>[112, 236], <double>[104, 238]]), 10),
        pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.24, 0.07], gs: const <double>[104, 198], ge: const <double>[112, 240], shift: 0),
    _animFill('capL', turn, at(capLeft, 0), pos: const <double>[0, 0.45, 1], cols: const <int>[0xFFF6FBFD, _bright, _light], gs: const <double>[92, 38], ge: const <double>[120, 64], shift: 0.04),
    _animFill('capR', turn, at(capRight, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[_steel, _shade, _dark], gs: const <double>[119, 38], ge: const <double>[148, 62], shift: 0.04),
    _animFill('capHi', turn, at(poly(const <List<double>>[<double>[96, 58], <double>[118, 42], <double>[112, 54], <double>[102, 60]]), 3),
        pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.5, 0.05], gs: const <double>[98, 56], ge: const <double>[118, 44], shift: 0),
    _animFill('leftBody', turn, at(leftBody, 0), pos: const <double>[0, 0.3, 0.62, 1], cols: const <int>[_pale, 0xFF93BAC9, _steel, _shade], gs: const <double>[92, 62], ge: const <double>[118, 246], shift: 0.05),
    _animFill('rightBody', turn, at(rightBody, 0), pos: const <double>[0, 0.35, 0.7, 1], cols: const <int>[_shade, _dark, _deep, 0xFF050D14], gs: const <double>[119, 64], ge: const <double>[148, 244], shift: 0.05),
    _animFill('front', turn, at(frontRest, 0), pos: const <double>[0, 0.4, 0.75, 1], cols: const <int>[_mid, _shade, _dark, _deep], gs: const <double>[90, 38], ge: const <double>[146, 246], shift: 0.04),
    _animStroke('sideRHi', turn, (double s, double c) => _line3(const <double>[140, 240.5, d], const <double>[136, 246, d], d, s, c), _pale, 0.5, 1.2),
    _animStroke('sideLHi', turn, (double s, double c) => _line3(const <double>[90, 62, d], const <double>[100, 240.5, d], d, s, c), _bright, 0.6, 1.35),
    _animFill('sideR', turn, (double s, double c) => _poly3(sideRPts, d, s, c), pos: const <double>[0, 0.5, 1], cols: const <int>[_steel, _mid, _dark], gs: const <double>[136, 62], ge: const <double>[156, 246], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.25),
    _animFill('sideL', turn, (double s, double c) => _poly3(sideLPts, d, s, c), pos: const <double>[0, 0.5, 1], cols: const <int>[_light, _mid, _shade], gs: const <double>[88, 62], ge: const <double>[108, 246], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.25),
  ];

  final Map<String, dynamic> crystalLayer = layer(ind: 2, nm: 'obelisk', parent: liftInd, shapes: crystal);
  final Map<String, dynamic> plaque = _frontPlaque(turn: turn, metal: kGold, pips: 1, cx: 120, cy: 255.0, k: 0.62, depth: 22);
  final ({Map<String, dynamic> top, Map<String, dynamic> body}) base = _boxBase(
    turn: turn,
    topInd: 3,
    bodyInd: 4,
    parent: liftInd,
    x0: 68,
    x1: 172,
    frontTop: 247,
    bottom: 262,
    backY: 240,
    backX0: 79,
    backX1: 161,
    d: 22,
    topG: (
      pos: const <double>[0, 0.3, 0.62, 1],
      cols: const <int>[0xFF66747F, 0xFF333C45, 0xFF161B20, 0xFF0A0C0F],
      gs: const <double>[76, 241],
      ge: const <double>[164, 251],
    ),
    frontG: (
      pos: const <double>[0, 0.35, 0.72, 1],
      cols: const <int>[0xFF333C45, 0xFF181D22, 0xFF0B0E11, 0xFF050607],
      gs: const <double>[72, 248],
      ge: const <double>[168, 262],
    ),
    sideG: (
      pos: const <double>[0, 0.5, 1],
      cols: const <int>[0xFF2A323A, 0xFF11151A, 0xFF07090B],
      gs: const <double>[154, 242],
      ge: const <double>[180, 262],
    ),
    contour: 0xFF020304,
    edgeHi: 0xFFB4C3D1,
    bounceHi: 0xFF8FA0B2,
    topBevel: 0xFFC3D1DE,
    plaque: plaque,
    extraFront: <Map<String, dynamic>>[
      _animFill('gloss', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[70, 248], <double>[104, 248], <double>[96, 261.5], <double>[70, 261.5]]), s, c, z: 0, d: 22),
          pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.10, 0.0], gs: const <double>[70, 250], ge: const <double>[104, 262], shift: 0),
    ],
    extraTop: <Map<String, dynamic>>[
      _animFill('topSheen', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[88, 246.5], <double>[110, 246.5], <double>[122, 241.5], <double>[100, 241.5]]), s, c, z: 0, d: 22),
          pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.28, 0.06], gs: const <double>[88, 248], ge: const <double>[122, 242], shift: 0),
    ],
    nm: 'base',
  );

  final VPath baseFrontRest = poly(const <List<double>>[<double>[68, 247], <double>[172, 247], <double>[172, 262], <double>[68, 262]]);
  final VPath baseTopRest = poly(const <List<double>>[<double>[68, 247], <double>[172, 247], <double>[161, 240], <double>[79, 240]]);

  return lottieDocument(nm: 'crystal-obelisk', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: _kCrystalMetal, style: CelebrateStyle.medal, medalPalette: _kCrystalPalette, parent: liftInd),
    buildGlintLayer(ind: 1, nm: 'glint', parent: liftInd, maskItems: <Map<String, dynamic>>[
      maskItem('a', frontRest),
      maskItem('a', baseFrontRest),
      maskItem('a', baseTopRest),
    ]),
    crystalLayer,
    base.top,
    base.body,
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: liftInd, style: CelebrateStyle.medal),
  ]);
}

// ---------------------------------------------------------------------------
// crystal-pane-1: tall flat tapered pane with slanted top on a thin dark base
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildPane() {
  final TurnTrack turn = TurnTrack.standard;
  const double d = 12.0;
  const int liftInd = 10;

  const List<List<double>> frontPts = <List<double>>[
    <double>[60, 36], <double>[176, 58], <double>[158, 248.5], <double>[84, 248.5],
  ];
  final VPath frontRest = poly(frontPts);
  final VPath innerFace = poly(const <List<double>>[<double>[69, 47], <double>[165, 64], <double>[150, 243], <double>[92, 243]]);
  final VPath topBevel = poly(const <List<double>>[<double>[60, 36], <double>[176, 58], <double>[165, 64], <double>[69, 47]]);
  final VPath leftBevel = poly(const <List<double>>[<double>[60, 36], <double>[69, 47], <double>[92, 243], <double>[84, 248.5]]);
  final VPath rightBevel = poly(const <List<double>>[<double>[176, 58], <double>[165, 64], <double>[150, 243], <double>[158, 248.5]]);
  final VPath bottomBevel = poly(const <List<double>>[<double>[84, 248.5], <double>[92, 243], <double>[150, 243], <double>[158, 248.5]]);

  const List<List<double>> sideRPts = <List<double>>[
    <double>[176, 58, 0], <double>[158, 248.5, 0], <double>[158, 248.5, d], <double>[176, 58, d],
  ];
  const List<List<double>> sideLPts = <List<double>>[
    <double>[60, 36, 0], <double>[84, 248.5, 0], <double>[84, 248.5, d], <double>[60, 36, d],
  ];

  VPath Function(double, double) at(VPath p, double z) => (double s, double c) => _turnX(p, s, c, z: z, d: d);

  final List<Map<String, dynamic>> crystal = <Map<String, dynamic>>[
    _animStroke('ol', turn, at(frontRest, 0), _ink, 0.95, 1.5, join: 2),
    _animStroke('eTop', turn, (double s, double c) => _line3(const <double>[60, 36, 0], const <double>[176, 58, 0], d, s, c), _white, 0.92, 2.3),
    _animStroke('eLeft', turn, (double s, double c) => _line3(const <double>[60, 36, 0], const <double>[84, 248.5, 0], d, s, c), _white, 0.85, 1.9),
    _animStroke('eInnerTop', turn, (double s, double c) => _line3(const <double>[69, 47, 0], const <double>[165, 64, 0], d, s, c), _white, 0.65, 1.1),
    _animStroke('eInnerLeft', turn, (double s, double c) => _line3(const <double>[69, 47, 0], const <double>[92, 243, 0], d, s, c), _white, 0.45, 1.0),
    _animStroke('eRight', turn, (double s, double c) => _line3(const <double>[176, 58, 0], const <double>[158, 248.5, 0], d, s, c), _pale, 0.5, 1.2),
    _animStroke('eInnerR', turn, (double s, double c) => _line3(const <double>[165, 64, 0], const <double>[150, 243, 0], d, s, c), _pale, 0.4, 0.9),
    _animStroke('eBottom', turn, (double s, double c) => _line3(const <double>[84, 248.5, 0], const <double>[158, 248.5, 0], d, s, c), _bright, 0.75, 1.6),
    _animStroke('eInnerBot', turn, (double s, double c) => _line3(const <double>[92, 243, 0], const <double>[150, 243, 0], d, s, c), _pale, 0.45, 0.9),
    _animFill('rBand', turn, at(poly(const <List<double>>[<double>[118, 62], <double>[142, 66], <double>[132, 238], <double>[108, 238]]), 4),
        pos: const <double>[0, 0.2, 0.55, 0.8, 1], cols: const <int>[_pale, _pale, _bright, _pale, _pale], alphas: const <double>[0.0, 0.14, 0.42, 0.14, 0.0], gs: const <double>[118, 62], ge: const <double>[142, 66], shift: 0),
    _animFill('rThin', turn, at(poly(const <List<double>>[<double>[141, 67], <double>[150, 68], <double>[138, 236], <double>[130, 236]]), 5),
        pos: const <double>[0, 0.5, 1], cols: const <int>[_white, _white, _white], alphas: const <double>[0.0, 0.55, 0.0], gs: const <double>[141, 67], ge: const <double>[150, 68], shift: 0),
    _animFill('rDark', turn, at(poly(const <List<double>>[<double>[90, 57], <double>[105, 60], <double>[101, 236], <double>[90, 238]]), 3),
        pos: const <double>[0, 1], cols: const <int>[_deep, _dark], alphas: const <double>[0.45, 0.32], gs: const <double>[90, 57], ge: const <double>[101, 238], shift: 0),
    _animFill('rDiag', turn, at(poly(const <List<double>>[<double>[70, 52], <double>[84, 54], <double>[124, 120], <double>[110, 120]]), 4),
        pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.24, 0.04], gs: const <double>[70, 52], ge: const <double>[124, 120], shift: 0),
    _animFill('rDiag2', turn, at(poly(const <List<double>>[<double>[152, 66], <double>[160, 68], <double>[114, 192], <double>[106, 188]]), 6),
        pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.18, 0.03], gs: const <double>[158, 68], ge: const <double>[108, 190], shift: 0),
    _animFill('rFacet', turn, at(poly(const <List<double>>[<double>[69, 47], <double>[108, 55], <double>[102, 160], <double>[76, 110]]), 2),
        pos: const <double>[0, 1], cols: const <int>[_pale, _pale], alphas: const <double>[0.20, 0.04], gs: const <double>[70, 48], ge: const <double>[104, 158], shift: 0),
    _animFill('rWedge', turn, at(poly(const <List<double>>[<double>[94, 180], <double>[112, 170], <double>[106, 236], <double>[95, 238]]), 6),
        pos: const <double>[0, 1], cols: const <int>[_bright, _pale], alphas: const <double>[0.18, 0.05], gs: const <double>[104, 172], ge: const <double>[97, 238], shift: 0),
    _animFill('bevTop', turn, at(topBevel, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[0xFFF6FBFD, _bright, _light], gs: const <double>[62, 38], ge: const <double>[174, 60], shift: 0.03),
    _animFill('bevLeft', turn, at(leftBevel, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[_white, _light, _steel], gs: const <double>[60, 38], ge: const <double>[92, 248], shift: 0.03),
    _animFill('bevRight', turn, at(rightBevel, 0), pos: const <double>[0, 1], cols: const <int>[_steel, _shade], gs: const <double>[165, 60], ge: const <double>[176, 246], shift: 0.03),
    _animFill('bevBottom', turn, at(bottomBevel, 0), pos: const <double>[0, 1], cols: const <int>[_bright, _light], gs: const <double>[86, 245], ge: const <double>[156, 249], shift: 0.03),
    _animFill('inner', turn, at(innerFace, 0), pos: const <double>[0, 0.4, 0.75, 1], cols: const <int>[0xFF3A6274, 0xFF234453, 0xFF16303C, 0xFF0E212C], gs: const <double>[72, 47], ge: const <double>[160, 244], shift: 0.045),
    _animFill('front', turn, at(frontRest, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[_steel, _shade, _dark], gs: const <double>[60, 38], ge: const <double>[170, 246], shift: 0.04),
    _animStroke('sideRHi', turn, (double s, double c) => _line3(const <double>[176, 58, d], const <double>[158, 248.5, d], d, s, c), _pale, 0.6, 1.25),
    _animStroke('sideLHi', turn, (double s, double c) => _line3(const <double>[60, 36, d], const <double>[84, 248.5, d], d, s, c), _bright, 0.65, 1.3),
    _animFill('sideR', turn, (double s, double c) => _poly3(sideRPts, d, s, c), pos: const <double>[0, 0.5, 1], cols: const <int>[_light, _steel, _shade], gs: const <double>[156, 58], ge: const <double>[178, 248], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.2),
    _animFill('sideL', turn, (double s, double c) => _poly3(sideLPts, d, s, c), pos: const <double>[0, 0.5, 1], cols: const <int>[_white, _light, _steel], gs: const <double>[58, 38], ge: const <double>[84, 248], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.2),
  ];

  final Map<String, dynamic> crystalLayer = layer(ind: 2, nm: 'pane', parent: liftInd, shapes: crystal);
  final Map<String, dynamic> plaque = _frontPlaque(turn: turn, metal: kGold, pips: 1, cx: 120, cy: 256.3, k: 0.64, depth: 16);
  final ({Map<String, dynamic> top, Map<String, dynamic> body}) base = _boxBase(
    turn: turn,
    topInd: 3,
    bodyInd: 4,
    parent: liftInd,
    x0: 54,
    x1: 186,
    frontTop: 250,
    bottom: 262,
    backY: 244,
    backX0: 64,
    backX1: 176,
    d: 16,
    topG: (
      pos: const <double>[0, 0.3, 0.65, 1],
      cols: const <int>[0xFF62877A, 0xFF344E45, 0xFF182722, 0xFF0C1511],
      gs: const <double>[64, 245],
      ge: const <double>[176, 252],
    ),
    frontG: (
      pos: const <double>[0, 0.35, 0.72, 1],
      cols: const <int>[0xFF2C4039, 0xFF16231F, 0xFF0A110F, 0xFF050908],
      gs: const <double>[58, 251],
      ge: const <double>[182, 262],
    ),
    sideG: (
      pos: const <double>[0, 0.5, 1],
      cols: const <int>[0xFF22342E, 0xFF101A17, 0xFF060B09],
      gs: const <double>[164, 245],
      ge: const <double>[188, 262],
    ),
    contour: 0xFF030706,
    edgeHi: 0xFFA8CCBC,
    bounceHi: 0xFF84AC9C,
    topBevel: 0xFFC0DDD0,
    plaque: plaque,
    nm: 'base',
  );

  final VPath baseFrontRest = poly(const <List<double>>[<double>[54, 250], <double>[186, 250], <double>[186, 262], <double>[54, 262]]);
  final VPath baseTopRest = poly(const <List<double>>[<double>[54, 250], <double>[186, 250], <double>[176, 244], <double>[64, 244]]);

  return lottieDocument(nm: 'crystal-pane', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: _kCrystalMetal, style: CelebrateStyle.medal, medalPalette: _kCrystalPalette, parent: liftInd),
    buildGlintLayer(ind: 1, nm: 'glint', parent: liftInd, maskItems: <Map<String, dynamic>>[
      maskItem('a', frontRest),
      maskItem('a', baseFrontRest),
      maskItem('a', baseTopRest),
    ]),
    crystalLayer,
    base.top,
    base.body,
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: liftInd, style: CelebrateStyle.medal),
  ]);
}

// ---------------------------------------------------------------------------
// crystal-norway-1: tall bevelled clear block with chamfered top on a clear base
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildNorway() {
  final TurnTrack turn = TurnTrack.standard;
  const double d = 30.0;
  const int liftInd = 10;

  final VPath fullRest = poly(const <List<double>>[
    <double>[106, 28], <double>[134, 28], <double>[140, 36], <double>[158, 62],
    <double>[148, 230], <double>[92, 230], <double>[82, 62], <double>[100, 36],
  ]);
  final VPath frontFace = poly(const <List<double>>[
    <double>[100, 36], <double>[140, 36], <double>[158, 62], <double>[148, 230], <double>[92, 230], <double>[82, 62],
  ]);
  final VPath topCap = poly(const <List<double>>[<double>[100, 36], <double>[106, 28], <double>[134, 28], <double>[140, 36]]);
  final VPath innerFace = poly(const <List<double>>[<double>[105, 43], <double>[135, 43], <double>[151, 66], <double>[142, 224], <double>[98, 224], <double>[89, 66]]);
  final VPath topBevel = poly(const <List<double>>[<double>[100, 36], <double>[140, 36], <double>[135, 43], <double>[105, 43]]);
  final VPath leftCham = poly(const <List<double>>[<double>[100, 36], <double>[105, 43], <double>[89, 66], <double>[82, 62]]);
  final VPath rightCham = poly(const <List<double>>[<double>[140, 36], <double>[158, 62], <double>[151, 66], <double>[135, 43]]);
  final VPath leftSideB = poly(const <List<double>>[<double>[82, 62], <double>[89, 66], <double>[98, 224], <double>[92, 230]]);
  final VPath rightSideB = poly(const <List<double>>[<double>[158, 62], <double>[148, 230], <double>[142, 224], <double>[151, 66]]);
  final VPath bottomB = poly(const <List<double>>[<double>[92, 230], <double>[148, 230], <double>[142, 224], <double>[98, 224]]);

  final VPath leftFacet = poly(const <List<double>>[<double>[102, 44], <double>[91, 66], <double>[99, 222], <double>[118, 222], <double>[117, 44]]);
  final VPath rightFacet = poly(const <List<double>>[<double>[123, 44], <double>[134, 44], <double>[150, 66], <double>[141, 222], <double>[123, 222]]);
  final VPath ridgeStrip = poly(const <List<double>>[<double>[117, 44], <double>[123, 44], <double>[123, 222], <double>[117, 222]]);

  const List<List<double>> sideRPts = <List<double>>[
    <double>[140, 36, 0], <double>[158, 62, 0], <double>[148, 230, 0],
    <double>[148, 230, d], <double>[158, 62, d], <double>[134, 28, d],
  ];
  const List<List<double>> sideLPts = <List<double>>[
    <double>[100, 36, 0], <double>[82, 62, 0], <double>[92, 230, 0],
    <double>[92, 230, d], <double>[82, 62, d], <double>[106, 28, d],
  ];

  VPath Function(double, double) at(VPath p, double z) => (double s, double c) => _turnX(p, s, c, z: z, d: d);

  final List<Map<String, dynamic>> crystal = <Map<String, dynamic>>[
    _animStroke('ol', turn, at(fullRest, 0), _ink, 0.95, 1.5, join: 2),
    _animStroke('eTopBack', turn, (double s, double c) => _line3(const <double>[106, 28, 0], const <double>[134, 28, 0], d, s, c), _white, 0.88, 1.7),
    _animStroke('eTopFront', turn, (double s, double c) => _line3(const <double>[100, 36, 0], const <double>[140, 36, 0], d, s, c), _white, 0.88, 1.9),
    _animStroke('eChamL', turn, (double s, double c) => _line3(const <double>[100, 36, 0], const <double>[82, 62, 0], d, s, c), _white, 0.88, 2.0),
    _animStroke('eSideL', turn, (double s, double c) => _line3(const <double>[82, 62, 0], const <double>[92, 230, 0], d, s, c), _white, 0.78, 1.7),
    _animStroke('eChamR', turn, (double s, double c) => _line3(const <double>[140, 36, 0], const <double>[158, 62, 0], d, s, c), _pale, 0.55, 1.35),
    _animStroke('eSideR', turn, (double s, double c) => _line3(const <double>[158, 62, 0], const <double>[148, 230, 0], d, s, c), _pale, 0.38, 1.15),
    _animStroke('eBottom', turn, (double s, double c) => _line3(const <double>[92, 230, 0], const <double>[148, 230, 0], d, s, c), _bright, 0.7, 1.45),
    _animStroke('eInnerL', turn, (double s, double c) => _line3(const <double>[105, 43, 0], const <double>[89, 66, 0], d, s, c), _white, 0.58, 1.05),
    _animStroke('eInnerSide', turn, (double s, double c) => _line3(const <double>[89, 66, 0], const <double>[98, 224, 0], d, s, c), _pale, 0.45, 0.95),
    _animStroke('eInnerTop', turn, (double s, double c) => _line3(const <double>[105, 43, 0], const <double>[135, 43, 0], d, s, c), _white, 0.5, 0.95),
    _animStroke('eRidge', turn, (double s, double c) => _line3(const <double>[120, 150, 2], const <double>[120, 222, 2], d, s, c), _bright, 0.58, 1.15),
    _animStroke('refrL', turn, (double s, double c) => _polyline3(const <List<double>>[<double>[91, 66, 0], <double>[120, 150, 0], <double>[150, 66, 0]], d, s, c), _pale, 0.68, 1.35),
    _animStroke('refrIn', turn, (double s, double c) => _line3(const <double>[95, 72, 0], const <double>[119, 140, 0], d, s, c), _white, 0.34, 1.05),
    _animStroke('refrIn2', turn, (double s, double c) => _line3(const <double>[145, 72, 0], const <double>[121, 140, 0], d, s, c), _pale, 0.28, 1.0),
    _animFill('spec', turn, at(poly(const <List<double>>[<double>[107, 68], <double>[112, 68], <double>[110, 198], <double>[105, 198]]), 6),
        pos: const <double>[0, 0.5, 1], cols: const <int>[_white, _bright, _pale], alphas: const <double>[0.62, 0.4, 0.1], gs: const <double>[106, 68], ge: const <double>[111, 200], shift: 0),
    _animFill('lFacet', turn, at(leftFacet, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[_pale, _light, _steel], alphas: const <double>[0.58, 0.44, 0.26], gs: const <double>[92, 46], ge: const <double>[118, 222], shift: 0.04),
    _animFill('rFacet', turn, at(rightFacet, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[_deep, _deep, _dark], alphas: const <double>[0.62, 0.52, 0.36], gs: const <double>[123, 44], ge: const <double>[150, 222], shift: 0.04),
    _animFill('ridge', turn, at(ridgeStrip, 2), pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.4, 0.12], gs: const <double>[117, 44], ge: const <double>[123, 222], shift: 0),
    _animFill('rShard', turn, at(poly(const <List<double>>[<double>[127, 70], <double>[141, 88], <double>[138, 134], <double>[130, 112]]), 8),
        pos: const <double>[0, 1], cols: const <int>[_pale, _blue], alphas: const <double>[0.24, 0.07], gs: const <double>[127, 70], ge: const <double>[140, 134], shift: 0),
    _animStroke('botBounce', turn, (double s, double c) => _line3(const <double>[98, 223, 0], const <double>[142, 223, 0], d, s, c), _bright, 0.26, 1.2),
    _animFill('cap', turn, at(topCap, 0), pos: const <double>[0, 0.5, 1], cols: const <int>[0xFFA9CEDC, _steel, _shade, _dark], gs: const <double>[100, 28], ge: const <double>[140, 38], shift: 0.03),
    _animFill('capStreak', turn, at(poly(const <List<double>>[<double>[105, 34], <double>[123, 33], <double>[132, 36], <double>[107, 36]]), 0),
        pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.7, 0.15], gs: const <double>[105, 33], ge: const <double>[132, 36], shift: 0),
    _animFill('bevTop', turn, at(topBevel, 0), pos: const <double>[0, 1], cols: const <int>[_bright, _light], gs: const <double>[100, 36], ge: const <double>[140, 43], shift: 0.03),
    _animFill('bevChamL', turn, at(leftCham, 0), pos: const <double>[0, 1], cols: const <int>[_white, _pale], gs: const <double>[100, 36], ge: const <double>[84, 64], shift: 0.03),
    _animFill('bevChamR', turn, at(rightCham, 0), pos: const <double>[0, 1], cols: const <int>[_shade, _dark], gs: const <double>[140, 36], ge: const <double>[158, 62], shift: 0.03),
    _animFill('bevSideL', turn, at(leftSideB, 0), pos: const <double>[0, 1], cols: const <int>[_pale, _steel], gs: const <double>[82, 62], ge: const <double>[98, 228], shift: 0.03),
    _animFill('bevSideR', turn, at(rightSideB, 0), pos: const <double>[0, 1], cols: const <int>[_dark, _deep], gs: const <double>[158, 62], ge: const <double>[142, 228], shift: 0.03),
    _animFill('bevBot', turn, at(bottomB, 0), pos: const <double>[0, 1], cols: const <int>[_steel, _shade], gs: const <double>[92, 226], ge: const <double>[148, 230], shift: 0.03),
    _animFill('inner', turn, at(innerFace, 0), pos: const <double>[0, 0.45, 0.78, 1], cols: const <int>[0xFF1B3846, 0xFF102833, 0xFF0A1B24, 0xFF061119], gs: const <double>[92, 44], ge: const <double>[148, 224], shift: 0.045),
    _animFill('front', turn, at(frontFace, 0), pos: const <double>[0, 0.45, 0.78, 1], cols: const <int>[_mid, _shade, _dark, _deep], gs: const <double>[82, 36], ge: const <double>[154, 228], shift: 0.04),
    _animStroke('sideRHi', turn, (double s, double c) => _line3(const <double>[134, 28, d], const <double>[158, 62, d], d, s, c), _pale, 0.6, 1.25),
    _animStroke('sideLHi', turn, (double s, double c) => _line3(const <double>[106, 28, d], const <double>[82, 62, d], d, s, c), _bright, 0.65, 1.35),
    _animStroke('sideLLine', turn, (double s, double c) => _line3(const <double>[82, 62, d], const <double>[92, 230, d], d, s, c), _bright, 0.55, 1.25),
    _animStroke('sideRLine', turn, (double s, double c) => _line3(const <double>[158, 62, d], const <double>[148, 230, d], d, s, c), _pale, 0.45, 1.15),
    _animFill('sideR', turn, (double s, double c) => _poly3(sideRPts, d, s, c), pos: const <double>[0, 0.5, 1], cols: const <int>[_steel, _mid, _dark], gs: const <double>[148, 36], ge: const <double>[164, 230], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.25),
    _animFill('sideL', turn, (double s, double c) => _poly3(sideLPts, d, s, c), pos: const <double>[0, 0.5, 1], cols: const <int>[_pale, _light, _steel], gs: const <double>[80, 36], ge: const <double>[100, 230], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.25),
  ];

  final Map<String, dynamic> crystalLayer = layer(ind: 2, nm: 'norway-block', parent: liftInd, shapes: crystal);
  final Map<String, dynamic> plaque = _frontPlaque(turn: turn, metal: kGold, pips: 1, cx: 120, cy: 251.5, k: 0.66, depth: 30);
  final ({Map<String, dynamic> top, Map<String, dynamic> body}) base = _boxBase(
    turn: turn,
    topInd: 3,
    bodyInd: 4,
    parent: liftInd,
    x0: 72,
    x1: 168,
    frontTop: 236,
    bottom: 262,
    backY: 224,
    backX0: 80,
    backX1: 160,
    d: 30,
    topG: (
      pos: const <double>[0, 0.35, 0.7, 1],
      cols: const <int>[0xFFE8F5FA, _pale, _steel, _shade],
      gs: const <double>[78, 225],
      ge: const <double>[162, 238],
    ),
    frontG: (
      pos: const <double>[0, 0.35, 0.72, 1],
      cols: const <int>[0xFF1E4050, 0xFF122C38, 0xFF0A1B24, 0xFF06121A],
      gs: const <double>[76, 237],
      ge: const <double>[164, 262],
    ),
    sideG: (
      pos: const <double>[0, 0.5, 1],
      cols: const <int>[_light, _steel, _shade],
      gs: const <double>[150, 226],
      ge: const <double>[174, 262],
    ),
    contour: _ink,
    edgeHi: _white,
    bounceHi: _bright,
    topBevel: _white,
    plaque: plaque,
    extraFront: <Map<String, dynamic>>[
      _animStroke('innerBevel', turn, (double s, double c) => _poly3(const <List<double>>[<double>[77, 240, 0], <double>[163, 240, 0], <double>[163, 258, 0], <double>[77, 258, 0]], 30, s, c), _bright, 0.38, 0.95, cap: 2, join: 2),
      _animFill('fLight', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[75, 237], <double>[84, 237], <double>[84, 261], <double>[75, 261]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.62, 0.14], gs: const <double>[75, 237], ge: const <double>[84, 261], shift: 0),
      _animFill('fCore', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[77.5, 238], <double>[80.5, 238], <double>[80.5, 259], <double>[77.5, 259]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.7, 0.25], gs: const <double>[77.5, 238], ge: const <double>[80.5, 259], shift: 0),
      _animFill('fLight2', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[88, 237], <double>[95, 237], <double>[95, 261], <double>[88, 261]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_bright, _pale], alphas: const <double>[0.3, 0.06], gs: const <double>[88, 237], ge: const <double>[95, 261], shift: 0),
      _animFill('fDiag', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[98, 238], <double>[120, 238], <double>[150, 261], <double>[126, 261]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_pale, _steel], alphas: const <double>[0.2, 0.05], gs: const <double>[100, 238], ge: const <double>[146, 261], shift: 0),
      _animFill('fBottom', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[80, 256], <double>[160, 256], <double>[160, 259.5], <double>[80, 259.5]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_bright, _pale], alphas: const <double>[0.26, 0.08], gs: const <double>[80, 256], ge: const <double>[160, 259.5], shift: 0),
      _animFill('fDark', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[150, 237], <double>[168, 237], <double>[168, 262], <double>[150, 262]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_deep, _deep], alphas: const <double>[0.0, 0.42], gs: const <double>[150, 237], ge: const <double>[168, 262], shift: 0),
    ],
    extraTop: <Map<String, dynamic>>[
      _animFill('topSheen', turn, (double s, double c) => _turnX(poly(const <List<double>>[<double>[90, 231], <double>[114, 231], <double>[122, 225], <double>[102, 225]]), s, c, z: 0, d: 30),
          pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.4, 0.08], gs: const <double>[90, 231], ge: const <double>[122, 225], shift: 0),
    ],
    nm: 'base',
  );

  final VPath baseFrontRest = poly(const <List<double>>[<double>[72, 236], <double>[168, 236], <double>[168, 262], <double>[72, 262]]);
  final VPath baseTopRest = poly(const <List<double>>[<double>[72, 236], <double>[168, 236], <double>[160, 224], <double>[80, 224]]);

  return lottieDocument(nm: 'crystal-norway', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: _kCrystalMetal, style: CelebrateStyle.medal, medalPalette: _kCrystalPalette, parent: liftInd),
    buildGlintLayer(ind: 1, nm: 'glint', parent: liftInd, maskItems: <Map<String, dynamic>>[
      maskItem('a', fullRest),
      maskItem('a', baseFrontRest),
      maskItem('a', baseTopRest),
    ]),
    crystalLayer,
    base.top,
    base.body,
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: liftInd, style: CelebrateStyle.medal),
  ]);
}

// ---------------------------------------------------------------------------
// crystal-block-1: clear square block with white etched pixel chess piece
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildCube() {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  const double d = 104.0;
  const int liftInd = 10;
  const double etchZ = 24.0;
  const double u = 6.5;

  const List<List<double>> frontPts = <List<double>>[
    <double>[58, 136, 0], <double>[182, 136, 0], <double>[182, 262, 0], <double>[58, 262, 0],
  ];
  const List<List<double>> topPts = <List<double>>[
    <double>[58, 136, 0], <double>[182, 136, 0], <double>[170, 118, d], <double>[70, 118, d],
  ];
  const List<List<double>> sideRPts = <List<double>>[
    <double>[182, 136, 0], <double>[170, 118, d], <double>[176, 248, d], <double>[182, 262, 0],
  ];
  const List<List<double>> sideLPts = <List<double>>[
    <double>[58, 136, 0], <double>[70, 118, d], <double>[64, 248, d], <double>[58, 262, 0],
  ];
  const List<List<double>> innerPts = <List<double>>[
    <double>[65, 143, 0], <double>[175, 143, 0], <double>[175, 255, 0], <double>[65, 255, 0],
  ];
  const List<List<double>> bevTop = <List<double>>[
    <double>[58, 136, 0], <double>[182, 136, 0], <double>[175, 143, 0], <double>[65, 143, 0],
  ];
  const List<List<double>> bevLeft = <List<double>>[
    <double>[58, 136, 0], <double>[65, 143, 0], <double>[65, 255, 0], <double>[58, 262, 0],
  ];
  const List<List<double>> bevRight = <List<double>>[
    <double>[182, 136, 0], <double>[182, 262, 0], <double>[175, 255, 0], <double>[175, 143, 0],
  ];
  const List<List<double>> bevBottom = <List<double>>[
    <double>[58, 262, 0], <double>[182, 262, 0], <double>[175, 255, 0], <double>[65, 255, 0],
  ];
  const List<List<double>> topInset = <List<double>>[
    <double>[64, 133.5, 0], <double>[176, 133.5, 0], <double>[166, 120.5, d], <double>[74, 120.5, d],
  ];

  final VPath frontRest = poly(<List<double>>[<double>[58, 136], <double>[182, 136], <double>[182, 262], <double>[58, 262]]);
  final VPath topRest = poly(<List<double>>[<double>[58, 136], <double>[182, 136], <double>[170, 118], <double>[70, 118]]);

  VPath Function(double, double) polyAt(List<List<double>> pts) => (double s, double c) => _poly3(pts, d, s, c);

  final List<Map<String, dynamic>> cube = <Map<String, dynamic>>[
    _animStroke('frontOl', turn, polyAt(frontPts), _ink, 0.95, 1.6, join: 2),
    _animStroke('topOl', turn, polyAt(topPts), _ink, 0.95, 1.4, join: 2),
    _animStroke('eFrontTop', turn, (double s, double c) => _line3(const <double>[58, 136, 0], const <double>[182, 136, 0], d, s, c), _white, 0.88, 2.1),
    _animStroke('eFrontLeft', turn, (double s, double c) => _line3(const <double>[58, 136, 0], const <double>[58, 262, 0], d, s, c), _white, 0.8, 1.9),
    _animStroke('eFrontBottom', turn, (double s, double c) => _line3(const <double>[58, 262, 0], const <double>[182, 262, 0], d, s, c), _bright, 0.62, 1.5),
    _animStroke('eFrontRight', turn, (double s, double c) => _line3(const <double>[182, 136, 0], const <double>[182, 262, 0], d, s, c), _pale, 0.55, 1.35),
    _animStroke('eTopLeft', turn, (double s, double c) => _line3(const <double>[70, 118, d], const <double>[58, 136, 0], d, s, c), _white, 0.85, 1.7),
    _animStroke('eTopBack', turn, (double s, double c) => _line3(const <double>[70, 118, d], const <double>[170, 118, d], d, s, c), _pale, 0.7, 1.35),
    _animStroke('eTopRight', turn, (double s, double c) => _line3(const <double>[170, 118, d], const <double>[182, 136, 0], d, s, c), _pale, 0.5, 1.15),
    _animStroke('eInnerBevel', turn, polyAt(innerPts), _bright, 0.42, 0.95, cap: 2, join: 2),
    _animStroke('eTopInset', turn, polyAt(topInset), _white, 0.55, 1.0, cap: 2, join: 2),
    _animStroke('eLeftBevel', turn, (double s, double c) => _line3(const <double>[60.8, 139, 0], const <double>[60.8, 259, 0], d, s, c), _white, 0.55, 1.05),
    _animStroke('eTopHi', turn, (double s, double c) => _line3(const <double>[74, 124, d], const <double>[118, 121, d], d, s, c), _white, 0.75, 1.5),
    _animFill('topStreak', turn, polyAt(const <List<double>>[<double>[92, 130, 0], <double>[120, 130, 0], <double>[136, 121, d], <double>[112, 121, d]]),
        pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.36, 0.14], gs: const <double>[92, 126], ge: const <double>[136, 125], shift: 0),
    _animFill('topFace', turn, polyAt(topPts), pos: const <double>[0, 0.35, 0.7, 1], cols: const <int>[0xFFD7EDF5, _pale, 0xFF7FA9BA, _steel], gs: const <double>[64, 120], ge: const <double>[178, 138], shift: 0.035),
    _animStroke('sideRHi', turn, (double s, double c) => _line3(const <double>[170, 118, d], const <double>[176, 248, d], d, s, c), _pale, 0.6, 1.35),
    _animStroke('sideLHi', turn, (double s, double c) => _line3(const <double>[70, 118, d], const <double>[64, 248, d], d, s, c), _bright, 0.45, 1.15),
    _animFill('sideR', turn, polyAt(sideRPts), pos: const <double>[0, 0.5, 1], cols: const <int>[_light, _steel, _shade], gs: const <double>[170, 120], ge: const <double>[186, 262], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.3),
    _animFill('sideL', turn, polyAt(sideLPts), pos: const <double>[0, 0.5, 1], cols: const <int>[_mid, _shade, _deep], gs: const <double>[56, 120], ge: const <double>[70, 262], shift: 0.03, stroke: _ink, sa: 0.95, sw: 1.3),
    _animFill('rPlane', turn, polyAt(const <List<double>>[<double>[68, 252, 12], <double>[160, 148, 12], <double>[174, 148, 12], <double>[82, 252, 12]]),
        pos: const <double>[0, 1], cols: const <int>[_pale, _pale], alphas: const <double>[0.17, 0.07], gs: const <double>[68, 148], ge: const <double>[174, 252], shift: 0),
    _animFill('rPlane2', turn, polyAt(const <List<double>>[<double>[68, 148, 16], <double>[92, 148, 16], <double>[124, 200, 16], <double>[100, 216, 16]]),
        pos: const <double>[0, 1], cols: const <int>[_deep, _deep], alphas: const <double>[0.36, 0.14], gs: const <double>[70, 148], ge: const <double>[122, 214], shift: 0),
    _animFill('rBand', turn, polyAt(const <List<double>>[<double>[67.5, 146, 8], <double>[76, 146, 8], <double>[76, 252, 8], <double>[67.5, 252, 8]]),
        pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.24, 0.06], gs: const <double>[67.5, 146], ge: const <double>[76, 252], shift: 0),
    _animFill('rBottom', turn, polyAt(const <List<double>>[<double>[66, 240, 6], <double>[174, 240, 6], <double>[174, 254, 6], <double>[66, 254, 6]]),
        pos: const <double>[0, 1], cols: const <int>[_pale, _white], alphas: const <double>[0.05, 0.2], gs: const <double>[120, 240], ge: const <double>[120, 254], shift: 0),
    _animFill('rStreak', turn, polyAt(const <List<double>>[<double>[71, 146, 10], <double>[79, 146, 10], <double>[91, 192, 10], <double>[83, 198, 10]]),
        pos: const <double>[0, 1], cols: const <int>[_white, _white], alphas: const <double>[0.3, 0.05], gs: const <double>[75, 146], ge: const <double>[87, 198], shift: 0),
    _animFill('rCorner', turn, polyAt(const <List<double>>[<double>[152, 146, 10], <double>[174, 146, 10], <double>[174, 176, 10], <double>[164, 166, 10]]),
        pos: const <double>[0, 1], cols: const <int>[_white, _pale], alphas: const <double>[0.22, 0.04], gs: const <double>[154, 146], ge: const <double>[172, 174], shift: 0),
    _animFill('bevTop', turn, polyAt(bevTop), pos: const <double>[0, 0.5, 1], cols: const <int>[0xFFF6FBFD, _bright, _pale], gs: const <double>[58, 136], ge: const <double>[182, 143], shift: 0.03),
    _animFill('bevLeft', turn, polyAt(bevLeft), pos: const <double>[0, 0.5, 1], cols: const <int>[_white, _light, _steel], gs: const <double>[58, 136], ge: const <double>[65, 255], shift: 0.03),
    _animFill('bevRight', turn, polyAt(bevRight), pos: const <double>[0, 1], cols: const <int>[_light, _shade], gs: const <double>[175, 143], ge: const <double>[182, 262], shift: 0.03),
    _animFill('bevBottom', turn, polyAt(bevBottom), pos: const <double>[0, 1], cols: const <int>[_pale, _steel], gs: const <double>[65, 255], ge: const <double>[175, 262], shift: 0.03),
    _animFill('inner', turn, polyAt(innerPts), pos: const <double>[0, 0.4, 0.75, 1], cols: const <int>[0xFF2A4C5C, 0xFF1A3542, 0xFF10242F, 0xFF0A1820], gs: const <double>[66, 144], ge: const <double>[174, 256], shift: 0.04),
    _animFill('front', turn, polyAt(frontPts), pos: const <double>[0, 0.45, 0.78, 1], cols: const <int>[_steel, _shade, _dark, _deep], gs: const <double>[58, 136], ge: const <double>[182, 262], shift: 0.035),
  ];

  // Etched pixel chess king: cross, crown, neck, flared body and foot.
  final List<Map<String, dynamic>> cells = <Map<String, dynamic>>[];
  const List<List<List<int>>> rows = <List<List<int>>>[
    <List<int>>[<int>[0, 0]],
    <List<int>>[<int>[-1, 1]],
    <List<int>>[<int>[0, 0]],
    <List<int>>[<int>[-3, -3], <int>[-1, -1], <int>[1, 1], <int>[3, 3]],
    <List<int>>[<int>[-3, 3]],
    <List<int>>[<int>[-2, 2]],
    <List<int>>[<int>[-1, 1]],
    <List<int>>[<int>[-1, 1]],
    <List<int>>[<int>[-2, 2]],
    <List<int>>[<int>[-2, 2]],
    <List<int>>[<int>[-3, 3]],
    <List<int>>[<int>[-4, 4]],
  ];
  for (int r = 0; r < rows.length; r++) {
    for (final List<int> run in rows[r]) {
      for (int c = run[0]; c <= run[1]; c++) {
        cells.add(rectShape('r', c * u, -39.0 + (r + 0.5) * u, u - 0.55, u - 0.55, 0.35));
      }
    }
  }
  const List<List<double>> loose = <List<double>>[
    <double>[-4, 4, 0.85], <double>[4, 5, 0.85], <double>[-4, 8, 0.75], <double>[4, 9, 0.8],
  ];
  for (final List<double> l in loose) {
    final double sz = u * l[2];
    cells.add(rectShape('r', l[0] * u, -39.0 + (l[1] + 0.5) * u, sz - 0.55, sz - 0.55, 0.35));
  }

  final List<Map<String, dynamic>> etch = <Map<String, dynamic>>[
    grp('etchSh', <Map<String, dynamic>>[
      grp('sh', cells, tr: tr(p: st2(1.3, 1.5))),
      fl('f', 0x050D14, 0.45),
    ]),
    grp('etch', <Map<String, dynamic>>[
      ...cells,
      st('s', _white, 0.32, 0.5, join: 2),
      fl('f', 0xE8F3F6, 0.9),
    ]),
  ];
  cube.insert(10, grp(
    'piece',
    etch,
    tr: tr(
      p: anim2(
        times,
        <double>[for (final double s in sinT) 120 + (etchZ - d * 0.5) * s],
        <double>[for (int i = 0; i < times.length; i++) 184.0],
      ),
      s: anim2(
        times,
        <double>[for (final double c in cosT) 100 * c],
        <double>[for (int i = 0; i < times.length; i++) 100.0],
      ),
    ),
  ));
  cube.insert(11, grp(
    'pip',
    <Map<String, dynamic>>[_pipGroup('p0', 0, 0, 3.7, kGold)],
    tr: tr(
      p: anim2(
        times,
        <double>[for (final double s in sinT) 120 - (d * 0.5) * s],
        <double>[for (int i = 0; i < times.length; i++) 242.5],
      ),
      s: anim2(
        times,
        <double>[for (final double c in cosT) 100 * c],
        <double>[for (int i = 0; i < times.length; i++) 100.0],
      ),
    ),
  ));

  final Map<String, dynamic> cubeLayer = layer(ind: 2, nm: 'cube', parent: liftInd, shapes: cube);

  return lottieDocument(nm: 'crystal-block', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: _kCrystalMetal, style: CelebrateStyle.medal, medalPalette: _kCrystalPalette, parent: liftInd),
    buildGlintLayer(ind: 1, nm: 'glint', parent: liftInd, maskItems: <Map<String, dynamic>>[
      maskItem('a', frontRest),
      maskItem('a', topRest),
    ]),
    cubeLayer,
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: liftInd, style: CelebrateStyle.medal),
  ]);
}

// ---------------------------------------------------------------------------
// glass-slab-1/2/3: curved leaf-like slab of smoky grey-green glass, no base
// ---------------------------------------------------------------------------

List<double> _sq(double x, double y, double k) => <double>[120 + (x - 120) * k, 262 - (262 - y) * k];

VPath _slabFrontRest(double k) {
  List<double> q(double x, double y) => _sq(x, y, k);
  final List<double> t = q(144, 92);
  final P p = P()..m(t[0], t[1]);
  void c(double x1, double y1, double x2, double y2, double x3, double y3) {
    final List<double> a = q(x1, y1), b = q(x2, y2), e = q(x3, y3);
    p.c(a[0], a[1], b[0], b[1], e[0], e[1]);
  }

  c(120, 98, 88, 122, 74, 164);
  c(62, 198, 64, 236, 78, 254);
  c(84, 259, 102, 262, 120, 262);
  c(140, 262, 158, 261, 166, 256);
  c(178, 240, 178, 214, 164, 188);
  c(154, 170, 136, 156, 132, 136);
  c(130, 116, 134, 100, 144, 92);
  p.z();
  return p.build();
}

VPath _slabCurve(double k, List<List<double>> segs) {
  List<double> q(double x, double y) => _sq(x, y, k);
  final List<double> s0 = q(segs.first[0], segs.first[1]);
  final P p = P()..m(s0[0], s0[1]);
  for (int i = 0; i < segs.length; i++) {
    final List<double> s = segs[i];
    final List<double> a = q(s[2], s[3]), b = q(s[4], s[5]), e = q(s[6], s[7]);
    p.c(a[0], a[1], b[0], b[1], e[0], e[1]);
  }
  return p.build();
}

Map<String, dynamic> _buildSlab(double k, Metal metal, int pips, double pipY, double pipR, double pipGap) {
  final TurnTrack turn = TurnTrack.standard;
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  const double d = 18.0;
  const int liftInd = 10;

  final VPath frontRest = _slabFrontRest(k);

  // Side boundary polylines (top tip to foot).
  const List<List<double>> rightRaw = <List<double>>[
    <double>[144, 92], <double>[138, 104], <double>[133, 120], <double>[132, 138], <double>[138, 156],
    <double>[152, 172], <double>[164, 188], <double>[173, 214], <double>[173, 238], <double>[166, 256],
  ];
  const List<List<double>> leftRaw = <List<double>>[
    <double>[144, 92], <double>[120, 98], <double>[99, 114], <double>[83, 138], <double>[73, 166],
    <double>[67, 196], <double>[66, 222], <double>[70, 242], <double>[78, 254],
  ];
  List<List<double>> side3(List<List<double>> raw) => <List<double>>[
        for (final List<double> p in raw) <double>[..._sq(p[0], p[1], k), 0],
        for (final List<double> p in raw.reversed) <double>[..._sq(p[0], p[1], k), d],
      ];
  final List<List<double>> sideRPts = side3(rightRaw);
  final List<List<double>> sideLPts = side3(leftRaw);

  final VPath leftEdge = _slabCurve(k, const <List<double>>[
    <double>[144, 92, 120, 98, 88, 122, 74, 164],
    <double>[74, 164, 62, 198, 64, 236, 78, 254],
  ]);
  final VPath rightEdge = _slabCurve(k, const <List<double>>[
    <double>[144, 92, 134, 100, 130, 116, 132, 136],
    <double>[132, 136, 136, 156, 154, 170, 164, 188],
    <double>[164, 188, 178, 214, 178, 240, 166, 256],
  ]);
  final VPath bottomEdge = _slabCurve(k, const <List<double>>[
    <double>[78, 254, 84, 259, 102, 262, 120, 262],
    <double>[120, 262, 140, 262, 158, 261, 166, 256],
  ]);
  final VPath bottomBevel = (() {
    List<double> q(double x, double y) => _sq(x, y, k);
    final List<double> s0 = q(79, 252);
    final P p = P()..m(s0[0], s0[1]);
    void c(double x1, double y1, double x2, double y2, double x3, double y3) {
      final List<double> a = q(x1, y1), b = q(x2, y2), e = q(x3, y3);
      p.c(a[0], a[1], b[0], b[1], e[0], e[1]);
    }

    c(88, 257, 102, 258.6, 120, 258.6);
    c(140, 258.6, 156, 257.6, 165, 253.4);
    final List<double> e1 = q(166, 256);
    p.l(e1[0], e1[1]);
    c(158, 261, 140, 262, 120, 262);
    c(102, 262, 84, 259, 78, 254);
    p.z();
    return p.build();
  })();

  final VPath sheenCurve = _slabCurve(k, const <List<double>>[
    <double>[133, 102, 108, 106, 86, 132, 77, 164],
    <double>[77, 164, 68, 196, 70, 228, 82, 248],
  ]);
  final VPath whiteCurve = _slabCurve(k, const <List<double>>[
    <double>[137, 98, 114, 104, 94, 124, 83, 154],
    <double>[83, 154, 74, 182, 73, 212, 80, 236],
  ]);
  final VPath tipHi = _slabCurve(k, const <List<double>>[
    <double>[138, 97, 131, 100, 123, 106, 115, 116],
  ]);
  final VPath darkCurve = _slabCurve(k, const <List<double>>[
    <double>[140, 104, 137, 124, 140, 148, 152, 168],
    <double>[152, 168, 166, 192, 170, 220, 164, 246],
  ]);
  final VPath streakA = poly(<List<double>>[
    _sq(110, 136, k), _sq(122, 146, k), _sq(106, 224, k), _sq(97, 214, k),
  ]);
  final VPath streakB = poly(<List<double>>[
    _sq(125, 152, k), _sq(130, 157, k), _sq(114, 232, k), _sq(109, 227, k),
  ]);

  VPath Function(double, double) at(VPath p, double z) => (double s, double c) => _turnX(p, s, c, z: z, d: d);

  final List<Map<String, dynamic>> slab = <Map<String, dynamic>>[
    _animStroke('ol', turn, at(frontRest, 0), _sInk, 0.95, 1.5, join: 2),
    _animStroke('eLeft', turn, at(leftEdge, 0), _sWhite, 0.82, 1.7),
    _animStroke('eTip', turn, at(tipHi, 0), _white, 0.85, 1.7),
    _animStroke('eRight', turn, at(rightEdge, 0), _sPale, 0.46, 1.15),
    _animStroke('eBottomHi', turn, at(bottomEdge, 0), _sWhite, 0.5, 1.05),
    _animFill('bevel', turn, at(bottomBevel, 0), pos: const <double>[0, 1], cols: const <int>[_sWhite, _sLight], alphas: const <double>[0.62, 0.45], gs: <double>[..._sq(78, 252, k)], ge: <double>[..._sq(166, 262, k)], shift: 0),
    _animStroke('sheen', turn, at(sheenCurve, 6), _sPale, 0.34, 4.6 * k),
    _animStroke('whiteIn', turn, at(whiteCurve, 5), _sWhite, 0.42, 1.5),
    _animStroke('darkIn', turn, at(darkCurve, 8), _sDeep, 0.38, 3.6 * k),
    _animFill('streakA', turn, at(streakA, 9), pos: const <double>[0, 1], cols: const <int>[_sWhite, _sWhite], alphas: const <double>[0.14, 0.03], gs: <double>[..._sq(110, 136, k)], ge: <double>[..._sq(106, 224, k)], shift: 0),
    _animFill('streakB', turn, at(streakB, 7), pos: const <double>[0, 1], cols: const <int>[_sWhite, _sWhite], alphas: const <double>[0.1, 0.02], gs: <double>[..._sq(125, 152, k)], ge: <double>[..._sq(114, 232, k)], shift: 0),
    grp(
      'pips',
      <Map<String, dynamic>>[
        for (int i = 0; i < pips; i++)
          _pipGroup('p$i', (i - (pips - 1) / 2) * pipGap, 0, pipR, metal),
      ],
      tr: tr(
        p: anim2(
          times,
          <double>[for (final double s in sinT) 120 - d * 0.5 * s],
          <double>[for (int i = 0; i < times.length; i++) pipY],
        ),
        s: anim2(
          times,
          <double>[for (final double c in cosT) 100 * c],
          <double>[for (int i = 0; i < times.length; i++) 100.0],
        ),
      ),
    ),
    _animFill('front', turn, at(frontRest, 0),
        pos: const <double>[0, 0.3, 0.65, 1],
        cols: const <int>[0xFFB8D0C5, 0xFF7E9C92, 0xFF49665E, 0xFF2A3F3A],
        alphas: const <double>[0.72, 0.78, 0.86, 0.92],
        gs: <double>[..._sq(72, 96, k)],
        ge: <double>[..._sq(168, 260, k)],
        shift: 0.05),
    _animStroke('sideRHi', turn, (double s, double c) => _polyline3(<List<double>>[
          <double>[..._sq(144, 92, k), d], <double>[..._sq(132, 136, k), d], <double>[..._sq(164, 188, k), d], <double>[..._sq(166, 256, k), d],
        ], d, s, c), _sWhite, 0.48, 1.2),
    _animStroke('sideLHi', turn, (double s, double c) => _polyline3(<List<double>>[
          <double>[..._sq(144, 92, k), d], <double>[..._sq(74, 164, k), d], <double>[..._sq(78, 254, k), d],
        ], d, s, c), _sPale, 0.55, 1.25),
    _animFill('sideR', turn, (double s, double c) => _poly3(sideRPts, d, s, c),
        pos: const <double>[0, 0.5, 1], cols: const <int>[_sLight, _sMid, _sDeep], alphas: const <double>[0.8, 0.86, 0.92], gs: <double>[..._sq(140, 94, k)], ge: <double>[..._sq(172, 258, k)], shift: 0.03, stroke: _sInk, sa: 0.95, sw: 1.25),
    _animFill('sideL', turn, (double s, double c) => _poly3(sideLPts, d, s, c),
        pos: const <double>[0, 0.5, 1], cols: const <int>[_sPale, _sLight, _sMid], alphas: const <double>[0.76, 0.84, 0.9], gs: <double>[..._sq(142, 94, k)], ge: <double>[..._sq(72, 258, k)], shift: 0.03, stroke: _sInk, sa: 0.95, sw: 1.25),
  ];

  final Map<String, dynamic> slabLayer = layer(ind: 2, nm: 'slab', parent: liftInd, shapes: slab);

  return lottieDocument(nm: 'glass-slab', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 0, metal: _kCrystalMetal, style: CelebrateStyle.medal, medalPalette: _kCrystalPalette, parent: liftInd),
    buildGlintLayer(ind: 1, nm: 'glint', parent: liftInd, masks: <VPath>[frontRest]),
    slabLayer,
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: liftInd, style: CelebrateStyle.medal),
  ]);
}
