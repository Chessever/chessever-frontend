// ignore_for_file: prefer_interpolation_to_compose_strings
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
// Ribbon medals: round or square medals on a V neck ribbon, mounted on the
// shared turned wooden base with a tier pip plaque.
// ---------------------------------------------------------------------------

enum RibbonEmblem { crown, knight, rook, king, queen, laurel }

enum DiscShape { round, square }

class RibbonSpec {
  const RibbonSpec({
    required this.name,
    required this.stops,
    required this.edge,
    required this.fold,
  });
  final String name;
  final List<Stop> stops;
  final int edge;
  final int fold;
}

const RibbonSpec kRibbonRedWhite = RibbonSpec(
  name: 'redwhite',
  stops: <Stop>[
    Stop(0.00, 0xFF6E0F15),
    Stop(0.06, 0xFFB41D27),
    Stop(0.11, 0xFFF2EFE8),
    Stop(0.27, 0xFFFBF9F3),
    Stop(0.33, 0xFFD62832),
    Stop(0.47, 0xFFE33A43),
    Stop(0.66, 0xFFC41F29),
    Stop(0.73, 0xFFFBF9F3),
    Stop(0.89, 0xFFF2EFE8),
    Stop(0.94, 0xFFB41D27),
    Stop(1.00, 0xFF6E0F15),
  ],
  edge: 0xFF420A0E,
  fold: 0xFF7A1118,
);

const RibbonSpec kRibbonFideBlue = RibbonSpec(
  name: 'fideblue',
  stops: <Stop>[
    Stop(0.00, 0xFF081B3D),
    Stop(0.06, 0xFF153B7E),
    Stop(0.11, 0xFFB6D2F0),
    Stop(0.24, 0xFFEAF3FD),
    Stop(0.30, 0xFF1D50A8),
    Stop(0.46, 0xFF2A62BE),
    Stop(0.68, 0xFF184693),
    Stop(0.75, 0xFFEAF3FD),
    Stop(0.89, 0xFFB6D2F0),
    Stop(0.94, 0xFF153B7E),
    Stop(1.00, 0xFF081B3D),
  ],
  edge: 0xFF06142E,
  fold: 0xFF0B2450,
);

const RibbonSpec kRibbonRed = RibbonSpec(
  name: 'red',
  stops: <Stop>[
    Stop(0.00, 0xFF5F0B10),
    Stop(0.06, 0xFFA5141D),
    Stop(0.14, 0xFFD3262F),
    Stop(0.34, 0xFFE53B44),
    Stop(0.50, 0xFFD62630),
    Stop(0.84, 0xFFC31D27),
    Stop(0.94, 0xFF961018),
    Stop(1.00, 0xFF5F0B10),
  ],
  edge: 0xFF3E070B,
  fold: 0xFF5A0B10,
);

const RibbonSpec kRibbonTeal = RibbonSpec(
  name: 'teal',
  stops: <Stop>[
    Stop(0.00, 0xFF05332F),
    Stop(0.06, 0xFF0B5F57),
    Stop(0.14, 0xFF14857A),
    Stop(0.34, 0xFF22A396),
    Stop(0.44, 0xFF14857A),
    Stop(0.48, 0xFFD9B45A),
    Stop(0.54, 0xFFD9B45A),
    Stop(0.58, 0xFF128076),
    Stop(0.84, 0xFF0E6F66),
    Stop(0.94, 0xFF0A544D),
    Stop(1.00, 0xFF05332F),
  ],
  edge: 0xFF032220,
  fold: 0xFF07403B,
);

const RibbonSpec kRibbonNavy = RibbonSpec(
  name: 'navy',
  stops: <Stop>[
    Stop(0.00, 0xFF0C1430),
    Stop(0.06, 0xFF1A2856),
    Stop(0.10, 0xFF8E9CC4),
    Stop(0.15, 0xFF8E9CC4),
    Stop(0.19, 0xFF22336C),
    Stop(0.40, 0xFF31468C),
    Stop(0.60, 0xFF263977),
    Stop(0.82, 0xFF1C2B5E),
    Stop(0.86, 0xFF7D8BB4),
    Stop(0.91, 0xFF7D8BB4),
    Stop(1.00, 0xFF0C1430),
  ],
  edge: 0xFF070C1E,
  fold: 0xFF121C40,
);

const RibbonSpec kRibbonTricolour = RibbonSpec(
  name: 'tricolour',
  stops: <Stop>[
    Stop(0.00, 0xFF7A1118),
    Stop(0.05, 0xFFC2202B),
    Stop(0.18, 0xFFDD3640),
    Stop(0.31, 0xFFC9252F),
    Stop(0.34, 0xFFFBF9F3),
    Stop(0.64, 0xFFF0EEE7),
    Stop(0.67, 0xFF1D50A8),
    Stop(0.80, 0xFF2A62BE),
    Stop(0.94, 0xFF16407F),
    Stop(1.00, 0xFF0A2450),
  ],
  edge: 0xFF2A1020,
  fold: 0xFF6A1420,
);
const RibbonSpec kRibbonWhite = RibbonSpec(
  name: 'white',
  stops: <Stop>[
    Stop(0.00, 0xFF8E949E),
    Stop(0.06, 0xFFCFD3D9),
    Stop(0.12, 0xFFF4F3EF),
    Stop(0.42, 0xFFFBFAF7),
    Stop(0.46, 0xFF333946),
    Stop(0.55, 0xFF262B36),
    Stop(0.59, 0xFFFBFAF7),
    Stop(0.88, 0xFFF4F3EF),
    Stop(0.94, 0xFFCFD3D9),
    Stop(1.00, 0xFF8E949E),
  ],
  edge: 0xFF4C515A,
  fold: 0xFF7E848D,
);

// ---------------------------------------------------------------------------
// Geometry and turn poses
// ---------------------------------------------------------------------------

const double kMedalCx = 120.0;
const double kRibbonTopY = 13.0;
const double kRibbonTopX = 58.0;
const double kRibbonApexX = 1.6;
const double kRibbonHalfW = 10.4;
const double kRoundCy = 160.0;
const double kRoundR = 68.0;
const double kSquareCy = 165.0;
const double kSquareHalf = 62.0;
const double kSquareRad = 15.0;
const double kDiscT = 8.0;

final TurnTrack _track = TurnTrack.fine;
final List<_Pose> _poses = <_Pose>[
  for (final double t in _track.times) _Pose(yawAtFrame(t)),
];

class _Pose {
  _Pose(this.yaw)
      : sinY = math.sin(yaw),
        cosY = math.cos(yaw);
  final double yaw, sinY, cosY;
  double get faceShift => kDiscT * sinY;
  double get faceCx => kMedalCx + faceShift;
  double get backCx => kMedalCx - faceShift;
  double get sgn => yaw >= 0 ? 1.0 : -1.0;
}

Map<String, dynamic> _track1(double Function(_Pose) f) =>
    anim1(_track.times, <double>[for (final _Pose p in _poses) f(p)]);

Map<String, dynamic> _track2(double Function(_Pose) fx, double Function(_Pose) fy) => anim2(
      _track.times,
      <double>[for (final _Pose p in _poses) fx(p)],
      <double>[for (final _Pose p in _poses) fy(p)],
    );

Map<String, dynamic> _trackPath(VPath Function(_Pose) f) =>
    shAnim('p', _track.times, <VPath>[for (final _Pose p in _poses) f(p)]);

List<Stop> _stops(List<double> pos, List<int> cols, [List<double>? alphas]) => <Stop>[
      for (int i = 0; i < pos.length; i++) Stop(pos[i], cols[i], alphas == null ? 1.0 : alphas[i]),
    ];

VPath _closedNodes(List<VNode> nodes) => VPath(List<VNode>.unmodifiable(nodes), true);

List<double> _bandS(_Pose ps, double r) {
  final double psi = -125 * kDeg + ps.yaw * 0.75;
  final double cx = 0.40 * r * math.cos(psi), cy = 0.40 * r * math.sin(psi);
  final double hl = 0.85 * r / ps.cosY;
  return <double>[cx + math.sin(psi) * hl, cy - math.cos(psi) * hl];
}

List<double> _bandE(_Pose ps, double r) {
  final double psi = -125 * kDeg + ps.yaw * 0.75;
  final double cx = 0.40 * r * math.cos(psi), cy = 0.40 * r * math.sin(psi);
  final double hl = 0.85 * r / ps.cosY;
  return <double>[cx - math.sin(psi) * hl, cy + math.cos(psi) * hl];
}

