import 'dart:math' as math;

import '../art.dart';
import '../core/celebrate.dart';
import '../core/glint.dart';
import '../core/lottie.dart';
import '../core/palette.dart';
import '../core/path.dart';
import '../core/turn.dart';

// ---------------------------------------------------------------------------
// Reykjavik lava rock on a black rectangular base with a gold plaque.
// The rock is an extruded solid: the front face rotates in x, a chipped side
// wall grows out of the silhouette on the visible side, and pores, shards and
// highlights slide at different depths while the highlights travel.
// ---------------------------------------------------------------------------

const double _kCx = 120.0;
const double _kZF = 6.0;
const double _kZB = -14.0;

// Black base box (centred on x 120, standing on y about 262).
const double _bCx = 120.0;
const double _bCy = 249.6;
const double _bHw = 44.0;
const double _bHh = 10.5;
const double _bHd = 10.0;
const double _eSin = 0.17365;
const double _eCos = 0.98481;

List<List<double>> _pts(List<double> flat) => <List<double>>[
  for (int i = 0; i + 1 < flat.length; i += 2) <double>[flat[i], flat[i + 1]],
];

VPath _flatPoly(List<double> flat) => poly(_pts(flat));

VPath _rawClosed(List<List<double>> pts) => VPath(<VNode>[for (final List<double> q in pts) VNode(q[0], q[1])], true);

const List<double> _kBlobR = <double>[1.0, 0.80, 1.12, 0.86, 1.06, 0.78, 1.14, 0.84, 1.04, 0.80, 1.08];

List<List<double>> _blob(double x, double y, double rx, double ry, int seed) {
  final double rot = seed * 0.71;
  return <List<double>>[
    for (int i = 0; i < 11; i++)
      <double>[
        x + math.cos(i * 2 * math.pi / 11 + rot) * rx * _kBlobR[(i + seed) % 11],
        y + math.sin(i * 2 * math.pi / 11 + rot) * ry * _kBlobR[(i + seed) % 11],
      ],
  ];
}

List<List<double>> _blobLip(double x, double y, double rx, double ry, int seed) {
  final double rot = seed * 0.71;
  final List<List<double>> out = <List<double>>[];
  for (int i = 0; i < 11; i++) {
    final double a = i * 2 * math.pi / 11 + rot;
    final double u = math.cos(a), v = math.sin(a);
    if (u + v > 0.55) {
      final double r = _kBlobR[(i + seed) % 11];
      out.add(<double>[x + u * rx * r + 0.85, y + v * ry * r + 0.95]);
    }
  }
  return out;
}

// Chips the long edges of a polygon so rock planes look broken, not cut glass.
List<double> _rough(List<double> flat, double amp, int seed) {
  final List<List<double>> pts = _pts(flat);
  final List<double> out = <double>[];
  final int n = pts.length;
  for (int i = 0; i < n; i++) {
    final List<double> a = pts[i], b = pts[(i + 1) % n];
    out..add(a[0])..add(a[1]);
    final double dx = b[0] - a[0], dy = b[1] - a[1];
    final double len = math.sqrt(dx * dx + dy * dy);
    if (len < 13) continue;
    final double t = 0.42 + 0.16 * (((i * 7 + seed * 13) % 5) / 4.0);
    final double sign = ((i + seed) % 2 == 0) ? 1.0 : -1.0;
    final double j = amp * (0.55 + 0.55 * (((i * 5 + seed * 3) % 4) / 3.0));
    out
      ..add(a[0] + dx * t - dy / len * j * sign)
      ..add(a[1] + dy * t + dx / len * j * sign);
  }
  return out;
}

class _Facet {
  const _Facet(this.pts, this.stops, this.s, this.e, {this.travel = 0});
  final List<double> pts;
  final List<Stop> stops;
  final List<double> s;
  final List<double> e;
  final double travel;
}

class _Pore {
  const _Pore(this.x, this.y, this.rx, this.ry, this.seed);
  final double x, y, rx, ry;
  final int seed;
}

class _Pit {
  const _Pit(this.x, this.y, this.r);
  final double x, y, r;
}

class _Shard {
  const _Shard(this.pts, this.color, this.alpha);
  final List<double> pts;
  final int color;
  final double alpha;
}

class _Ledge {
  const _Ledge(this.pts, this.color, this.alpha, this.width);
  final List<double> pts;
  final int color;
  final double alpha, width;
}

class _Fleck {
  const _Fleck(this.x, this.y, this.r, this.color, this.alpha);
  final double x, y, r;
  final int color;
  final double alpha;
}

class _Rim {
  const _Rim(this.pts, this.color, this.alpha, this.width);
  final List<double> pts;
  final int color;
  final double alpha, width;
}

class _RockSpec {
  const _RockSpec({
    required this.key,
    required this.pips,
    required this.pipMetal,
    required this.left,
    required this.right,
    required this.leftThick,
    required this.rightThick,
    required this.baseStops,
    required this.baseS,
    required this.baseE,
    required this.facets,
    required this.pores,
    required this.pits,
    required this.shards,
    required this.ledges,
    required this.flecks,
    required this.cracks,
    required this.rims,
    required this.wallLeftTones,
    required this.wallRightTones,
    required this.wallRimLeft,
    required this.wallRimRight,
    required this.poreRim,
    required this.pitRim,
  });
  final String key;
  final int pips;
  final Metal pipMetal;
  final List<List<double>> left, right;
  final List<double> leftThick, rightThick;
  final List<Stop> baseStops;
  final List<double> baseS, baseE;
  final List<_Facet> facets;
  final List<_Pore> pores;
  final List<_Pit> pits;
  final List<_Shard> shards;
  final List<_Ledge> ledges;
  final List<_Fleck> flecks;
  final List<List<double>> cracks;
  final List<_Rim> rims;
  final List<int> wallLeftTones, wallRightTones;
  final int wallRimLeft, wallRimRight, poreRim, pitRim;
}

List<List<double>> _outlineOf(_RockSpec r) => <List<double>>[
  ...r.right,
  ...r.left.sublist(1).reversed,
];

List<double> _projWall(double x, double y, double z, double sinT, double cosT) => <double>[
  _kCx + (x - _kCx) * cosT + z * sinT,
  y,
];

List<double> _projBox(double lx, double ly, double lz, double sinT, double cosT) {
  final double x = _bCx + lx * cosT + lz * sinT;
  final double z = -lx * sinT + lz * cosT;
  final double y = _bCy + ly * _eCos + z * _eSin;
  return <double>[x, y];
}

// ---------------------------------------------------------------------------
// Rock front layer
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildRockFront(_RockSpec r, TurnTrack turn, int ind, int parent) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  final VPath outline = poly(_outlineOf(r));

  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];

  items.add(grp('base', <Map<String, dynamic>>[
    shStatic('p', outline),
    st('s', 0x08080A, 0.95, 1.35, join: 2),
    gfStatic(
      'g',
      r.baseStops,
      r.baseS,
      r.baseE,
      sProp: anim2(times, <double>[for (final double s in sinT) r.baseS[0] - 7 * s], <double>[for (int i = 0; i < times.length; i++) r.baseS[1]]),
      eProp: anim2(times, <double>[for (final double s in sinT) r.baseE[0] - 11 * s], <double>[for (int i = 0; i < times.length; i++) r.baseE[1]]),
    ),
  ]));

  for (int i = 0; i < r.facets.length; i++) {
    final _Facet f = r.facets[i];
    final Map<String, dynamic> g = gfStatic(
      'g',
      f.stops,
      f.s,
      f.e,
      sProp: f.travel == 0 ? null : anim2(times, <double>[for (final double s in sinT) f.s[0] + f.travel * s], <double>[for (int k = 0; k < times.length; k++) f.s[1]]),
      eProp: f.travel == 0 ? null : anim2(times, <double>[for (final double s in sinT) f.e[0] + f.travel * s], <double>[for (int k = 0; k < times.length; k++) f.e[1]]),
    );
    items.add(grp('f$i', <Map<String, dynamic>>[
      shStatic('p', _flatPoly(_rough(f.pts, 1.25, i))),
      st('s', 0x0A0A0C, 0.34, 0.6, join: 2),
      g,
    ]));
  }

  // Pores and pits slide slightly against the face.
  final List<Map<String, dynamic>> poreItems = <Map<String, dynamic>>[];
  for (int i = 0; i < r.pores.length; i++) {
    final _Pore p = r.pores[i];
    final List<List<double>> blob = _blob(p.x, p.y, p.rx, p.ry, p.seed);
    final List<List<double>> lip = _blobLip(p.x, p.y, p.rx, p.ry, p.seed);
    poreItems.add(grp('bp$i', <Map<String, dynamic>>[
      if (lip.length >= 2)
        grp('lip', <Map<String, dynamic>>[
          shStatic('p', poly(lip, closed: false)),
          st('s', 0xD8C4A4, 0.55, 1.0, cap: 2, join: 2),
        ]),
      grp('cav', <Map<String, dynamic>>[
        shStatic('p', _rawClosed(blob)),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x050506), Stop(0.58, 0x0A090A), Stop(0.85, 0x1B1511), Stop(1, 0x382C1F)],
          <double>[p.x - p.rx * 0.3, p.y - p.ry * 0.35],
          <double>[p.x + p.rx * 1.05, p.y + p.ry * 1.1],
          radial: true,
        ),
      ]),
      grp('rim', <Map<String, dynamic>>[
        elShape('c', p.x + 1.15, p.y + 1.25, p.rx + 0.65, p.ry + 0.65),
        fl('f', r.poreRim, 0.24),
      ]),
      grp('sh', <Map<String, dynamic>>[
        elShape('c', p.x - 1.0, p.y - 1.1, p.rx + 0.7, p.ry + 0.7),
        fl('f', 0x060607, 0.26),
      ]),
    ]));
  }
  for (int i = 0; i < r.pits.length; i++) {
    final _Pit p = r.pits[i];
    poreItems.add(grp('pt$i', <Map<String, dynamic>>[
      if (p.r >= 1.7)
        grp('gl', <Map<String, dynamic>>[
          elShape('c', p.x + p.r * 0.30, p.y + p.r * 0.34, p.r * 0.30, p.r * 0.30),
          fl('f', 0xA49884, 0.42),
        ]),
      grp('cav', <Map<String, dynamic>>[
        elShape('c', p.x, p.y, p.r, p.r),
        fl('f', 0x070708, 0.96),
      ]),
      grp('hi', <Map<String, dynamic>>[
        elShape('c', p.x + 0.55, p.y + 0.65, p.r + 0.45, p.r + 0.45),
        fl('f', r.pitRim, 0.32),
      ]),
    ]));
  }
  items.add(grp(
    'pores',
    poreItems,
    tr: tr(
      p: anim2(times, <double>[for (final double s in sinT) -2.0 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
    ),
  ));

  // Cracks, ledges, shards and mineral flecks ride slightly in front.
  final List<Map<String, dynamic>> surf = <Map<String, dynamic>>[];
  for (int i = 0; i < r.cracks.length; i++) {
    final VPath c = _flatPoly(r.cracks[i]);
    surf.add(grp('ch$i', <Map<String, dynamic>>[
      shStatic('p', shifted(c, 0.9, 0.8)),
      st('s', 0xB8AC98, 0.16, 0.65, cap: 2, join: 2),
    ]));
    surf.add(grp('ck$i', <Map<String, dynamic>>[
      shStatic('p', c),
      st('s', 0x060607, 0.68, 0.9, cap: 2, join: 2),
    ]));
  }
  for (int i = 0; i < r.ledges.length; i++) {
    final _Ledge l = r.ledges[i];
    surf.add(grp('lg$i', <Map<String, dynamic>>[
      shStatic('p', _flatPoly(l.pts)),
      st('s', l.color, l.alpha, l.width, cap: 2, join: 2),
    ]));
  }
  for (int i = 0; i < r.shards.length; i++) {
    final _Shard s = r.shards[i];
    surf.add(grp('s$i', <Map<String, dynamic>>[
      shStatic('p', _flatPoly(_rough(s.pts, 0.8, 50 + i))),
      fl('f', s.color, s.alpha),
    ]));
  }
  for (int i = 0; i < r.flecks.length; i++) {
    final _Fleck f = r.flecks[i];
    surf.add(grp('fk$i', <Map<String, dynamic>>[
      elShape('c', f.x, f.y, f.r, f.r),
      fl('f', f.color, f.alpha),
    ]));
  }
  items.add(grp(
    'surface',
    surf,
    tr: tr(
      p: anim2(times, <double>[for (final double s in sinT) 3.0 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
    ),
  ));

  for (int i = 0; i < r.rims.length; i++) {
    final _Rim rim = r.rims[i];
    final VPath p = _flatPoly(rim.pts);
    items.add(grp('rl$i', <Map<String, dynamic>>[
      grp('soft', <Map<String, dynamic>>[
        shStatic('p', p),
        st('s', rim.color, rim.alpha * 0.22, rim.width * 2.6, cap: 2, join: 2),
      ]),
      grp('hard', <Map<String, dynamic>>[
        shStatic('p', p),
        st('s', rim.color, rim.alpha, rim.width, cap: 2, join: 2),
      ]),
    ]));
  }

  return layer(
    ind: ind,
    nm: 'rock-front',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      grp(
        'face',
        items.reversed.toList(),
        tr: tr(
          a: st2(_kCx, 0),
          p: anim2(times, <double>[for (final double s in sinT) _kCx + _kZF * s], <double>[for (int i = 0; i < times.length; i++) 0]),
          s: anim2(times, <double>[for (final double c in cosT) 100 * c], <double>[for (int i = 0; i < times.length; i++) 100]),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Rock side wall layer (chipped extruded side, behind the front face)
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildRockWall(_RockSpec r, TurnTrack turn, int ind, int parent) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;

  Map<String, dynamic> wallGroup({
    required String nm,
    required List<List<double>> chain,
    required List<double> thick,
    required int rimColor,
    required int outerColor,
    required int midColor,
    required int innerColor,
    required int crackColor,
  }) {
    final int n = chain.length;
    double zBack(int i) => _kZF - thick[i] * (_kZF - _kZB);
    List<double> backPt(int i, int k) => _projWall(chain[i][0], chain[i][1], zBack(i), sinT[k], cosT[k]);
    List<double> frontPt(int i, int k) => _projWall(chain[i][0], chain[i][1], _kZF, sinT[k], cosT[k]);
    List<double> midPt(int i, double f, int k) =>
        _projWall(chain[i][0], chain[i][1], _kZF - thick[i] * (_kZF - _kZB) * f, sinT[k], cosT[k]);

    final List<VPath> fillFrames = <VPath>[
      for (int k = 0; k < times.length; k++)
        _rawClosed(<List<double>>[
          for (int i = 0; i < n; i++) frontPt(i, k),
          for (int i = n - 1; i >= 0; i--) backPt(i, k),
        ]),
    ];
    final List<VPath> rimFrames = <VPath>[
      for (int k = 0; k < times.length; k++) poly(<List<double>>[for (int i = 0; i < n; i++) backPt(i, k)], closed: false),
    ];

    final int mid = n ~/ 2;
    final List<double> gsx = <double>[];
    final List<double> gsy = <double>[];
    final List<double> gex = <double>[];
    final List<double> gey = <double>[];
    for (int k = 0; k < times.length; k++) {
      final List<double> a = backPt(mid, k), b = frontPt(mid, k);
      gsx.add(a[0]);
      gsy.add(a[1]);
      gex.add(b[0]);
      gey.add(b[1]);
    }

    final List<Map<String, dynamic>> strata = <Map<String, dynamic>>[];
    List<VPath> spanFrames(int i0, int count, double f) => <VPath>[
          for (int k = 0; k < times.length; k++)
            poly(<List<double>>[
              for (int j = 0; j < count; j++)
                <double>[
                  midPt(i0 + j, f + (j.isEven ? 0.0 : 0.14), k)[0],
                  midPt(i0 + j, f + (j.isEven ? 0.0 : 0.14), k)[1],
                ],
            ], closed: false),
        ];
    // Lit ridge and dark cracks across the chipped side planes.
    final List<VPath> ridgeFrames = spanFrames(1, 3, 0.72);
    strata.add(grp('ridge', <Map<String, dynamic>>[
      shAnim('p', times, ridgeFrames),
      st('s', rimColor, 0.30, 0.9, cap: 2, join: 2),
    ]));
    for (final List<double> spec in <List<double>>[
      <double>[2, 3, 0.38],
      <double>[mid.toDouble(), 3, 0.55],
      <double>[n - 4, 3, 0.42],
    ]) {
      if (spec[0].toInt() < 1 || spec[0].toInt() + 2 > n - 2) continue;
      strata.add(grp('cr', <Map<String, dynamic>>[
        shAnim('p', times, spanFrames(spec[0].toInt(), spec[1].toInt(), spec[2])),
        st('s', crackColor, 0.55, 0.85, cap: 2, join: 2),
      ]));
    }
    return grp(nm, <Map<String, dynamic>>[
      grp('rim', <Map<String, dynamic>>[
        shAnim('p', times, rimFrames),
        st('s', rimColor, 0.18, 3.8, cap: 2, join: 2),
        st('s', rimColor, 0.78, 1.5, cap: 2, join: 2),
      ]),
      ...strata,
      grp('fill', <Map<String, dynamic>>[
        shAnim('p', times, fillFrames),
        st('s', 0x060608, 0.9, 1.0, join: 2),
        gfStatic(
          'g',
          <Stop>[Stop(0, outerColor), Stop(0.45, midColor), Stop(1, innerColor)],
          const <double>[0, 0],
          const <double>[10, 0],
          sProp: anim2(times, gsx, gsy),
          eProp: anim2(times, gex, gey),
        ),
      ]),
    ]);
  }

  return layer(
    ind: ind,
    nm: 'rock-wall',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      wallGroup(
        nm: 'wallL', chain: r.left, thick: r.leftThick, rimColor: r.wallRimLeft,
        outerColor: 0x8E7E69, midColor: 0x5C5043, innerColor: 0x342D27, crackColor: 0x151210,
      ),
      wallGroup(
        nm: 'wallR', chain: r.right, thick: r.rightThick, rimColor: r.wallRimRight,
        outerColor: 0x5E6B7A, midColor: 0x30363F, innerColor: 0x171A1F, crackColor: 0x08090B,
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Black rectangular base with gold plaque and place pips
// ---------------------------------------------------------------------------

Map<String, dynamic> _plaqueGroup(_RockSpec r, TurnTrack turn) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  final Metal pm = r.pipMetal;
  final List<Map<String, dynamic>> pips = <Map<String, dynamic>>[];
  final double spacing = r.pips == 3 ? 13.0 : 13.5;
  for (int i = 0; i < r.pips; i++) {
    final double x = (i - (r.pips - 1) / 2) * spacing;
    const double y = 0.1;
    pips.add(grp('pip$i', <Map<String, dynamic>>[
      grp('ph', <Map<String, dynamic>>[
        elShape('e', x - 0.95, y - 1.05, 1.0, 1.0),
        fl('f', pm.spec, 0.97),
      ]),
      grp('pi', <Map<String, dynamic>>[
        elShape('e', x, y, 3.0, 3.0),
        gfStatic(
          'g',
          <Stop>[Stop(0, pm.spec), Stop(0.3, pm.light), Stop(0.62, pm.mid), Stop(1, pm.shadow)],
          <double>[x - 1.15, y - 1.25],
          <double>[x + 2.2, y + 2.2],
          radial: true,
        ),
      ]),
      grp('pr', <Map<String, dynamic>>[
        elShape('e', x, y, 3.35, 3.35),
        st('s', pm.deep, 0.95, 1.05, cap: 1, join: 1),
      ]),
      grp('ps', <Map<String, dynamic>>[
        elShape('e', x, y + 0.1, 4.7, 4.7),
        fl('f', 0x1A0D02, 0.97),
      ]),
      grp('pl', <Map<String, dynamic>>[
        shStatic('a', ellipseArcPath(x, y + 0.1, 4.7, 4.7, 0.15, 1.2, 2)),
        st('s', 0xFFE9B0, 0.46, 0.8, cap: 2),
      ]),
    ]));
  }

  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[
    grp('psh', <Map<String, dynamic>>[
      shStatic('r', rrectCenter(0, 1.4, 58.5, 20.5, 5.4)),
      fl('f', 0x000000, 0.55),
    ]),
    grp('br', <Map<String, dynamic>>[
      shStatic('l1', linePath(-22, -5.8, 18, -5.8)),
      shStatic('l2', linePath(-24, 5.6, 20, 5.6)),
      st('s', 0xFFF5D2, 0.16, 0.8, cap: 1),
    ]),
    grp('plate', <Map<String, dynamic>>[
      shStatic('r', rrectCenter(0, 0, 56, 18.5, 4.6)),
      st('s', 0x3F2506, 0.95, 1.1, cap: 1, join: 2),
      gfStatic(
        'g',
        <Stop>[Stop(0, 0xFFF5D2), Stop(0.18, 0xF7C955), Stop(0.46, 0xDCA02B), Stop(0.76, 0x9A6218), Stop(1, 0xFFDD7A)],
        const <double>[-27, -9],
        const <double>[27, 9],
      ),
    ]),
    grp('phi', <Map<String, dynamic>>[
      shStatic('r', rrectCenter(0, -0.4, 54.2, 16.8, 4.0)),
      st('s', 0xFFF9E2, 0.42, 0.75, cap: 1, join: 2),
    ]),
    grp('field', <Map<String, dynamic>>[
      shStatic('r', rrectCenter(0, 0, 50.4, 13.0, 2.7)),
      st('s', 0x5A3608, 0.85, 0.8, cap: 1, join: 2),
      gfStatic(
        'g',
        <Stop>[Stop(0, 0xE9B44A), Stop(0.42, 0xCA8E29), Stop(1, 0x96601A)],
        const <double>[-25, -6.5],
        const <double>[25, 6.5],
      ),
    ]),
    grp('fhl', <Map<String, dynamic>>[
      shStatic('p', poly(const <List<double>>[<double>[-22.5, -5.2], <double>[21.5, -5.2]], closed: false)),
      st('s', 0xFFF7DA, 0.5, 0.7, cap: 2),
    ]),
    ...pips,
  ];

  final List<double> px = <double>[for (final double s in sinT) _bCx + 10.4 * s];
  final List<double> py = <double>[for (final double c in cosT) _bCy + 0.4 * _eCos + 10.4 * c * _eSin];
  final List<double> sx = <double>[for (final double c in cosT) 100 * c];

  return grp(
    'plaque',
    items.reversed.toList(),
    tr: tr(
      p: anim2(times, px, py),
      s: anim2(times, sx, <double>[for (int i = 0; i < times.length; i++) 100]),
    ),
  );
}

Map<String, dynamic> _buildBaseTop(_RockSpec r, TurnTrack turn, int ind, int parent) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  List<double> q(double lx, double ly, double lz, int k) => _projBox(lx, ly, lz, sinT[k], cosT[k]);
  List<VPath> quadFrames(List<List<double>> corners) => <VPath>[
        for (int k = 0; k < times.length; k++) poly(<List<double>>[for (final List<double> c in corners) q(c[0], c[1], c[2], k)]),
      ];
  List<VPath> lineFrames(List<double> a, List<double> b) => <VPath>[
        for (int k = 0; k < times.length; k++) poly(<List<double>>[q(a[0], a[1], a[2], k), q(b[0], b[1], b[2], k)], closed: false),
      ];

  return layer(
    ind: ind,
    nm: 'base-top',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      grp('contact', <Map<String, dynamic>>[
        elShape('e', 0, 0, 50, 50),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x000000, 0.62), Stop(0.55, 0x000000, 0.42), Stop(1, 0x000000, 0.0)],
          const <double>[0, 0],
          const <double>[50, 0],
          radial: true,
        ),
      ], tr: tr(p: st2(120, 239.3), s: st2(0.52, 0.048))),
      grp('topHi', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-_bHw, -_bHh, _bHd], const <double>[_bHw, -_bHh, _bHd])),
        st('s', 0xBEC3CD, 0.62, 1.25, cap: 2),
      ]),
      grp('topEdge', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-_bHw, -_bHh, -_bHd], const <double>[-_bHw, -_bHh, _bHd])),
        st('s', 0x949AA5, 0.45, 1.0, cap: 2),
      ]),
      grp('topGloss', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-34, -_bHh, 2], const <double>[-20, -_bHh, 4])),
        st('s', 0xDEE1E8, 0.45, 1.4, cap: 2),
      ]),
      grp('topFace', <Map<String, dynamic>>[
        shAnim('p', times, quadFrames(const <List<double>>[
          <double>[-_bHw, -_bHh, _bHd],
          <double>[_bHw, -_bHh, _bHd],
          <double>[_bHw, -_bHh, -_bHd],
          <double>[-_bHw, -_bHh, -_bHd],
        ])),
        st('s', 0x050506, 0.95, 1.1, join: 2),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x64666F), Stop(0.35, 0x3E4048), Stop(0.72, 0x24262C), Stop(1, 0x141519)],
          const <double>[78, 238],
          const <double>[164, 242],
          sProp: anim2(times, <double>[for (final double s in sinT) 78 + 4 * s], <double>[for (int i = 0; i < times.length; i++) 238]),
          eProp: anim2(times, <double>[for (final double s in sinT) 164 + 6 * s], <double>[for (int i = 0; i < times.length; i++) 242]),
        ),
      ]),
    ],
  );
}