VPath _placePath(VPath src, double ox, double oy, double rot, double scale) {
  final double c = math.cos(rot), s = math.sin(rot);
  final List<VNode> nodes = <VNode>[];
  for (final VNode n in src.nodes) {
    final double x = n.x * scale, y = n.y * scale;
    final VNode o = VNode(ox + x * c - y * s, oy + x * s + y * c);
    o.ix = (n.ix * c - n.iy * s) * scale;
    o.iy = (n.ix * s + n.iy * c) * scale;
    o.ox = (n.ox * c - n.oy * s) * scale;
    o.oy = (n.ox * s + n.oy * c) * scale;
    nodes.add(o);
  }
  return VPath(List<VNode>.unmodifiable(nodes), src.closed);
}

// ---------------------------------------------------------------------------
// Ribbon straps
// ---------------------------------------------------------------------------

class _Strap {
  _Strap(this.path, this.gradS, this.gradE, this.top, this.bottom, this.mid);
  final VPath path;
  final List<double> gradS, gradE, top, bottom, mid;
}

_Strap _strapGeom(int side, double apexY) {
  final double tx = side * kRibbonTopX, ty = kRibbonTopY;
  final double bx = side * kRibbonApexX, by = apexY;
  final double dx = bx - tx, dy = by - ty;
  final double len = math.sqrt(dx * dx + dy * dy);
  final double ux = dx / len, uy = dy / len;
  double nx = -uy, ny = ux;
  if (nx * side < 0) {
    nx = -nx;
    ny = -ny;
  }
  const double w = kRibbonHalfW;
  const double cut = 2.6;
  final List<List<double>> pts = <List<double>>[
    <double>[tx + nx * w - ux * cut, ty + ny * w - uy * cut],
    <double>[tx - nx * w + ux * cut, ty - ny * w + uy * cut],
    <double>[bx - nx * w, by - ny * w],
    <double>[bx + nx * w, by + ny * w],
  ];
  final double mx = (tx + bx) / 2, my = (ty + by) / 2;
  return _Strap(
    poly(pts),
    <double>[mx + nx * w, my + ny * w],
    <double>[mx - nx * w, my - ny * w],
    <double>[tx, ty],
    <double>[bx, by],
    <double>[mx, my],
  );
}