Map<String, dynamic> _buildBaseBody(_RockSpec r, TurnTrack turn, int ind, int parent) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final List<double> cosT = turn.cosT;
  List<double> q(double lx, double ly, double lz, int k) => _projBox(lx, ly, lz, sinT[k], cosT[k]);
  List<VPath> quadFrames(List<List<double>> corners) => <VPath>[
        for (int k = 0; k < times.length; k++) poly(<List<double>>[for (final List<double> c in corners) q(c[0], c[1], c[2], k)]),
      ];
  List<VPath> lineFrames(List<double> a, List<double> b) => <VPath>[
        for (int k = 0; k < times.length; k++) poly(<List<double>>[q(a[0], a[1], a[2], k), q(b[0], b[1], b[2], k)], closed: false),
      ];

  const List<List<double>> frontCorners = <List<double>>[
    <double>[-_bHw, -_bHh, _bHd],
    <double>[_bHw, -_bHh, _bHd],
    <double>[_bHw, _bHh, _bHd],
    <double>[-_bHw, _bHh, _bHd],
  ];
  const List<List<double>> leftCorners = <List<double>>[
    <double>[-_bHw, -_bHh, -_bHd],
    <double>[-_bHw, _bHh, -_bHd],
    <double>[-_bHw, _bHh, _bHd],
    <double>[-_bHw, -_bHh, _bHd],
  ];
  const List<List<double>> rightCorners = <List<double>>[
    <double>[_bHw, -_bHh, -_bHd],
    <double>[_bHw, _bHh, -_bHd],
    <double>[_bHw, _bHh, _bHd],
    <double>[_bHw, -_bHh, _bHd],
  ];

  final List<double> frontSx = <double>[for (final double s in sinT) 76 + 3 * s];
  final List<double> frontEx = <double>[for (final double s in sinT) 164 + 3 * s];

  return layer(
    ind: ind,
    nm: 'base-body',
    parent: parent,
    shapes: <Map<String, dynamic>>[
      _plaqueGroup(r, turn),
      grp('spec2', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-35, -4, _bHd + 0.2], const <double>[-31, 5, _bHd + 0.2])),
        st('s', 0xDDE0E6, 0.28, 2.0, cap: 2),
      ]),
      grp('band', <Map<String, dynamic>>[
        shAnim('p', times, quadFrames(const <List<double>>[
          <double>[-31, -_bHh + 0.6, _bHd + 0.15],
          <double>[-18, -_bHh + 0.6, _bHd + 0.15],
          <double>[-18, _bHh - 0.6, _bHd + 0.15],
          <double>[-31, _bHh - 0.6, _bHd + 0.15],
        ])),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0xFFFFFF, 0.0), Stop(0.5, 0xE8ECF4, 0.13), Stop(1, 0xFFFFFF, 0.0)],
          const <double>[-31, 250],
          const <double>[-18, 250],
        ),
      ]),
      grp('spec1', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-40, -_bHh + 0.6, _bHd + 0.2], const <double>[-28, -_bHh + 0.6, _bHd + 0.2])),
        st('s', 0xF2F4F8, 0.65, 1.25, cap: 2),
      ]),
      grp('bevB', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-_bHw + 1, _bHh - 0.8, _bHd + 0.1], const <double>[_bHw - 1, _bHh - 0.8, _bHd + 0.1])),
        st('s', 0x6A6E78, 0.58, 1.0, cap: 2),
      ]),
      grp('bevL', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-_bHw + 0.7, -_bHh + 2, _bHd + 0.1], const <double>[-_bHw + 0.7, _bHh - 2, _bHd + 0.1])),
        st('s', 0x8A8F9A, 0.45, 0.9, cap: 2),
      ]),
      grp('bevT', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-_bHw, -_bHh, _bHd + 0.1], const <double>[_bHw, -_bHh, _bHd + 0.1])),
        st('s', 0xC8CCD6, 0.76, 1.25, cap: 2),
      ]),
      grp('frontFace', <Map<String, dynamic>>[
        shAnim('p', times, quadFrames(frontCorners)),
        st('s', 0x040405, 0.95, 1.15, join: 2),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x44464F), Stop(0.28, 0x2A2C33), Stop(0.62, 0x191A1F), Stop(1, 0x0B0B0E)],
          const <double>[76, 241],
          const <double>[164, 262],
          sProp: anim2(times, frontSx, <double>[for (int i = 0; i < times.length; i++) 241]),
          eProp: anim2(times, frontEx, <double>[for (int i = 0; i < times.length; i++) 262]),
        ),
      ]),
      grp('rimR', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[_bHw, -_bHh, -_bHd], const <double>[_bHw, _bHh, -_bHd])),
        st('s', 0x9DB2C7, 0.5, 1.15, cap: 2),
      ]),
      grp('rimL', <Map<String, dynamic>>[
        shAnim('p', times, lineFrames(const <double>[-_bHw, -_bHh, -_bHd], const <double>[-_bHw, _bHh, -_bHd])),
        st('s', 0xB6BCC6, 0.55, 1.25, cap: 2),
      ]),
      grp('sideR', <Map<String, dynamic>>[
        shAnim('p', times, quadFrames(rightCorners)),
        st('s', 0x040405, 0.95, 1.05, join: 2),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x08080A), Stop(0.55, 0x1B1C21), Stop(1, 0x3C3F47)],
          const <double>[164, 250],
          const <double>[154, 250],
          sProp: anim2(times, <double>[for (int k = 0; k < times.length; k++) _bCx + _bHw * cosT[k] - _bHd * sinT[k]], <double>[for (int i = 0; i < times.length; i++) 250]),
          eProp: anim2(times, <double>[for (int k = 0; k < times.length; k++) _bCx + _bHw * cosT[k] + _bHd * sinT[k]], <double>[for (int i = 0; i < times.length; i++) 250]),
        ),
      ]),
      grp('sideL', <Map<String, dynamic>>[
        shAnim('p', times, quadFrames(leftCorners)),
        st('s', 0x040405, 0.95, 1.05, join: 2),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0x0B0B0E), Stop(0.5, 0x2B2C31), Stop(1, 0x565861)],
          const <double>[76, 250],
          const <double>[86, 250],
          sProp: anim2(times, <double>[for (int k = 0; k < times.length; k++) _bCx - _bHw * cosT[k] - _bHd * sinT[k]], <double>[for (int i = 0; i < times.length; i++) 250]),
          eProp: anim2(times, <double>[for (int k = 0; k < times.length; k++) _bCx - _bHw * cosT[k] + _bHd * sinT[k]], <double>[for (int i = 0; i < times.length; i++) 250]),
        ),
      ]),
    ],
  );
}

// ---------------------------------------------------------------------------
// Family builder
// ---------------------------------------------------------------------------

Map<String, dynamic> _buildLava(_RockSpec r) {
  final TurnTrack turn = TurnTrack.sampled(7);
  const int liftInd = 7;
  final VPath baseMask = poly(<List<double>>[
    for (final List<double> c in const <List<double>>[
      <double>[-_bHw, -_bHh, _bHd],
      <double>[_bHw, -_bHh, _bHd],
      <double>[_bHw, _bHh, _bHd],
      <double>[-_bHw, _bHh, _bHd],
    ])
      _projBox(c[0], c[1], c[2], 0, 1),
  ]);
  final VPath baseTopMask = poly(<List<double>>[
    for (final List<double> c in const <List<double>>[
      <double>[-_bHw, -_bHh, _bHd],
      <double>[_bHw, -_bHh, _bHd],
      <double>[_bHw, -_bHh, -_bHd],
      <double>[-_bHw, -_bHh, -_bHd],
    ])
      _projBox(c[0], c[1], c[2], 0, 1),
  ]);

  final Map<String, dynamic> flecks = buildFlecksLayer(
    ind: 0,
    metal: kGold,
    style: CelebrateStyle.medal,
    medalPalette: kMedalGold,
  );
  // The rock is matte, so the shared glint sweeps the glossy base and gold plaque.
  final Map<String, dynamic> glint = buildGlintLayer(
    ind: 1,
    nm: 'glint',
    parent: liftInd,
    masks: <VPath>[baseMask, baseTopMask],
  );
  final Map<String, dynamic> front = _buildRockFront(r, turn, 2, liftInd);
  final Map<String, dynamic> wall = _buildRockWall(r, turn, 3, liftInd);
  final Map<String, dynamic> baseTop = _buildBaseTop(r, turn, 4, liftInd);
  final Map<String, dynamic> baseBody = _buildBaseBody(r, turn, 5, liftInd);
  final Map<String, dynamic> shadow = buildShadowLayer(ind: 6, style: CelebrateStyle.medal);
  final Map<String, dynamic> lift = buildLiftLayer(ind: liftInd, style: CelebrateStyle.medal);

  return lottieDocument(nm: r.key, layers: <Map<String, dynamic>>[
    flecks,
    glint,
    front,
    wall,
    baseTop,
    baseBody,
    shadow,
    lift,
  ]);
}

// ---------------------------------------------------------------------------
// Rock definitions
// ---------------------------------------------------------------------------