Map<String, dynamic> _buildRibbonLayer({
  required int ind,
  required int parent,
  required RibbonSpec ribbon,
  required double apexY,
}) {
  final List<Map<String, dynamic>> straps = <Map<String, dynamic>>[];
  for (final int side in const <int>[-1, 1]) {
    final _Strap g = _strapGeom(side, apexY);
    final double lx = g.bottom[0] - g.top[0], ly = g.bottom[1] - g.top[1];
    final double llen = math.sqrt(lx * lx + ly * ly);
    final double ux = lx / llen, uy = ly / llen;
    double nx = -uy, ny = ux;
    if (nx * side > 0) {
      nx = -nx;
      ny = -ny;
    }
    final double ox = -nx * 0.26 * kRibbonHalfW, oy = -ny * 0.26 * kRibbonHalfW;
    final VPath hiLine = linePath(
      g.top[0] + ux * llen * 0.14 + ox,
      g.top[1] + uy * llen * 0.14 + oy,
      g.top[0] + ux * llen * 0.80 + ox,
      g.top[1] + uy * llen * 0.80 + oy,
    );
    final double crx = g.top[0] + ux * llen * 0.88, cry = g.top[1] + uy * llen * 0.88;
    final double crw = kRibbonHalfW * 0.96;
    final VPath crease = quadPath(
      crx + nx * crw,
      cry + ny * crw,
      crx - ux * 2.2,
      cry - uy * 2.2,
      crx - nx * crw,
      cry - ny * crw,
    );
    straps.add(grp('strap' + (side < 0 ? 'L' : 'R'), <Map<String, dynamic>>[
      shStatic('p', g.path),
      st('s', ribbon.edge, 0.92, 1.35, cap: 1, join: 2),
      grp('hl', <Map<String, dynamic>>[
        shStatic('p', hiLine),
        st('s', 0xFFFFFF, 0.24, 2.1, cap: 2, join: 2),
      ]),
      grp('cr', <Map<String, dynamic>>[
        shStatic('p', crease),
        st('s', ribbon.edge, 0.30, 1.1, cap: 2, join: 2),
      ]),
      grp('shade', <Map<String, dynamic>>[
        shStatic('p', g.path),
        gfStatic(
          'g',
          const <Stop>[
            Stop(0.00, 0x000000, 0.38),
            Stop(0.09, 0x000000, 0.16),
            Stop(0.28, 0xFFFFFF, 0.00),
            Stop(0.56, 0xFFFFFF, 0.14),
            Stop(0.80, 0xFFFFFF, 0.02),
            Stop(0.93, 0x000000, 0.18),
            Stop(1.00, 0x000000, 0.40),
          ],
          g.top,
          g.bottom,
        ),
      ]),
      grp('band', <Map<String, dynamic>>[
        shStatic('p', g.path),
        gfStatic('g', ribbon.stops, g.gradS, g.gradE),
      ]),
    ]));
  }
  return layer(
    ind: ind,
    nm: 'ribbon',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      grp(
        'ribbon',
        straps.reversed.toList(),
        tr: tr(
          p: _track2((_Pose p) => p.faceCx, (_Pose p) => 0.0),
          s: _track2((_Pose p) => 100 * p.cosY, (_Pose p) => 100.0),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Emblems (local disc coordinates, origin at the disc centre)
// ---------------------------------------------------------------------------

VPath _knightPath() {
  final P p = P();
  p.m(-2.0, -34.0);
  p.c(2.0, -30.0, 6.5, -26.0, 9.5, -20.0);
  p.c(14.5, -10.0, 17.5, 2.0, 18.5, 12.0);
  p.c(19.0, 17.0, 21.0, 20.0, 24.0, 22.0);
  p.l(24.0, 32.0);
  p.l(-23.0, 32.0);
  p.l(-23.0, 22.0);
  p.l(-16.0, 20.5);
  p.c(-11.5, 14.0, -9.5, 6.0, -11.0, -1.0);
  p.c(-13.5, -3.5, -19.0, -5.0, -23.5, -8.5);
  p.c(-28.0, -12.0, -28.0, -18.5, -22.0, -21.5);
  p.c(-16.0, -24.5, -11.0, -27.5, -7.0, -30.5);
  p.c(-5.0, -32.5, -3.2, -33.8, -2.0, -34.0);
  p.z();
  return p.build();
}

List<VPath> _knightDetails() => <VPath>[
      ovalPath(-12.5, -19.5, 1.5, 1.9),
      cubicPath(const <double>[3.5, -25.0], const <List<double>>[
        <double>[8.5, -17.0, 11.5, -6.0, 13.0, 6.0],
      ]),
      cubicPath(const <double>[-25.5, -13.5], const <List<double>>[
        <double>[-21.0, -12.0, -17.0, -10.5, -14.0, -8.0],
      ]),
      linePath(-21.5, 23.0, 22.5, 23.0),
    ];

VPath _kingPath() {
  final P p = P();
  p.m(-2.6, -42.0);
  p.l(2.6, -42.0);
  p.l(2.6, -38.2);
  p.l(7.6, -38.2);
  p.l(7.6, -33.8);
  p.l(2.6, -33.8);
  p.l(2.6, -29.5);
  p.c(6.0, -29.0, 9.5, -26.2, 10.6, -22.5);
  p.c(12.6, -21.5, 14.8, -20.2, 16.0, -18.0);
  p.l(16.0, -14.0);
  p.c(13.8, -9.5, 11.8, -4.0, 11.8, 2.0);
  p.c(11.8, 9.0, 15.8, 15.0, 21.0, 19.0);
  p.l(22.0, 23.0);
  p.l(22.0, 31.0);
  p.q(22.0, 33.0, 20.0, 33.0);
  p.l(-20.0, 33.0);
  p.q(-22.0, 33.0, -22.0, 31.0);
  p.l(-22.0, 23.0);
  p.l(-21.0, 19.0);
  p.c(-15.8, 15.0, -11.8, 9.0, -11.8, 2.0);
  p.c(-11.8, -4.0, -13.8, -9.5, -16.0, -14.0);
  p.l(-16.0, -18.0);
  p.c(-14.8, -20.2, -12.6, -21.5, -10.6, -22.5);
  p.c(-9.5, -26.2, -6.0, -29.0, -2.6, -29.5);
  p.l(-2.6, -33.8);
  p.l(-7.6, -33.8);
  p.l(-7.6, -38.2);
  p.l(-2.6, -38.2);
  p.z();
  return p.build();
}

List<VPath> _kingDetails() => <VPath>[
      linePath(-13.0, -14.6, 13.0, -14.6),
      linePath(-21.0, 23.0, 21.0, 23.0),
      cubicPath(const <double>[-7.8, -3.0], const <List<double>>[
        <double>[-9.3, 2.0, -9.3, 7.0, -11.8, 12.0],
      ]),
    ];

VPath _queenPath() {
  final P p = P();
  p.m(-13.0, -27.0);
  p.l(-8.5, -18.5);
  p.l(0.0, -28.0);
  p.l(8.5, -18.5);
  p.l(13.0, -27.0);
  p.c(15.5, -24.0, 16.5, -21.0, 16.5, -18.0);
  p.l(16.5, -13.5);
  p.c(13.5, -9.0, 10.5, -3.5, 10.5, 3.0);
  p.c(10.5, 10.0, 15.0, 15.5, 21.0, 19.0);
  p.l(22.0, 23.0);
  p.l(22.0, 31.0);
  p.q(22.0, 33.0, 20.0, 33.0);
  p.l(-20.0, 33.0);
  p.q(-22.0, 33.0, -22.0, 31.0);
  p.l(-22.0, 23.0);
  p.l(-21.0, 19.0);
  p.c(-15.0, 15.5, -10.5, 10.0, -10.5, 3.0);
  p.c(-10.5, -3.5, -13.5, -9.0, -16.5, -13.5);
  p.l(-16.5, -18.0);
  p.c(-16.5, -21.0, -15.5, -24.0, -13.0, -27.0);
  p.z();
  return p.build();
}

List<VPath> _queenBalls() => <VPath>[
      ovalPath(0.0, -33.6, 4.3, 4.3),
      ovalPath(-13.4, -28.0, 2.6, 2.6),
      ovalPath(13.4, -28.0, 2.6, 2.6),
    ];

List<VPath> _queenDetails() => <VPath>[
      linePath(-14.5, -13.8, 14.5, -13.8),
      linePath(-21.5, 23.0, 21.5, 23.0),
      cubicPath(const <double>[-5.0, -4.0], const <List<double>>[
        <double>[-6.5, 2.0, -6.5, 8.0, -9.5, 14.0],
      ]),
      cubicPath(const <double>[-11.0, -18.0], const <List<double>>[
        <double>[-6.0, -17.0, -3.0, -20.0, 0.0, -24.0],
      ]),
    ];

VPath _rookPath() {
  const List<List<double>> pts = <List<double>>[
    <double>[-21, -29], <double>[-10.5, -29], <double>[-10.5, -20.5], <double>[-5.25, -20.5], <double>[-5.25, -29],
    <double>[5.25, -29], <double>[5.25, -20.5], <double>[10.5, -20.5], <double>[10.5, -29], <double>[21, -29],
    <double>[21, -15.5], <double>[17.5, -11.5], <double>[15, -11.5], <double>[16.5, 18], <double>[22, 24],
    <double>[22, 29], <double>[-22, 29], <double>[-22, 24], <double>[-16.5, 18], <double>[-15, -11.5],
    <double>[-17.5, -11.5], <double>[-21, -15.5],
  ];
  return poly(<List<double>>[for (final List<double> p in pts) <double>[p[0] * 0.88, p[1] * 0.88]]);
}

VPath _crownBodyPath() {
  final P p = P();
  p.m(-19.0, 8.0);
  p.l(-23.0, -12.0);
  p.q(-13.0, -5.5, -11.5, -17.0);
  p.q(-5.0, -7.5, 0.0, -20.5);
  p.q(5.0, -7.5, 11.5, -17.0);
  p.q(13.0, -5.5, 23.0, -12.0);
  p.l(19.0, 8.0);
  p.z();
  return p.build();
}

List<VPath> _crownBalls() => <VPath>[
      ovalPath(-23.2, -13.6, 2.7, 2.7),
      ovalPath(-11.6, -18.6, 2.4, 2.4),
      ovalPath(0.0, -22.2, 2.9, 2.9),
      ovalPath(11.6, -18.6, 2.4, 2.4),
      ovalPath(23.2, -13.6, 2.7, 2.7),
    ];

VPath _crownBandPath() => rrectCenter(0, 11.6, 38.6, 9.4, 3.0);

VPath _leafLocal(double len, double wid) => (P()
      ..m(-len / 2, 0)
      ..c(-len / 4, wid, len / 8, wid * 1.05, len / 2, 0)
      ..c(len / 8, -wid * 1.05, -len / 4, -wid, -len / 2, 0)
      ..z())
    .build();

VPath _emblemMainPath(RibbonEmblem e, double scale, double ox, double oy) {
  switch (e) {
    case RibbonEmblem.knight:
      return _placePath(_knightPath(), ox, oy, 0, scale);
    case RibbonEmblem.king:
      return _placePath(_kingPath(), ox, oy, 0, scale);
    case RibbonEmblem.queen:
      return _placePath(_queenPath(), ox, oy, 0, scale);
    case RibbonEmblem.rook:
      return _placePath(_rookPath(), ox, oy, 0, scale);
    case RibbonEmblem.crown:
      return _placePath(_crownBodyPath(), ox, oy, 0, scale);
    case RibbonEmblem.laurel:
      return ovalPath(ox, oy, 34 * scale, 34 * scale);
  }
}

List<Map<String, dynamic>> _reliefEmblem({
  required String tag,
  required List<VPath> paths,
  required List<VPath> details,
  required List<VPath> extras,
  required MedalPalette p,
  required bool dark,
  required double ox,
  required double oy,
}) {
  final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
  final int core = dark ? 0xFF090605 : p.core;
  final List<int> fillCols = dark
      ? <int>[0xFF3D2F22, 0xFF261C13, 0xFF0E0A07]
      : <int>[p.hi, p.bright, p.mid, p.shade];
  final List<double> fillPos = dark ? <double>[0, 0.52, 1] : <double>[0, 0.32, 0.68, 1];
  final List<double> gs = <double>[ox - 22, oy - 34];
  final List<double> ge = <double>[ox + 22, oy + 34];

  out.add(grp(tag + 'Sh', <Map<String, dynamic>>[
    for (int i = 0; i < paths.length; i++) shStatic('p' + i.toString(), shifted(paths[i], dark ? 2.0 : 2.4, dark ? 2.8 : 3.2)),
    fl('f', core, dark ? 0.34 : 0.48),
  ]));

  out.add(grp(tag + 'Fl', <Map<String, dynamic>>[
    for (int i = 0; i < paths.length; i++) shStatic('p' + i.toString(), paths[i]),
    gfStatic('g', _stops(fillPos, fillCols), gs, ge),
  ]));

  for (int i = 0; i < extras.length; i++) {
    out.add(grp(tag + 'Ex' + i.toString(), <Map<String, dynamic>>[
      shStatic('p', extras[i]),
      st('s', core, 0.92, 1.9, cap: 1, join: 1),
      gfStatic('g', _stops(fillPos, fillCols), <double>[ox - 18, oy - 36], <double>[ox + 18, oy + 32]),
    ]));
  }

  for (int i = 0; i < details.length; i++) {
    out.add(grp(tag + 'D' + i.toString(), <Map<String, dynamic>>[
      shStatic('p', details[i]),
      st('s', dark ? toward(p.hi, 0xFFFFFF, 0.1) : p.core, dark ? 0.40 : 0.58, dark ? 1.25 : 1.3, cap: 2, join: 1),
    ]));
  }

  out.add(grp(tag + 'Hi', <Map<String, dynamic>>[
    for (int i = 0; i < paths.length; i++) shStatic('p' + i.toString(), shifted(paths[i], -1.1, -1.4)),
    st('s', dark ? toward(p.hi, 0xFFFFFF, 0.18) : p.hi, dark ? 0.38 : 0.52, 1.35, cap: 2, join: 1),
  ]));

  out.add(grp(tag + 'Co', <Map<String, dynamic>>[
    for (int i = 0; i < paths.length; i++) shStatic('p' + i.toString(), paths[i]),
    st('s', core, 0.94, 2.2, cap: 1, join: 1),
  ]));

  return out;
}

List<Map<String, dynamic>> _emblemItems({
  required RibbonEmblem emblem,
  required MedalPalette p,
  required bool dark,
  required bool checkerAccent,
  required double scale,
  required double ox,
  required double oy,
}) {
  final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
  switch (emblem) {
    case RibbonEmblem.knight:
      final List<VPath> main = <VPath>[_placePath(_knightPath(), ox, oy, 0, scale)];
      final List<VPath> det = <VPath>[for (final VPath d in _knightDetails()) _placePath(d, ox, oy, 0, scale)];
      out.addAll(_reliefEmblem(tag: 'kn', paths: main, details: det, extras: const <VPath>[], p: p, dark: dark, ox: ox, oy: oy));
      if (checkerAccent) {
        const double s = 6.8, gap = 1.2;
        final double x0 = ox + 9.4, y0 = oy - 31.4;
        for (int r = 0; r < 2; r++) {
          for (int c = 0; c < 2; c++) {
            final bool darkSq = (r + c).isEven;
            final double x = x0 + c * (s + gap), y = y0 + r * (s + gap);
            final VPath q = poly(<List<double>>[
              <double>[x, y],
              <double>[x + s, y],
              <double>[x + s, y + s],
              <double>[x, y + s],
            ]);
            out.add(grp('knQ' + r.toString() + c.toString(), <Map<String, dynamic>>[
              shStatic('p', q),
              st('s', 0xFF090605, 0.92, 1.5, cap: 1, join: 1),
              gfStatic(
                'g',
                darkSq
                    ? _stops(<double>[0, 1], <int>[0xFF3D2F22, 0xFF140E09])
                    : _stops(<double>[0, 1], <int>[p.hi, p.bright]),
                <double>[x, y],
                <double>[x + s, y + s],
              ),
            ]));
          }
        }
      }
    case RibbonEmblem.king:
      final List<VPath> main = <VPath>[_placePath(_kingPath(), ox, oy, 0, scale)];
      final List<VPath> det = <VPath>[for (final VPath d in _kingDetails()) _placePath(d, ox, oy, 0, scale)];
      out.addAll(_reliefEmblem(tag: 'kg', paths: main, details: det, extras: const <VPath>[], p: p, dark: dark, ox: ox, oy: oy));
    case RibbonEmblem.queen:
      final List<VPath> main = <VPath>[_placePath(_queenPath(), ox, oy, 0, scale)];
      final List<VPath> det = <VPath>[for (final VPath d in _queenDetails()) _placePath(d, ox, oy, 0, scale)];
      final List<VPath> ex = <VPath>[for (final VPath b in _queenBalls()) _placePath(b, ox, oy, 0, scale)];
      out.addAll(_reliefEmblem(tag: 'qn', paths: main, details: det, extras: ex, p: p, dark: dark, ox: ox, oy: oy));
    case RibbonEmblem.rook:
      final List<VPath> main = <VPath>[_placePath(_rookPath(), ox, oy, 0, scale)];
      out.addAll(_reliefEmblem(tag: 'rk', paths: main, details: const <VPath>[], extras: const <VPath>[], p: p, dark: dark, ox: ox, oy: oy));
    case RibbonEmblem.crown:
      final List<VPath> main = <VPath>[_placePath(_crownBodyPath(), ox, oy, 0, scale)];
      final List<VPath> ex = <VPath>[
        for (final VPath b in _crownBalls()) _placePath(b, ox, oy, 0, scale),
        _placePath(_crownBandPath(), ox, oy, 0, scale),
      ];
      out.addAll(_reliefEmblem(tag: 'cr', paths: main, details: const <VPath>[], extras: ex, p: p, dark: dark, ox: ox, oy: oy));
    case RibbonEmblem.laurel:
      final List<Map<String, dynamic>> leaves = <Map<String, dynamic>>[];
      const int n = 16;
      for (int i = 0; i < n; i++) {
        final double a = -math.pi / 2 + i * 2 * math.pi / n;
        final VPath leaf = _placePath(_leafLocal(15.0 * scale, 4.2 * scale), ox + 32 * scale * math.cos(a), oy + 32 * scale * math.sin(a), a + math.pi / 2 - 0.32, 1.0);
        leaves.add(grp('lf' + i.toString(), <Map<String, dynamic>>[
          shStatic('p', leaf),
          st('s', p.edge, 0.85, 1.1, cap: 1, join: 1),
          gfStatic('g', _stops(<double>[0, 1], <int>[p.reflHi, p.bright]), <double>[ox - 30, oy - 30], <double>[ox + 30, oy + 30]),
        ]));
      }
      out.addAll(leaves.reversed);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Wreath and checker fields
// ---------------------------------------------------------------------------

Map<String, dynamic> _leafGroup(int i, VPath leaf, int color, MedalPalette p, double cx, double cy, double rot) {
  final double ca = math.cos(rot), sa = math.sin(rot);
  final VPath vein = linePath(cx - ca * 4.8, cy - sa * 4.8, cx + ca * 5.2, cy + sa * 5.2);
  return grp('lf' + i.toString(), <Map<String, dynamic>>[
    shStatic('p', leaf),
    st('s', p.edge, 0.90, 1.15, cap: 1, join: 1),
    grp('vn', <Map<String, dynamic>>[
      shStatic('p', vein),
      st('s', p.shade, 0.46, 0.85, cap: 2, join: 2),
    ]),
    gfStatic(
      'g',
      _stops(<double>[0, 0.45, 1], <int>[p.hi, color, toward(color, p.mid, 0.5)]),
      <double>[cx - ca * 6.8, cy - sa * 6.8],
      <double>[cx + ca * 6.8, cy + sa * 6.8],
    ),
  ]);
}

List<Map<String, dynamic>> _wreathItems(MedalPalette p, double R) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  final double rMid = R - 9.4;
  items.add(grp('wrBg', <Map<String, dynamic>>[
    elShape('e', 0, 0, rMid, rMid),
    gsStatic(
      'g',
      _stops(<double>[0, 0.12, 0.28, 0.44, 0.58, 0.72, 0.86, 1], <int>[p.hi, p.bright, p.mid, p.shade, p.deep, p.shade, p.refl, p.bright]),
      <double>[-R, -R],
      <double>[R, R],
      13.6,
    ),
  ]));
  items.add(grp('wrCoO', <Map<String, dynamic>>[
    elShape('e', 0, 0, R - 2.5, R - 2.5),
    st('s', p.core, 0.82, 1.35, cap: 1, join: 1),
  ]));
  const int n = 26;
  final List<Map<String, dynamic>> leaves = <Map<String, dynamic>>[];
  for (int i = 0; i < n; i++) {
    final double a = -math.pi / 2 + i * 2 * math.pi / n;
    final double cx = rMid * math.cos(a), cy = rMid * math.sin(a);
    final double rot = a + math.pi / 2 - 0.50;
    final VPath leaf = _placePath(_leafLocal(14.8, 4.3), cx, cy, rot, 1.0);
    leaves.add(_leafGroup(i, leaf, i.isEven ? p.reflHi : p.bright, p, cx, cy, rot));
  }
  for (int i = n - 1; i >= 0; i--) {
    items.add(leaves[i]);
  }
  items.add(grp('wrSheen', <Map<String, dynamic>>[
    elShape('e', 0, 0, R - 2.8, R - 2.8),
    gfStatic(
      'g',
      const <Stop>[
        Stop(0.00, 0xFFFFFF, 0.38),
        Stop(0.24, 0xFFFFFF, 0.12),
        Stop(0.44, 0xFFFFFF, 0.00),
        Stop(0.58, 0x000000, 0.00),
        Stop(0.80, 0x000000, 0.20),
        Stop(1.00, 0x000000, 0.42),
      ],
      <double>[-0.7 * R, -0.8 * R],
      <double>[0.7 * R, 0.8 * R],
    ),
  ]));
  return items;
}

List<List<double>> _clipToCircle(List<List<double>> poly, double r) {
  final List<List<double>> out = <List<double>>[];
  final int n = poly.length;
  for (int i = 0; i < n; i++) {
    final List<double> a = poly[i], b = poly[(i + 1) % n];
    final double ax = a[0], ay = a[1], bx = b[0], by = b[1];
    final double dx = bx - ax, dy = by - ay;
    final double qa = dx * dx + dy * dy, qb = 2 * (ax * dx + ay * dy), qc = ax * ax + ay * ay - r * r;
    final bool aIn = qc <= 1e-9;
    final bool bIn = (bx * bx + by * by - r * r) <= 1e-9;
    if (aIn && bIn) {
      out.add(<double>[bx, by]);
    } else if (aIn && !bIn) {
      final double disc = qb * qb - 4 * qa * qc;
      if (disc >= 0) {
        final double sq = math.sqrt(disc);
        for (final double t in <double>[(-qb - sq) / (2 * qa), (-qb + sq) / (2 * qa)]) {
          if (t > 1e-7 && t < 1 - 1e-7) out.add(<double>[ax + dx * t, ay + dy * t]);
        }
      }
    } else if (!aIn && bIn) {
      final double disc = qb * qb - 4 * qa * qc;
      if (disc >= 0) {
        final double sq = math.sqrt(disc);
        for (final double t in <double>[(-qb - sq) / (2 * qa), (-qb + sq) / (2 * qa)]) {
          if (t > 1e-7 && t < 1 - 1e-7) out.add(<double>[ax + dx * t, ay + dy * t]);
        }
      }
      out.add(<double>[bx, by]);
    } else {
      final double disc = qb * qb - 4 * qa * qc;
      if (disc > 0) {
        final double sq = math.sqrt(disc);
        final double t1 = (-qb - sq) / (2 * qa), t2 = (-qb + sq) / (2 * qa);
        if (t1 > 1e-7 && t1 < 1 - 1e-7 && t2 > 1e-7 && t2 < 1 - 1e-7) {
          out.add(<double>[ax + dx * t1, ay + dy * t1]);
          out.add(<double>[ax + dx * t2, ay + dy * t2]);
        }
      }
    }
  }
  final List<List<double>> clean = <List<double>>[];
  for (final List<double> q in out) {
    if (clean.isEmpty || (clean.last[0] - q[0]).abs() > 0.05 || (clean.last[1] - q[1]).abs() > 0.05) {
      clean.add(q);
    }
  }
  if (clean.length > 1 && (clean.first[0] - clean.last[0]).abs() < 0.05 && (clean.first[1] - clean.last[1]).abs() < 0.05) {
    clean.removeLast();
  }
  return clean;
}

List<Map<String, dynamic>> _checkerPanelItems(MedalPalette p, double clipR) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  const double cell = 12.0;
  const int cols = 3;
  const int rows = 7;
  const double xIn = 13.0;
  final double y0 = -rows * cell / 2;
  final int darkCol = toward(p.deep, p.shade, 0.42);
  final int lightCol = toward(p.bright, p.mid, 0.55);
  for (final int side in const <int>[-1, 1]) {
    final String tag = side < 0 ? 'L' : 'R';
    final double x0 = side > 0 ? xIn : -(xIn + cols * cell);
    final double x1 = x0 + cols * cell;
    final List<List<double>> rect = <List<double>>[
      <double>[x0, y0],
      <double>[x1, y0],
      <double>[x1, -y0],
      <double>[x0, -y0],
    ];
    final List<List<double>> panel = _clipToCircle(rect, clipR);
    if (panel.length >= 3) {
      final VPath panelPath = poly(panel);
      items.add(grp('pn' + tag, <Map<String, dynamic>>[
        shStatic('p', panelPath),
        gfStatic(
          'g',
          _stops(<double>[0, 0.5, 1], <int>[toward(p.hi, p.bright, 0.55), lightCol, toward(p.mid, p.shade, 0.35)]),
          <double>[-clipR, -clipR * 0.7],
          <double>[clipR, clipR * 0.7],
        ),
      ]));
    }
    for (int c = 0; c < cols; c++) {
      for (int r = 0; r < rows; r++) {
        if ((c + r) % 2 != 0) continue;
        final double cx0 = x0 + c * cell, cy0 = y0 + r * cell;
        final List<List<double>> cellRect = <List<double>>[
          <double>[cx0, cy0],
          <double>[cx0 + cell, cy0],
          <double>[cx0 + cell, cy0 + cell],
          <double>[cx0, cy0 + cell],
        ];
        final List<List<double>> clipped = _clipToCircle(cellRect, clipR);
        if (clipped.length < 3) continue;
        items.add(grp('ck' + tag + c.toString() + r.toString(), <Map<String, dynamic>>[
          shStatic('p', poly(clipped)),
          gfStatic(
            'g',
            _stops(<double>[0, 1], <int>[toward(darkCol, p.deep, 0.35), darkCol]),
            <double>[cx0, cy0],
            <double>[cx0 + cell, cy0 + cell],
          ),
        ]));
      }
    }
    if (panel.length >= 3) {
      items.add(grp('pno' + tag, <Map<String, dynamic>>[
        shStatic('p', poly(panel)),
        st('s', p.core, 0.82, 1.35, cap: 1, join: 1),
      ]));
    }
  }
  return items;
}

// ---------------------------------------------------------------------------
// Disc face layer
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildDiscFaceLayer({
  required int ind,
  required int parent,
  required MedalPalette p,
  required RibbonEmblem emblem,
  required DiscShape shape,
  required bool wreath,
  required bool checkerPanels,
  required bool checkerField,
  required bool darkEmblem,
  required bool checkerAccent,
  required double cy,
}) {
  final bool round = shape == DiscShape.round;
  final double R = round ? kRoundR : kSquareHalf;
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];

  Map<String, dynamic> geom(double inset, [double rad = 0]) {
    if (round) return elShape('e', 0, 0, R - inset, R - inset);
    return shStatic('p', rrectCenter(0, 0, 2 * (R - inset), 2 * (R - inset), rad));
  }

  // 1. base metal
  items.add(grp('base', <Map<String, dynamic>>[
    geom(0),
    gfStatic(
      'g',
      _stops(
        const <double>[0, 0.12, 0.30, 0.48, 0.62, 0.74, 0.88, 1],
        <int>[p.hi, p.bright, p.mid, p.shade, p.deep, p.shade, p.refl, p.mid],
      ),
      <double>[-0.80 * R, -0.93 * R],
      <double>[0.80 * R, 0.93 * R],
    ),
  ]));

  // 2. sheen
  items.add(grp('sheen', <Map<String, dynamic>>[
    geom(0),
    gfStatic(
      'g',
      _stops(
        const <double>[0, 0.22, 0.42, 0.60, 0.80, 1],
        <int>[p.hi, p.hi, p.hi, p.core, p.core, p.core],
        const <double>[0.56, 0.24, 0, 0, 0.30, 0.48],
      ),
      <double>[-0.71 * R, -0.83 * R],
      <double>[0.71 * R, 0.83 * R],
    ),
  ]));

  // 3. travelling highlight band
  items.add(grp('band', <Map<String, dynamic>>[
    geom(0),
    gfStatic(
      'g',
      _stops(
        const <double>[0, 0.26, 0.40, 0.50, 0.60, 0.74, 1],
        const <int>[0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF],
        const <double>[0, 0, 0.20, 0.56, 0.20, 0, 0],
      ),
      <double>[-30, -60],
      <double>[30, 0],
      sProp: anim2(_track.times, <double>[for (final _Pose ps in _poses) _bandS(ps, R)[0]], <double>[for (final _Pose ps in _poses) _bandS(ps, R)[1]]),
      eProp: anim2(_track.times, <double>[for (final _Pose ps in _poses) _bandE(ps, R)[0]], <double>[for (final _Pose ps in _poses) _bandE(ps, R)[1]]),
    ),
  ]));

  // 4. outer rim contour and rotating rim highlight
  items.add(grp('rimD', <Map<String, dynamic>>[
    geom(0.8),
    st('s', p.edge, 0.78, 1.5, cap: 1, join: 1),
  ]));
  items.add(grp('rimH', <Map<String, dynamic>>[
    geom(1.8),
    gsStatic(
      'g',
      _stops(
        const <double>[0, 0.24, 0.40, 0.60, 0.78, 1],
        <int>[p.hi, p.hi, p.hi, p.hi, p.reflHi, p.reflHi],
        const <double>[0.9, 0.9, 0, 0, 0.65, 0.65],
      ),
      <double>[-R, -R],
      <double>[R, R],
      1.9,
      sProp: _track2((_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.5;
        return -1.1 * R * math.cos(phi);
      }, (_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.5;
        return -1.1 * R * math.sin(phi);
      }),
      eProp: _track2((_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.5;
        return 1.1 * R * math.cos(phi);
      }, (_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.5;
        return 1.1 * R * math.sin(phi);
      }),
    ),
  ]));

  // 5. bevel (rotating metallic edge just inside the rim)
  items.add(grp('bevel', <Map<String, dynamic>>[
    geom(round ? 2.6 : 7.0, 11.0),
    gsStatic(
      'g',
      _stops(
        const <double>[0, 0.10, 0.24, 0.38, 0.5, 0.62, 0.76, 0.9, 1],
        <int>[p.hi, p.bright, p.mid, p.shade, p.deep, p.shade, p.refl, p.bright, p.hi],
      ),
      <double>[-0.75 * R, -0.75 * R],
      <double>[0.75 * R, 0.75 * R],
      round ? 5.0 : 5.4,
      sProp: _track2((_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.6;
        return -1.07 * R * math.cos(phi);
      }, (_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.6;
        return -1.07 * R * math.sin(phi);
      }),
      eProp: _track2((_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.6;
        return 1.07 * R * math.cos(phi);
      }, (_Pose ps) {
        final double phi = 45 * kDeg + ps.yaw * 0.6;
        return 1.07 * R * math.sin(phi);
      }),
    ),
  ]));

  if (round && wreath) {
    items.addAll(_wreathItems(p, R));
    items.add(grp('field', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 17.6, R - 17.6),
      gfStatic(
        'g',
        _stopsField(p),
        <double>[-0.55 * R, -0.65 * R],
        <double>[0.55 * R, 0.65 * R],
      ),
    ]));
    items.add(grp('fieldRings', <Map<String, dynamic>>[
      for (final double rr in const <double>[12.0, 21.0, 30.0, 39.0])
        elShape('r' + rr.toString(), 0, 0, rr, rr),
      st('s', p.hi, 0.06, 0.9, cap: 1, join: 1),
    ]));
    items.add(grp('fieldSh', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 18.5, R - 18.5),
      gsStatic(
        'g',
        _stops(
          const <double>[0, 0.26, 0.52, 1],
          <int>[p.core, p.core, p.hi, p.hi],
          const <double>[0.80, 0.30, 0, 0.46],
        ),
        <double>[-R, -R],
        <double>[R, R],
        3.0,
      ),
    ]));
    items.add(grp('fieldCo', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 17.4, R - 17.4),
      st('s', p.core, 0.86, 1.55, cap: 1, join: 1),
    ]));
    items.addAll(_emblemItems(
      emblem: emblem,
      p: p,
      dark: darkEmblem,
      checkerAccent: checkerAccent,
      scale: emblem == RibbonEmblem.king ? 0.94 : 0.90,
      ox: emblem == RibbonEmblem.knight ? 1.5 : 0.0,
      oy: emblem == RibbonEmblem.king ? 2.6 : 0.0,
    ));
  } else if (round && checkerPanels) {
    items.add(grp('ringBand', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 5.4, R - 5.4),
      gsStatic(
        'g',
        _stops(
          const <double>[0, 0.16, 0.34, 0.5, 0.66, 0.82, 1],
          <int>[p.hi, p.bright, p.mid, p.shade, p.deep, p.refl, p.bright],
        ),
        <double>[-R, -R],
        <double>[R, R],
        5.2,
      ),
    ]));
    items.add(grp('ringNotch', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 5.4, R - 5.4),
      st('s', p.core, 0.55, 5.2, cap: 1, join: 1, dash: const <double>[1.15, 3.25]),
    ]));
    items.add(grp('ringCo', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 2.6, R - 2.6),
      elShape('e', 0, 0, R - 8.3, R - 8.3),
      st('s', p.core, 0.80, 1.3, cap: 1, join: 1),
    ]));
    items.add(grp('field', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 10.4, R - 10.4),
      gfStatic(
        'g',
        _stops3(p, R),
        <double>[-0.6 * R, -0.7 * R],
        <double>[0.6 * R, 0.7 * R],
      ),
    ]));
    items.addAll(_checkerPanelItems(p, R - 13.0));
    items.add(grp('fieldLight', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 10.6, R - 10.6),
      gfStatic(
        'g',
        const <Stop>[
          Stop(0.00, 0xFFFFFF, 0.14),
          Stop(0.34, 0xFFFFFF, 0.02),
          Stop(0.55, 0x000000, 0.00),
          Stop(1.00, 0x000000, 0.26),
        ],
        <double>[-0.65 * R, -0.75 * R],
        <double>[0.65 * R, 0.75 * R],
      ),
    ]));
    items.add(grp('fieldSh', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 11.4, R - 11.4),
      gsStatic(
        'g',
        _stops(
          const <double>[0, 0.26, 0.52, 1],
          <int>[p.core, p.core, p.hi, p.hi],
          const <double>[0.72, 0.22, 0, 0.38],
        ),
        <double>[-R, -R],
        <double>[R, R],
        2.8,
      ),
    ]));
    items.add(grp('fieldCo', <Map<String, dynamic>>[
      elShape('e', 0, 0, R - 10.2, R - 10.2),
      st('s', p.core, 0.85, 1.5, cap: 1, join: 1),
    ]));
    items.addAll(_emblemItems(
      emblem: RibbonEmblem.queen,
      p: p,
      dark: false,
      checkerAccent: false,
      scale: 0.90,
      ox: 0.0,
      oy: 2.0,
    ));
  } else if (!round) {
    items.add(grp('bevD1', <Map<String, dynamic>>[
      geom(4.8, 12.4),
      st('s', p.core, 0.50, 1.2, cap: 1, join: 2),
    ]));
    items.add(grp('bevD2', <Map<String, dynamic>>[
      geom(9.4, 9.6),
      st('s', p.core, 0.72, 1.45, cap: 1, join: 2),
    ]));
    items.add(grp('field', <Map<String, dynamic>>[
      geom(11.8, 8.5),
      gfStatic(
        'g',
        _stopsField(p),
        <double>[-0.7 * R, -0.8 * R],
        <double>[0.7 * R, 0.8 * R],
      ),
    ]));
    if (checkerField) {
      const double cell = 19.0;
      const double half = 2 * cell;
      final List<Map<String, dynamic>> cells = <Map<String, dynamic>>[];
      for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
          if ((r + c) % 2 != 0) continue;
          final double x = -half + c * cell, y = -half + r * cell;
          cells.add(grp('cf' + r.toString() + c.toString(), <Map<String, dynamic>>[
            shStatic('p', rrectCenter(x + cell / 2, y + cell / 2, cell - 0.6, cell - 0.6, 1.5)),
            gfStatic(
              'g',
              _stops2(toward(p.mid, p.shade, 0.35), toward(p.shade, p.deep, 0.25)),
              <double>[x, y],
              <double>[x + cell, y + cell],
            ),
          ]));
        }
      }
      for (int i = cells.length - 1; i >= 0; i--) {
        items.add(cells[i]);
      }
      items.add(grp('cfFrame', <Map<String, dynamic>>[
        shStatic('p', rrectCenter(0, 0, 2 * half + 5.0, 2 * half + 5.0, 5.0)),
        st('s', p.core, 0.55, 1.2, cap: 1, join: 2),
        gsStatic(
          'g',
          _stops6(p),
          <double>[-0.8 * R, -0.8 * R],
          <double>[0.8 * R, 0.8 * R],
          3.2,
        ),
      ]));
    }
    items.add(grp('fieldSh', <Map<String, dynamic>>[
      geom(12.8, 8.0),
      gsStatic(
        'g',
        _stops(
          const <double>[0, 0.26, 0.52, 1],
          <int>[p.core, p.core, p.hi, p.hi],
          const <double>[0.76, 0.24, 0, 0.40],
        ),
        <double>[-R, -R],
        <double>[R, R],
        3.0,
      ),
    ]));
    items.add(grp('fieldCo', <Map<String, dynamic>>[
      geom(11.6, 8.5),
      st('s', p.core, 0.85, 1.5, cap: 1, join: 2),
    ]));
    items.addAll(_emblemItems(
      emblem: emblem,
      p: p,
      dark: false,
      checkerAccent: false,
      scale: 0.95,
      ox: 1.5,
      oy: 1.0,
    ));
  }

  // bail / clasp at the top of the disc
  final double bailY = -R - 5.0;
  items.add(grp('bailTab', <Map<String, dynamic>>[
    shStatic('p', rrectCenter(0, -R + 1.0, 8.5, 7.0, 2.4)),
    st('s', p.core, 0.92, 1.4, cap: 1, join: 1),
    gfStatic('g', _stops(<double>[0, 0.5, 1], <int>[p.hi, p.mid, p.shade]), <double>[-4, -R - 3], <double>[4, -R + 5]),
  ]));
  items.add(grp('bailRing', <Map<String, dynamic>>[
    elShape('e', 0, bailY, 5.0, 6.8),
    st('s', p.core, 0.95, 1.55, cap: 1, join: 1),
    gfStatic(
      'g',
      _stops(<double>[0, 0.35, 0.7, 1], <int>[p.hi, p.bright, p.mid, p.shade]),
      <double>[-5, bailY - 7],
      <double>[5, bailY + 7],
    ),
  ]));
  items.add(grp('bailHole', <Map<String, dynamic>>[
    elShape('e', 0, bailY + 0.3, 2.2, 3.6),
    fl('f', 0xFF18100A, 0.95),
  ]));
  items.add(grp('bailHi', <Map<String, dynamic>>[
    elShape('e', -1.6, bailY - 3.2, 0.95, 1.25),
    fl('f', p.hi, 0.85),
  ]));

  return layer(
    ind: ind,
    nm: 'disc-face',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      grp(
        'face',
        items.reversed.toList(),
        tr: tr(
          p: _track2((_Pose ps) => ps.faceCx, (_Pose ps) => cy),
          s: _track2((_Pose ps) => 100 * ps.cosY, (_Pose ps) => 100.0),
        ),
      ),
    ],
  );
}