final _RockSpec _lava1 = _RockSpec(
  key: 'lava-1',
  pips: 1,
  pipMetal: kGold,
  left: <List<double>>[
    <double>[96, 26], <double>[85, 40], <double>[77, 60], <double>[73, 86],
    <double>[64, 108], <double>[60, 132], <double>[67, 158], <double>[76, 184],
    <double>[82, 208], <double>[90, 226], <double>[96, 240],
  ],
  right: <List<double>>[
    <double>[96, 26], <double>[110, 32], <double>[122, 44], <double>[138, 62],
    <double>[153, 76], <double>[159, 98], <double>[163, 122], <double>[170, 144],
    <double>[165, 172], <double>[160, 204], <double>[150, 240],
  ],
  leftThick: <double>[0, 0.4, 0.75, 0.9, 1.05, 0.85, 1.0, 0.8, 0.95, 0.85, 0.72],
  rightThick: <double>[0, 0.35, 0.7, 0.85, 0.95, 0.8, 1.0, 0.85, 1.05, 0.9, 0.72],
  baseStops: <Stop>[Stop(0, 0x383532), Stop(0.45, 0x242326), Stop(1, 0x121214)],
  baseS: <double>[70, 32],
  baseE: <double>[170, 240],
  facets: <_Facet>[
    _Facet(<double>[96, 66, 110, 58, 122, 74, 142, 92, 146, 122, 130, 146, 106, 144, 94, 104], <Stop>[Stop(0, 0x4A4540), Stop(0.55, 0x2C2B2D), Stop(1, 0x151517)], <double>[94, 58], <double>[146, 146]),
    _Facet(<double>[146, 122, 158, 146, 170, 166, 154, 188, 130, 176, 130, 146], <Stop>[Stop(0, 0x504B46), Stop(0.55, 0x2C2B2E), Stop(1, 0x17181B)], <double>[130, 122], <double>[170, 188]),
    _Facet(<double>[110, 32, 122, 44, 138, 62, 153, 76, 159, 98, 142, 102, 124, 84, 110, 62], <Stop>[Stop(0, 0x9DAAB8), Stop(0.5, 0x606B78), Stop(1, 0x2E343C)], <double>[110, 32], <double>[159, 102], travel: 8),
    _Facet(<double>[159, 98, 163, 122, 170, 144, 158, 146, 146, 122, 142, 102], <Stop>[Stop(0, 0x66717E), Stop(0.5, 0x353C45), Stop(1, 0x171A1F)], <double>[142, 98], <double>[170, 146], travel: 4),
    _Facet(<double>[170, 144, 165, 172, 160, 204, 150, 240, 136, 240, 144, 206, 154, 188, 170, 166], <Stop>[Stop(0, 0x3C4148), Stop(0.5, 0x1C1F24), Stop(1, 0x0B0C0F)], <double>[168, 144], <double>[140, 240]),
    _Facet(<double>[82, 208, 118, 210, 130, 176, 154, 188, 144, 206, 136, 240, 96, 240], <Stop>[Stop(0, 0x403A35), Stop(0.55, 0x252220), Stop(1, 0x111113)], <double>[82, 180], <double>[140, 240]),
    _Facet(<double>[60, 132, 67, 158, 76, 184, 82, 208, 112, 208, 98, 154, 86, 132], <Stop>[Stop(0, 0x6A5D50), Stop(0.55, 0x3D3630), Stop(1, 0x211F1E)], <double>[60, 132], <double>[112, 208]),
    _Facet(<double>[77, 60, 73, 86, 64, 108, 60, 132, 86, 132, 96, 102, 94, 68], <Stop>[Stop(0, 0xA67C58), Stop(0.52, 0x6B523D), Stop(1, 0x342C25)], <double>[70, 60], <double>[96, 132], travel: 6),
    _Facet(<double>[96, 26, 85, 40, 77, 60, 94, 68, 110, 58, 110, 32], <Stop>[Stop(0, 0xC2B49C), Stop(0.5, 0x7E7464), Stop(1, 0x4A433A)], <double>[82, 28], <double>[110, 68], travel: 8),
    _Facet(<double>[64, 108, 73, 86, 82, 96, 78, 116], <Stop>[Stop(0, 0xB09472), Stop(0.55, 0x6E5A45), Stop(1, 0x3C332B)], <double>[64, 86], <double>[82, 116], travel: 7),
    _Facet(<double>[138, 62, 153, 76, 146, 90, 134, 80], <Stop>[Stop(0, 0xB6C4D2), Stop(0.55, 0x687582), Stop(1, 0x38404A)], <double>[134, 62], <double>[153, 90], travel: 8),
    _Facet(<double>[104, 120, 118, 112, 128, 126, 120, 140, 106, 136], <Stop>[Stop(0, 0x2A2829), Stop(0.55, 0x19181A), Stop(1, 0x0E0E10)], <double>[104, 112], <double>[128, 140]),
    _Facet(<double>[72, 160, 86, 166, 90, 182, 78, 178], <Stop>[Stop(0, 0x8E7A62), Stop(0.55, 0x4E4338), Stop(1, 0x2A2522)], <double>[72, 160], <double>[90, 182], travel: 4),
    _Facet(<double>[148, 196, 160, 204, 150, 224, 140, 214], <Stop>[Stop(0, 0x565E68), Stop(0.55, 0x2C3138), Stop(1, 0x15171B)], <double>[140, 196], <double>[160, 224], travel: 3),
    _Facet(<double>[67, 158, 76, 184, 84, 186, 76, 164], <Stop>[Stop(0, 0x8A7965), Stop(0.55, 0x4B4137), Stop(1, 0x282320)], <double>[67, 158], <double>[84, 186], travel: 4),
  ],
  pores: <_Pore>[
    _Pore(116, 104, 9.0, 6.0, 0), _Pore(134, 124, 5.2, 8.0, 1), _Pore(108, 156, 7.4, 4.6, 2),
    _Pore(146, 164, 4.4, 5.2, 3), _Pore(120, 198, 7.0, 4.6, 4), _Pore(92, 96, 4.2, 5.2, 5),
    _Pore(154, 122, 3.6, 4.6, 6), _Pore(88, 180, 4.0, 4.8, 7), _Pore(140, 220, 4.4, 3.8, 8),
    _Pore(132, 148, 3.4, 3.0, 9), _Pore(98, 132, 3.2, 3.6, 10),
  ],
  pits: <_Pit>[
    _Pit(88, 54, 2.0), _Pit(99, 46, 1.7), _Pit(114, 44, 1.8), _Pit(124, 60, 2.2),
    _Pit(134, 80, 1.9), _Pit(148, 94, 1.7), _Pit(82, 82, 2.4), _Pit(78, 112, 1.9),
    _Pit(70, 124, 2.2), _Pit(88, 120, 1.7), _Pit(102, 86, 1.5), _Pit(126, 92, 1.8),
    _Pit(144, 140, 2.0), _Pit(156, 150, 1.5), _Pit(160, 166, 1.9), _Pit(94, 170, 2.0),
    _Pit(110, 182, 1.6), _Pit(128, 186, 1.9), _Pit(150, 202, 1.7), _Pit(104, 214, 2.1),
    _Pit(124, 222, 1.8), _Pit(140, 230, 1.5), _Pit(86, 206, 1.7), _Pit(116, 230, 1.4),
    _Pit(136, 114, 1.5), _Pit(74, 176, 1.8), _Pit(90, 228, 1.5), _Pit(126, 66, 1.6),
    _Pit(100, 120, 1.5), _Pit(154, 182, 1.5), _Pit(144, 108, 1.4), _Pit(112, 168, 1.4),
    _Pit(158, 216, 1.4), _Pit(78, 196, 1.5), _Pit(92, 142, 1.4), _Pit(102, 66, 1.3),
  ],
  shards: <_Shard>[
    _Shard(<double>[98, 30, 87, 42, 92, 54], 0xEDE0C8, 0.60),
    _Shard(<double>[124, 52, 136, 62, 142, 76, 132, 78], 0xC0D0E0, 0.45),
    _Shard(<double>[100, 112, 110, 104, 116, 118, 106, 130], 0xA89A86, 0.32),
    _Shard(<double>[146, 168, 158, 178, 152, 188, 144, 180], 0xADBDCE, 0.32),
    _Shard(<double>[64, 148, 74, 156, 70, 170], 0xBCA68C, 0.34),
    _Shard(<double>[120, 210, 132, 218, 128, 228, 118, 222], 0x938B7C, 0.28),
    _Shard(<double>[80, 76, 88, 82, 84, 94], 0xD8C7AA, 0.40),
    _Shard(<double>[150, 210, 158, 218, 150, 228], 0x8C98A6, 0.30),
    _Shard(<double>[84, 196, 92, 202, 88, 212], 0xA89A86, 0.28),
  ],
  ledges: <_Ledge>[
    _Ledge(<double>[77, 60, 94, 68, 110, 58], 0xE8D7B8, 0.50, 1.0),
    _Ledge(<double>[110, 32, 122, 44, 138, 62], 0xC8D8E8, 0.45, 0.95),
    _Ledge(<double>[60, 132, 67, 158, 76, 184], 0xD8C2A0, 0.42, 0.95),
    _Ledge(<double>[146, 122, 158, 146, 170, 166], 0x9FB2C6, 0.35, 0.85),
    _Ledge(<double>[82, 208, 96, 196, 112, 208], 0xB8A58C, 0.35, 0.85),
  ],
  flecks: <_Fleck>[
    _Fleck(89, 64, 0.9, 0xE8D7B8, 0.70), _Fleck(103, 84, 0.8, 0xD8C7AA, 0.60),
    _Fleck(118, 70, 0.8, 0xC8D8E8, 0.55), _Fleck(133, 96, 0.9, 0xB8C8D8, 0.55),
    _Fleck(147, 112, 0.8, 0xD8C7AA, 0.50), _Fleck(76, 108, 0.9, 0xE0C8A0, 0.60),
    _Fleck(70, 142, 0.8, 0xD8C2A0, 0.55), _Fleck(88, 152, 0.8, 0xE0D0B0, 0.50),
    _Fleck(116, 146, 0.8, 0xC0B8A8, 0.50), _Fleck(138, 154, 0.9, 0xB8C8D8, 0.50),
    _Fleck(156, 162, 0.8, 0xC8D8E8, 0.50), _Fleck(100, 176, 0.9, 0xD8C7AA, 0.50),
    _Fleck(126, 184, 0.8, 0xB8A58C, 0.50), _Fleck(146, 200, 0.8, 0xA8B8C8, 0.50),
    _Fleck(112, 220, 0.8, 0xD0C0A8, 0.45), _Fleck(90, 214, 0.8, 0xC8B698, 0.50),
    _Fleck(136, 228, 0.8, 0xA8B4C0, 0.45), _Fleck(152, 106, 0.8, 0xC0D0E0, 0.50),
    _Fleck(104, 42, 0.8, 0xF0E4D0, 0.60), _Fleck(120, 54, 0.8, 0xD0E0F0, 0.55),
  ],
  cracks: <List<double>>[
    <double>[102, 84, 112, 94, 118, 106, 126, 118],
    <double>[128, 148, 134, 160, 132, 174, 140, 186],
    <double>[78, 164, 88, 176, 94, 192],
    <double>[144, 194, 136, 204, 138, 216],
    <double>[112, 182, 118, 192, 114, 204],
  ],
  rims: <_Rim>[
    _Rim(<double>[85, 40, 77, 60, 73, 86, 64, 108, 60, 132], 0xF8EACA, 0.9, 1.75),
    _Rim(<double>[96, 26, 110, 32, 122, 44], 0xEFE5D2, 0.72, 1.3),
    _Rim(<double>[122, 44, 138, 62, 153, 76, 159, 98], 0xAEC2D8, 0.58, 1.25),
    _Rim(<double>[163, 122, 170, 144, 165, 172, 160, 204, 150, 240], 0x93A9BF, 0.45, 1.15),
    _Rim(<double>[60, 132, 67, 158, 76, 184], 0xD6BE9C, 0.45, 1.1),
  ],
  wallLeftTones: <int>[0x76685A, 0x5A4E42, 0x6C5F4F, 0x4F4439, 0x635646, 0x554A3E, 0x6A5C4B, 0x4A4036, 0x594E41, 0x40372F],
  wallRightTones: <int>[0x3B4149, 0x2A2F36, 0x333941, 0x22262C, 0x2F343C, 0x1E2228, 0x2A2F36, 0x1A1D22, 0x24282E, 0x15171B],
  wallRimLeft: 0xF0DFC0,
  wallRimRight: 0x9AB0C6,
  poreRim: 0xBCA98E,
  pitRim: 0xA49683,
);

final _RockSpec _lava2 = _RockSpec(
  key: 'lava-2',
  pips: 2,
  pipMetal: kSilver,
  left: <List<double>>[
    <double>[104, 96], <double>[95, 106], <double>[88, 122], <double>[82, 140],
    <double>[85, 158], <double>[80, 174], <double>[88, 190], <double>[88, 210],
    <double>[96, 226], <double>[100, 240],
  ],
  right: <List<double>>[
    <double>[104, 96], <double>[114, 102], <double>[122, 112], <double>[132, 118],
    <double>[141, 109], <double>[150, 120], <double>[157, 140], <double>[154, 162],
    <double>[158, 184], <double>[150, 208], <double>[146, 240],
  ],
  leftThick: <double>[0, 0.45, 0.8, 1.0, 0.85, 1.05, 0.85, 0.95, 0.85, 0.72],
  rightThick: <double>[0, 0.35, 0.65, 0.85, 0.95, 0.85, 1.0, 0.85, 0.95, 0.85, 0.72],
  baseStops: <Stop>[Stop(0, 0x3D3935), Stop(0.5, 0x272524), Stop(1, 0x121214)],
  baseS: <double>[84, 102],
  baseE: <double>[156, 238],
  facets: <_Facet>[
    _Facet(<double>[102, 142, 114, 128, 138, 136, 148, 156, 142, 180, 116, 178, 100, 162], <Stop>[Stop(0, 0x413C39), Stop(0.5, 0x262427), Stop(1, 0x131315)], <double>[100, 128], <double>[148, 180]),
    _Facet(<double>[148, 156, 154, 162, 158, 184, 132, 196, 142, 180], <Stop>[Stop(0, 0x5F6B79), Stop(0.55, 0x323A43), Stop(1, 0x1A1E24)], <double>[140, 156], <double>[158, 196]),
    _Facet(<double>[114, 102, 122, 112, 132, 118, 141, 109, 150, 120, 157, 140, 138, 142, 114, 130], <Stop>[Stop(0, 0x9DAAB7), Stop(0.5, 0x5E6A77), Stop(1, 0x2E343C)], <double>[114, 102], <double>[157, 142], travel: 7),
    _Facet(<double>[104, 96, 95, 106, 88, 122, 82, 140, 100, 146, 114, 130, 114, 102], <Stop>[Stop(0, 0xB8AA94), Stop(0.5, 0x766959), Stop(1, 0x403830)], <double>[88, 96], <double>[114, 146], travel: 8),
    _Facet(<double>[82, 140, 85, 158, 80, 174, 88, 190, 114, 192, 116, 178, 100, 162, 100, 146], <Stop>[Stop(0, 0x746555), Stop(0.55, 0x453C34), Stop(1, 0x252120)], <double>[82, 140], <double>[116, 192], travel: 3),
    _Facet(<double>[88, 210, 96, 226, 100, 240, 146, 240, 150, 208, 132, 196, 114, 192, 88, 190], <Stop>[Stop(0, 0x403A35), Stop(0.55, 0x262321), Stop(1, 0x111113)], <double>[90, 190], <double>[148, 240]),
    _Facet(<double>[132, 118, 141, 109, 148, 118, 139, 127], <Stop>[Stop(0, 0xB4C4D4), Stop(0.55, 0x66737F), Stop(1, 0x353D45)], <double>[131, 104], <double>[147, 124], travel: 7),
    _Facet(<double>[88, 122, 95, 106, 102, 114, 94, 130], <Stop>[Stop(0, 0xC2B094), Stop(0.55, 0x7A6A56), Stop(1, 0x41382F)], <double>[88, 106], <double>[102, 130], travel: 8),
    _Facet(<double>[114, 152, 126, 146, 134, 158, 126, 170, 114, 166], <Stop>[Stop(0, 0x2E2B2B), Stop(0.55, 0x1B1A1C), Stop(1, 0x0E0E10)], <double>[114, 146], <double>[134, 170]),
    _Facet(<double>[140, 206, 152, 208, 148, 226, 136, 220], <Stop>[Stop(0, 0x58606B), Stop(0.55, 0x2D3239), Stop(1, 0x15171B)], <double>[136, 206], <double>[152, 226], travel: 3),
    _Facet(<double>[80, 174, 88, 190, 96, 190, 88, 176], <Stop>[Stop(0, 0x8C7A64), Stop(0.55, 0x4D4237), Stop(1, 0x2A2420)], <double>[80, 174], <double>[96, 190], travel: 4),
    _Facet(<double>[104, 214, 116, 208, 120, 220, 108, 228], <Stop>[Stop(0, 0x6E6354), Stop(0.55, 0x3E372F), Stop(1, 0x221F1D)], <double>[104, 208], <double>[120, 228]),
  ],
  pores: <_Pore>[
    _Pore(118, 152, 7.6, 6.4, 0), _Pore(134, 168, 5.0, 5.8, 1), _Pore(104, 172, 4.8, 5.2, 2),
    _Pore(124, 198, 5.4, 4.2, 3), _Pore(144, 144, 3.6, 4.0, 4), _Pore(96, 142, 3.2, 3.8, 5),
    _Pore(114, 220, 3.8, 3.2, 6), _Pore(130, 134, 3.0, 3.2, 7), _Pore(142, 196, 3.2, 3.0, 8),
  ],
  pits: <_Pit>[
    _Pit(98, 120, 1.8), _Pit(108, 116, 1.6), _Pit(124, 128, 1.9), _Pit(138, 126, 1.7),
    _Pit(148, 138, 1.6), _Pit(90, 146, 2.0), _Pit(92, 178, 1.8), _Pit(102, 188, 1.7),
    _Pit(120, 178, 1.5), _Pit(138, 186, 1.8), _Pit(142, 204, 1.6), _Pit(106, 204, 1.9),
    _Pit(132, 220, 1.7), _Pit(110, 230, 1.5), _Pit(134, 234, 1.4), _Pit(100, 162, 1.6),
    _Pit(150, 170, 1.5), _Pit(88, 160, 1.6), _Pit(126, 164, 1.4), _Pit(114, 134, 1.5),
    _Pit(94, 196, 1.5), _Pit(122, 212, 1.5), _Pit(90, 128, 1.4), _Pit(150, 152, 1.4),
    _Pit(104, 106, 1.4), _Pit(146, 182, 1.4), _Pit(118, 188, 1.4), _Pit(98, 218, 1.4),
  ],
  shards: <_Shard>[
    _Shard(<double>[106, 100, 96, 110, 100, 122], 0xF0E2C8, 0.58),
    _Shard(<double>[145, 113, 152, 128, 148, 134], 0xBACADB, 0.45),
    _Shard(<double>[108, 148, 118, 140, 122, 152, 112, 162], 0xAA9C88, 0.32),
    _Shard(<double>[146, 170, 154, 178, 150, 186], 0xADBDCE, 0.32),
    _Shard(<double>[92, 152, 98, 160, 94, 170], 0xBCA68C, 0.32),
    _Shard(<double>[114, 208, 124, 212, 120, 220], 0x978F80, 0.28),
    _Shard(<double>[126, 124, 134, 122, 138, 130], 0xC8D8E8, 0.35),
    _Shard(<double>[86, 182, 92, 188, 88, 196], 0xA89A86, 0.28),
  ],
  ledges: <_Ledge>[
    _Ledge(<double>[104, 96, 95, 106, 88, 122, 82, 140], 0xEBDABA, 0.48, 1.0),
    _Ledge(<double>[141, 109, 150, 120, 157, 140], 0xC0D0E2, 0.42, 0.95),
    _Ledge(<double>[141, 109, 132, 118, 122, 112], 0xD8E2EE, 0.40, 0.85),
    _Ledge(<double>[80, 174, 88, 190, 88, 210], 0xD2BC9E, 0.38, 0.9),
    _Ledge(<double>[148, 156, 158, 184, 150, 208], 0x9FB2C6, 0.32, 0.8),
  ],
  flecks: <_Fleck>[
    _Fleck(100, 112, 0.9, 0xF0E2C8, 0.65), _Fleck(90, 132, 0.8, 0xE8D7B8, 0.60),
    _Fleck(108, 124, 0.8, 0xD0E0F0, 0.55), _Fleck(124, 126, 0.8, 0xD8C7AA, 0.50),
    _Fleck(136, 136, 0.8, 0xC0D0E0, 0.50), _Fleck(150, 146, 0.8, 0xB8C8D8, 0.50),
    _Fleck(92, 168, 0.8, 0xE0C8A0, 0.55), _Fleck(106, 170, 0.8, 0xD8C2A0, 0.50),
    _Fleck(122, 182, 0.8, 0xB8C8D8, 0.50), _Fleck(140, 190, 0.8, 0xC0D0E0, 0.50),
    _Fleck(98, 204, 0.8, 0xD0C0A8, 0.50), _Fleck(134, 212, 0.8, 0xA8B8C8, 0.50),
    _Fleck(116, 228, 0.8, 0xD0C0A8, 0.45), _Fleck(142, 158, 0.8, 0xC8D8E8, 0.50),
    _Fleck(104, 186, 0.8, 0xD8C7AA, 0.45), _Fleck(144, 200, 0.8, 0xA8B4C0, 0.45),
    _Fleck(96, 138, 0.8, 0xE0D0B0, 0.50), _Fleck(118, 108, 0.8, 0xD8E4F0, 0.50),
  ],
  cracks: <List<double>>[
    <double>[106, 140, 114, 146, 112, 160, 120, 168],
    <double>[128, 190, 134, 198, 130, 210, 136, 216],
    <double>[94, 184, 100, 194, 98, 206],
    <double>[140, 148, 136, 158, 142, 166],
    <double>[112, 174, 118, 182, 114, 190],
  ],
  rims: <_Rim>[
    _Rim(<double>[104, 96, 95, 106, 88, 122, 82, 140, 85, 158], 0xF8EACA, 0.9, 1.75),
    _Rim(<double>[104, 96, 114, 102, 122, 112], 0xE6DCC8, 0.58, 1.2),
    _Rim(<double>[141, 109, 150, 120, 157, 140, 154, 162], 0xAEC2D8, 0.62, 1.3),
    _Rim(<double>[154, 162, 158, 184, 150, 208, 146, 240], 0x93A9BF, 0.45, 1.15),
    _Rim(<double>[85, 158, 80, 174, 88, 190], 0xD6BE9C, 0.45, 1.1),
  ],
  wallLeftTones: <int>[0x76685A, 0x5A4E42, 0x6C5F4F, 0x4F4439, 0x635646, 0x554A3E, 0x6A5C4B, 0x4A4036, 0x594E41],
  wallRightTones: <int>[0x3B4149, 0x2A2F36, 0x333941, 0x22262C, 0x2F343C, 0x1E2228, 0x2A2F36, 0x1A1D22, 0x24282E, 0x15171B],
  wallRimLeft: 0xF0DFC0,
  wallRimRight: 0x9AB0C6,
  poreRim: 0xBCA98E,
  pitRim: 0xA49683,
);