List<Stop> _stopsField(MedalPalette p) => _stops(
      const <double>[0, 0.48, 1],
      <int>[toward(p.bright, p.mid, 0.35), toward(p.mid, p.shade, 0.12), toward(p.shade, p.deep, 0.42)],
    );

List<Stop> _stops3(MedalPalette p, double R) => _stops(
      const <double>[0, 0.5, 1],
      <int>[toward(p.mid, p.shade, 0.30), p.mid, toward(p.mid, p.bright, 0.30)],
    );

List<Stop> _stops2(int a, int b) => _stops(<double>[0, 1], <int>[a, b]);

List<Stop> _stops6(MedalPalette p) => _stops(
      const <double>[0, 0.2, 0.42, 0.62, 0.8, 1],
      <int>[p.hi, p.bright, p.mid, p.shade, p.mid, p.bright],
    );

// ---------------------------------------------------------------------------
// Disc edge layer
// ---------------------------------------------------------------------------

VPath _roundSidewall(_Pose p, double cy, double R) {
  final double kx = kKappa * R * p.cosY, ky = kKappa * R;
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
    v(cxR, cy - R, 0, 0, kx, 0),
    v(cxR + R * p.cosY, cy, 0, -ky, 0, ky),
    v(cxR, cy + R, kx, 0, 0, 0),
    v(cxL, cy + R, 0, 0, -kx, 0),
    v(cxL - R * p.cosY, cy, 0, ky, 0, -ky),
    v(cxL, cy - R, -kx, 0, 0, 0),
  ]);
}