final _RockSpec _lava3 = _RockSpec(
  key: 'lava-3',
  pips: 3,
  pipMetal: kBronze,
  left: <List<double>>[
    <double>[96, 126], <double>[86, 136], <double>[80, 152], <double>[74, 168],
    <double>[76, 190], <double>[72, 204], <double>[80, 220], <double>[88, 232],
    <double>[96, 240],
  ],
  right: <List<double>>[
    <double>[96, 126], <double>[110, 132], <double>[122, 140], <double>[134, 138],
    <double>[146, 144], <double>[158, 160], <double>[166, 180], <double>[162, 200],
    <double>[164, 216], <double>[152, 232], <double>[146, 240],
  ],
  leftThick: <double>[0, 0.45, 0.85, 1.0, 0.85, 1.05, 0.9, 0.95, 0.72],
  rightThick: <double>[0, 0.35, 0.65, 0.85, 0.95, 1.0, 0.85, 1.0, 0.85, 0.9, 0.72],
  baseStops: <Stop>[Stop(0, 0x3D3C3A), Stop(0.5, 0x272728), Stop(1, 0x141517)],
  baseS: <double>[78, 138],
  baseE: <double>[164, 240],
  facets: <_Facet>[
    _Facet(<double>[96, 126, 86, 136, 80, 152, 74, 168, 96, 178, 106, 160, 110, 132], <Stop>[Stop(0, 0xB4A998), Stop(0.5, 0x746C60), Stop(1, 0x3F3B35)], <double>[80, 126], <double>[110, 178], travel: 8),
    _Facet(<double>[110, 132, 122, 140, 134, 138, 146, 144, 154, 158, 132, 172, 104, 160], <Stop>[Stop(0, 0x8F9399), Stop(0.5, 0x4F535A), Stop(1, 0x282B30)], <double>[110, 132], <double>[154, 172], travel: 5),
    _Facet(<double>[154, 158, 158, 160, 166, 180, 162, 200, 144, 198, 140, 178, 132, 172], <Stop>[Stop(0, 0x8090A1), Stop(0.55, 0x3C4751), Stop(1, 0x1B2026)], <double>[140, 158], <double>[166, 200], travel: 4),
    _Facet(<double>[104, 160, 132, 172, 140, 178, 144, 198, 124, 202, 98, 192, 96, 178], <Stop>[Stop(0, 0x484440), Stop(0.5, 0x2A292C), Stop(1, 0x151517)], <double>[96, 160], <double>[144, 202]),
    _Facet(<double>[74, 168, 76, 190, 72, 204, 80, 220, 88, 232, 96, 240, 118, 240, 114, 212, 98, 192, 96, 178], <Stop>[Stop(0, 0x6A6158), Stop(0.55, 0x3F3A35), Stop(1, 0x211F1F)], <double>[74, 168], <double>[118, 240], travel: 3),
    _Facet(<double>[124, 202, 144, 198, 162, 200, 164, 216, 152, 232, 146, 240, 118, 240, 114, 212], <Stop>[Stop(0, 0x3E434A), Stop(0.5, 0x1E2227), Stop(1, 0x0C0D10)], <double>[144, 198], <double>[118, 240]),
    _Facet(<double>[134, 138, 146, 144, 140, 154, 130, 148], <Stop>[Stop(0, 0xB6C4D2), Stop(0.55, 0x687482), Stop(1, 0x363E46)], <double>[130, 138], <double>[146, 154], travel: 6),
    _Facet(<double>[86, 136, 96, 126, 104, 136, 94, 146], <Stop>[Stop(0, 0xC6B69C), Stop(0.55, 0x7E6E5A), Stop(1, 0x433A31)], <double>[86, 126], <double>[104, 146], travel: 8),
    _Facet(<double>[110, 174, 122, 170, 130, 182, 122, 192, 110, 188], <Stop>[Stop(0, 0x302D2C), Stop(0.55, 0x1C1B1D), Stop(1, 0x0E0E10)], <double>[110, 170], <double>[130, 192]),
    _Facet(<double>[146, 206, 160, 210, 152, 224, 142, 218], <Stop>[Stop(0, 0x5C646F), Stop(0.55, 0x2F343B), Stop(1, 0x15171B)], <double>[142, 206], <double>[160, 224], travel: 3),
    _Facet(<double>[80, 152, 90, 156, 86, 170, 76, 164], <Stop>[Stop(0, 0x968874), Stop(0.55, 0x564B3F), Stop(1, 0x2C2723)], <double>[80, 152], <double>[90, 170], travel: 5),
    _Facet(<double>[100, 214, 112, 210, 116, 222, 104, 230], <Stop>[Stop(0, 0x756A5C), Stop(0.55, 0x423B33), Stop(1, 0x231F1D)], <double>[100, 210], <double>[116, 230]),
  ],
  pores: <_Pore>[
    _Pore(112, 176, 6.8, 5.4, 0), _Pore(134, 190, 6.0, 4.8, 1), _Pore(92, 196, 4.6, 5.4, 2),
    _Pore(120, 220, 5.2, 4.0, 3), _Pore(150, 176, 3.6, 4.2, 4), _Pore(102, 156, 3.2, 3.6, 5),
    _Pore(146, 216, 3.6, 3.2, 6), _Pore(124, 160, 3.0, 2.8, 7), _Pore(84, 212, 3.0, 3.2, 8),
  ],
  pits: <_Pit>[
    _Pit(88, 160, 1.8), _Pit(98, 148, 1.6), _Pit(116, 150, 1.7), _Pit(134, 158, 1.8),
    _Pit(146, 164, 1.6), _Pit(158, 180, 1.9), _Pit(160, 196, 1.6), _Pit(150, 208, 1.5),
    _Pit(138, 206, 1.6), _Pit(122, 194, 1.5), _Pit(104, 184, 1.7), _Pit(84, 182, 1.8),
    _Pit(80, 200, 1.7), _Pit(96, 222, 1.6), _Pit(112, 232, 1.5), _Pit(134, 232, 1.6),
    _Pit(128, 210, 1.4), _Pit(112, 164, 1.4), _Pit(140, 174, 1.4), _Pit(148, 194, 1.4),
    _Pit(90, 174, 1.5), _Pit(102, 218, 1.5), _Pit(124, 236, 1.3), _Pit(92, 230, 1.4),
    _Pit(142, 184, 1.4), _Pit(156, 214, 1.4), _Pit(88, 200, 1.4), _Pit(118, 208, 1.4),
  ],
  shards: <_Shard>[
    _Shard(<double>[98, 130, 88, 140, 92, 152], 0xF0E3CC, 0.58),
    _Shard(<double>[128, 146, 140, 144, 148, 152, 138, 156], 0xC2D0DE, 0.45),
    _Shard(<double>[110, 166, 120, 160, 124, 172, 114, 180], 0xB2A490, 0.32),
    _Shard(<double>[146, 182, 156, 190, 152, 200], 0xAABBCC, 0.32),
    _Shard(<double>[82, 188, 90, 194, 86, 206], 0xBCAA92, 0.32),
    _Shard(<double>[128, 218, 140, 222, 136, 230], 0x99958E, 0.28),
    _Shard(<double>[102, 206, 112, 210, 108, 220], 0xA49E94, 0.28),
    _Shard(<double>[150, 168, 158, 174, 154, 182], 0xB0C0D0, 0.32),
  ],
  ledges: <_Ledge>[
    _Ledge(<double>[96, 126, 86, 136, 80, 152, 74, 168], 0xEBDABA, 0.48, 1.0),
    _Ledge(<double>[96, 126, 110, 132, 122, 140], 0xDCD4C4, 0.45, 0.95),
    _Ledge(<double>[134, 138, 146, 144, 158, 160], 0xC4D4E4, 0.42, 0.9),
    _Ledge(<double>[158, 160, 166, 180, 162, 200], 0x9FB2C6, 0.35, 0.85),
    _Ledge(<double>[74, 168, 76, 190, 72, 204], 0xD2BC9E, 0.38, 0.9),
  ],
  flecks: <_Fleck>[
    _Fleck(92, 146, 0.9, 0xF0E3CC, 0.65), _Fleck(84, 162, 0.8, 0xE8D7B8, 0.60),
    _Fleck(104, 144, 0.8, 0xD0E0F0, 0.55), _Fleck(118, 148, 0.8, 0xD8C7AA, 0.50),
    _Fleck(132, 156, 0.8, 0xC0D0E0, 0.50), _Fleck(148, 164, 0.8, 0xB8C8D8, 0.50),
    _Fleck(86, 180, 0.8, 0xE0C8A0, 0.55), _Fleck(102, 178, 0.8, 0xD8C2A0, 0.50),
    _Fleck(122, 186, 0.8, 0xB8C8D8, 0.50), _Fleck(140, 192, 0.8, 0xC0D0E0, 0.50),
    _Fleck(96, 204, 0.8, 0xD0C0A8, 0.50), _Fleck(134, 208, 0.8, 0xA8B8C8, 0.50),
    _Fleck(114, 226, 0.8, 0xD0C0A8, 0.45), _Fleck(152, 186, 0.8, 0xC8D8E8, 0.50),
    _Fleck(108, 196, 0.8, 0xD8C7AA, 0.45), _Fleck(144, 224, 0.8, 0xA8B4C0, 0.45),
    _Fleck(80, 176, 0.8, 0xE0D0B0, 0.50), _Fleck(124, 138, 0.8, 0xD8E4F0, 0.50),
  ],
  cracks: <List<double>>[
    <double>[100, 160, 108, 166, 106, 178, 114, 186],
    <double>[120, 198, 128, 204, 126, 216, 132, 224],
    <double>[86, 200, 94, 208, 92, 220],
    <double>[142, 180, 136, 190, 140, 198],
    <double>[104, 196, 110, 204, 106, 214],
  ],
  rims: <_Rim>[
    _Rim(<double>[96, 126, 86, 136, 80, 152, 74, 168, 76, 190], 0xF8EACA, 0.9, 1.75),
    _Rim(<double>[96, 126, 110, 132, 122, 140], 0xEFE5D2, 0.68, 1.3),
    _Rim(<double>[134, 138, 146, 144, 158, 160, 166, 180], 0xAEC2D8, 0.62, 1.3),
    _Rim(<double>[166, 180, 162, 200, 164, 216, 152, 232, 146, 240], 0x93A9BF, 0.45, 1.15),
    _Rim(<double>[76, 190, 72, 204, 80, 220], 0xD6BE9C, 0.45, 1.1),
  ],
  wallLeftTones: <int>[0x7A7064, 0x62594E, 0x706659, 0x574E44, 0x665C50, 0x5C5348, 0x6C6255, 0x4E463D],
  wallRightTones: <int>[0x404650, 0x2E333B, 0x383E47, 0x262B32, 0x323841, 0x22262D, 0x2E333B, 0x1D2127, 0x282D34, 0x181B20],
  wallRimLeft: 0xF0DFC0,
  wallRimRight: 0x9AB0C6,
  poreRim: 0xC0B29C,
  pitRim: 0xA89C8C,
);

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'lava-1', build: () => _buildLava(_lava1)),
  TrophyArt(key: 'lava-2', build: () => _buildLava(_lava2)),
  TrophyArt(key: 'lava-3', build: () => _buildLava(_lava3)),
];