VPath _squareSidewall(_Pose p, double cy, double half, double rad) {
  final double c = p.cosY, r = rad, w = half;
  final double fx = p.faceCx, bx = p.backCx;
  final double kx = kKappa * r * c, ky = kKappa * r;
  VNode v(double x, double y, double ix, double iy, double ox, double oy) {
    final VNode n = VNode(x, y);
    n.ix = ix;
    n.iy = iy;
    n.ox = ox;
    n.oy = oy;
    return n;
  }

  return _closedNodes(<VNode>[
    v(fx + (w - r) * c, cy - w, 0, 0, kx, 0),
    v(fx + w * c, cy - w + r, 0, -ky, 0, 0),
    v(fx + w * c, cy + w - r, 0, 0, 0, ky),
    v(fx + (w - r) * c, cy + w, kx, 0, 0, 0),
    v(bx - (w - r) * c, cy + w, 0, 0, -kx, 0),
    v(bx - w * c, cy + w - r, 0, ky, 0, 0),
    v(bx - w * c, cy - w + r, 0, 0, 0, -ky),
    v(bx - (w - r) * c, cy - w, -kx, 0, 0, 0),
  ]);
}

Map<String, dynamic> _buildDiscEdgeLayer({
  required int ind,
  required int parent,
  required MedalPalette p,
  required DiscShape shape,
  required double cy,
}) {
  final bool round = shape == DiscShape.round;
  final double R = round ? kRoundR : kSquareHalf;
  VPath sidewall(_Pose ps) => round ? _roundSidewall(ps, cy, R) : _squareSidewall(ps, cy, kSquareHalf, kSquareRad);
  List<double> gradS(_Pose ps) => <double>[ps.backCx - ps.sgn * R * ps.cosY, cy];
  List<double> gradE(_Pose ps) {
    double ex = ps.faceCx - ps.sgn * R * ps.cosY;
    final double sx = ps.backCx - ps.sgn * R * ps.cosY;
    if ((ex - sx).abs() < 0.75) ex = sx + 0.75 * ps.sgn;
    return <double>[ex, cy];
  }

  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  items.add(grp('edge', <Map<String, dynamic>>[
    _trackPath(sidewall),
    flAnim('f', p.core, _track1((_Pose ps) => tidy(30 * math.max(0.0, -ps.sinY) / math.sin(kMaxYawDeg * kDeg), 1).toDouble())),
    gfStatic(
      'g',
      _stops(
        const <double>[0, 0.16, 0.40, 0.68, 0.86, 1],
        <int>[toward(p.edge, p.core, 0.3), p.deep, p.shade, p.bright, p.hi, p.bright],
      ),
      const <double>[52, 124],
      const <double>[56, 124],
      sProp: anim2(_track.times, <double>[for (final _Pose ps in _poses) gradS(ps)[0]], <double>[for (final _Pose ps in _poses) gradS(ps)[1]]),
      eProp: anim2(_track.times, <double>[for (final _Pose ps in _poses) gradE(ps)[0]], <double>[for (final _Pose ps in _poses) gradE(ps)[1]]),
    ),
  ]));
  items.add(grp('edgeCo', <Map<String, dynamic>>[
    _trackPath(sidewall),
    st('s', p.edge, 0.55, 1.1, cap: 1, join: 2),
  ]));

  if (round) {
    final Map<String, dynamic> knurlStyle = st('s', p.hi, 0.58, 2.3, cap: 1, join: 1, dash: const <double>[1.45, 3.25]);
    final Map<String, dynamic> knurlR = grp('knurlR', <Map<String, dynamic>>[
      shStatic('p', ellipseArcPath(0, 0, R - 1.5, R - 1.5, -42 * kDeg, 42 * kDeg, 3)),
      knurlStyle,
    ]);
    final Map<String, dynamic> knurlL = grp('knurlL', <Map<String, dynamic>>[
      shStatic('p', ellipseArcPath(0, 0, R - 1.5, R - 1.5, 138 * kDeg, 222 * kDeg, 3)),
      knurlStyle,
    ]);
    items.add(grp(
      'knurl',
      <Map<String, dynamic>>[knurlL, knurlR],
      tr: tr(
        p: _track2((_Pose ps) => ps.backCx, (_Pose ps) => cy),
        s: _track2((_Pose ps) => 100 * ps.cosY, (_Pose ps) => 100.0),
      ),
    ));
  }

  return layer(ind: ind, nm: 'disc-edge', parent: parent, shapes: items.reversed.toList());
}

// ---------------------------------------------------------------------------
// Seat shadow and builder
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildSeatShadowLayer({
  required int ind,
  required int parent,
  required double cy,
  required double R,
}) {
  final double by = cy + R - 2.6;
  return layer(
    ind: ind,
    nm: 'seat-shadow',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      grp('ss', <Map<String, dynamic>>[
        elShape('e', 0, 0, 50, 8.5),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x000000, 0.52), Stop(0.55, 0x000000, 0.30), Stop(1, 0x000000, 0.0)],
          const <double>[0, 0],
          const <double>[50, 0],
          radial: true,
        ),
      ], tr: tr(p: st2(120, by), s: st2(1.12, 1.12))),
      grp('ss2', <Map<String, dynamic>>[
        elShape('e', 0, 0, 50, 8.5),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x000000, 0.64), Stop(0.6, 0x000000, 0.38), Stop(1, 0x000000, 0.0)],
          const <double>[0, 0],
          const <double>[50, 0],
          radial: true,
        ),
      ], tr: tr(p: st2(120, by - 0.6), s: st2(0.84, 0.74))),
    ],
  );
}

Map<String, dynamic> buildRibbonMedal({
  required String nm,
  required RibbonSpec ribbon,
  required MedalPalette metal,
  required RibbonEmblem emblem,
  required DiscShape shape,
  required int pips,
  MedalPalette? placeMetal,
  bool wreath = false,
  bool checkerPanels = false,
  bool checkerField = false,
  bool darkEmblem = false,
  bool checkerAccent = false,
}) {
  final MedalPalette place = placeMetal ?? metal;
  final bool round = shape == DiscShape.round;
  final double cy = round ? kRoundCy : kSquareCy;
  final double R = round ? kRoundR : kSquareHalf;
  final double apexY = cy - R + 3.0;
  final TurnTrack turn = _track;
  final BaseGeometry geom = BaseGeometry.turned();

  final VPath leftMask = shifted(_strapGeom(-1, apexY).path, kMedalCx, 0);
  final VPath rightMask = shifted(_strapGeom(1, apexY).path, kMedalCx, 0);
  final VPath discMask = round
      ? ovalPath(kMedalCx, cy, R, R)
      : rrectCenter(kMedalCx, cy, 2 * R, 2 * R, kSquareRad);
  final double embScale = round
      ? (emblem == RibbonEmblem.king ? 0.94 : 0.90)
      : 0.95;
  final double embOx = emblem == RibbonEmblem.knight ? 1.5 : 0.0;
  final double embOy = emblem == RibbonEmblem.king ? 2.6 : (emblem == RibbonEmblem.queen ? 2.0 : (round ? 0.0 : 1.0));
  final bool subEmblem = round && (wreath || checkerPanels);

  final Map<String, dynamic> layerFlecks = buildFlecksLayer(
    ind: 1,
    metal: kGold,
    style: CelebrateStyle.medal,
    medalPalette: place,
    parent: 12,
  );
  final Map<String, dynamic> layerGlintRibbon = buildGlintLayer(
    ind: 2,
    nm: 'glint-ribbon',
    parent: 12,
    masks: <VPath>[leftMask, rightMask],
  );
  final Map<String, dynamic> layerGlintDisc = buildGlintLayer(
    ind: 3,
    nm: 'glint-disc',
    parent: 12,
    maskItems: <Map<String, dynamic>>[
      maskItem('a', discMask),
      if (subEmblem) maskItem('s', shifted(_emblemMainPath(emblem, embScale, embOx, embOy), kMedalCx, cy)),
    ],
  );
  final Map<String, dynamic> layerFace = _buildDiscFaceLayer(
    ind: 4,
    parent: 12,
    p: metal,
    emblem: emblem,
    shape: shape,
    wreath: wreath,
    checkerPanels: checkerPanels,
    checkerField: checkerField,
    darkEmblem: darkEmblem,
    checkerAccent: checkerAccent,
    cy: cy,
  );
  final Map<String, dynamic> layerEdge = _buildDiscEdgeLayer(
    ind: 5,
    parent: 12,
    p: metal,
    shape: shape,
    cy: cy,
  );
  final Map<String, dynamic> layerRibbon = _buildRibbonLayer(
    ind: 6,
    parent: 12,
    ribbon: ribbon,
    apexY: apexY,
  );
  final Map<String, dynamic> layerSeat = _buildSeatShadowLayer(
    ind: 7,
    parent: 12,
    cy: cy,
    R: R,
  );
  final Map<String, dynamic> layerBaseTop = buildBaseTopLayer(
    ind: 8,
    parent: 12,
    metal: kGold,
    pips: pips,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: place,
    geometry: geom,
    nm: 'base-top',
  );
  final List<Map<String, dynamic>> baseBodyLayers = buildBaseBodyLayers(
    bodyInd: 9,
    parent: 12,
    metal: kGold,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: place,
    geometry: geom,
    bodyNm: 'base-body',
  );
  final Map<String, dynamic> layerShadow = buildShadowLayer(ind: 10, style: CelebrateStyle.medal);
  final Map<String, dynamic> layerLift = buildLiftLayer(ind: 12, style: CelebrateStyle.medal);

  return lottieDocument(
    nm: nm,
    layers: <Map<String, dynamic>>[
      layerFlecks,
      layerGlintRibbon,
      layerGlintDisc,
      layerFace,
      layerEdge,
      layerRibbon,
      layerSeat,
      layerBaseTop,
      ...baseBodyLayers,
      layerShadow,
      layerLift,
    ],
  );
}

// ---------------------------------------------------------------------------
// Family keys
// ---------------------------------------------------------------------------

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(
    key: 'medal-redwhite-1',
    build: () => buildRibbonMedal(
      nm: 'medal-redwhite-1',
      ribbon: kRibbonRedWhite,
      metal: kMedalGold,
      emblem: RibbonEmblem.knight,
      shape: DiscShape.round,
      pips: 1,
      wreath: true,
      darkEmblem: true,
      checkerAccent: true,
    ),
  ),
  TrophyArt(
    key: 'medal-redwhite-2',
    build: () => buildRibbonMedal(
      nm: 'medal-redwhite-2',
      ribbon: kRibbonRedWhite,
      metal: kMedalSilver,
      emblem: RibbonEmblem.knight,
      shape: DiscShape.round,
      pips: 2,
      wreath: true,
      darkEmblem: true,
      checkerAccent: true,
    ),
  ),
  TrophyArt(
    key: 'medal-redwhite-3',
    build: () => buildRibbonMedal(
      nm: 'medal-redwhite-3',
      ribbon: kRibbonRedWhite,
      metal: kMedalBronze,
      emblem: RibbonEmblem.knight,
      shape: DiscShape.round,
      pips: 3,
      wreath: true,
      darkEmblem: true,
      checkerAccent: true,
    ),
  ),
  TrophyArt(
    key: 'medal-fideblue-1',
    build: () => buildRibbonMedal(
      nm: 'medal-fideblue-1',
      ribbon: kRibbonFideBlue,
      metal: kMedalGold,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 1,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-fideblue-2',
    build: () => buildRibbonMedal(
      nm: 'medal-fideblue-2',
      ribbon: kRibbonFideBlue,
      metal: kMedalSilver,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 2,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-fideblue-3',
    build: () => buildRibbonMedal(
      nm: 'medal-fideblue-3',
      ribbon: kRibbonFideBlue,
      metal: kMedalBronze,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 3,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-white-square-1',
    build: () => buildRibbonMedal(
      nm: 'medal-white-square-1',
      ribbon: kRibbonWhite,
      metal: kMedalGold,
      placeMetal: kMedalGold,
      emblem: RibbonEmblem.knight,
      shape: DiscShape.square,
      pips: 1,
      checkerField: true,
    ),
  ),
  TrophyArt(
    key: 'medal-white-square-2',
    build: () => buildRibbonMedal(
      nm: 'medal-white-square-2',
      ribbon: kRibbonWhite,
      metal: kMedalGold,
      placeMetal: kMedalSilver,
      emblem: RibbonEmblem.knight,
      shape: DiscShape.square,
      pips: 2,
      checkerField: true,
    ),
  ),
  TrophyArt(
    key: 'medal-white-square-3',
    build: () => buildRibbonMedal(
      nm: 'medal-white-square-3',
      ribbon: kRibbonWhite,
      metal: kMedalGold,
      placeMetal: kMedalBronze,
      emblem: RibbonEmblem.knight,
      shape: DiscShape.square,
      pips: 3,
      checkerField: true,
    ),
  ),
  TrophyArt(
    key: 'medal-red-1',
    build: () => buildRibbonMedal(
      nm: 'medal-red-1',
      ribbon: kRibbonRed,
      metal: kMedalGold,
      emblem: RibbonEmblem.queen,
      shape: DiscShape.round,
      pips: 1,
      checkerPanels: true,
    ),
  ),
  TrophyArt(
    key: 'medal-red-2',
    build: () => buildRibbonMedal(
      nm: 'medal-red-2',
      ribbon: kRibbonRed,
      metal: kMedalSilver,
      emblem: RibbonEmblem.queen,
      shape: DiscShape.round,
      pips: 2,
      checkerPanels: true,
    ),
  ),
  TrophyArt(
    key: 'medal-red-3',
    build: () => buildRibbonMedal(
      nm: 'medal-red-3',
      ribbon: kRibbonRed,
      metal: kMedalBronze,
      emblem: RibbonEmblem.queen,
      shape: DiscShape.round,
      pips: 3,
      checkerPanels: true,
    ),
  ),
  TrophyArt(
    key: 'medal-teal-1',
    build: () => buildRibbonMedal(
      nm: 'medal-teal-1',
      ribbon: kRibbonTeal,
      metal: kMedalGold,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 1,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-teal-2',
    build: () => buildRibbonMedal(
      nm: 'medal-teal-2',
      ribbon: kRibbonTeal,
      metal: kMedalSilver,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 2,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-teal-3',
    build: () => buildRibbonMedal(
      nm: 'medal-teal-3',
      ribbon: kRibbonTeal,
      metal: kMedalBronze,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 3,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-navy-1',
    build: () => buildRibbonMedal(
      nm: 'medal-navy-1',
      ribbon: kRibbonNavy,
      metal: kMedalGold,
      emblem: RibbonEmblem.queen,
      shape: DiscShape.round,
      pips: 1,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-navy-2',
    build: () => buildRibbonMedal(
      nm: 'medal-navy-2',
      ribbon: kRibbonNavy,
      metal: kMedalSilver,
      emblem: RibbonEmblem.queen,
      shape: DiscShape.round,
      pips: 2,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-navy-3',
    build: () => buildRibbonMedal(
      nm: 'medal-navy-3',
      ribbon: kRibbonNavy,
      metal: kMedalBronze,
      emblem: RibbonEmblem.queen,
      shape: DiscShape.round,
      pips: 3,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-tricolour-1',
    build: () => buildRibbonMedal(
      nm: 'medal-tricolour-1',
      ribbon: kRibbonTricolour,
      metal: kMedalGold,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 1,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-tricolour-2',
    build: () => buildRibbonMedal(
      nm: 'medal-tricolour-2',
      ribbon: kRibbonTricolour,
      metal: kMedalSilver,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 2,
      wreath: true,
    ),
  ),
  TrophyArt(
    key: 'medal-tricolour-3',
    build: () => buildRibbonMedal(
      nm: 'medal-tricolour-3',
      ribbon: kRibbonTricolour,
      metal: kMedalBronze,
      emblem: RibbonEmblem.king,
      shape: DiscShape.round,
      pips: 3,
      wreath: true,
    ),
  ),
];