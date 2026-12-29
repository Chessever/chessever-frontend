import 'dart:math' as math;

import '../art.dart';
import '../core/base.dart';
import '../core/celebrate.dart';
import '../core/glint.dart';
import '../core/lottie.dart';
import '../core/palette.dart';
import '../core/path.dart';
import '../core/turn.dart';

// ---------------------------------------------------------------------------
// Cut-out acrylic awards: clear acrylic knight with slotted mane, and openwork
// chess piece silhouette with silver frame and translucent checkerboard fill.
// ---------------------------------------------------------------------------

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'acrylic-knight-1', build: () => buildAcrylicKnight(1)),
  TrophyArt(key: 'acrylic-piece-blue-1', build: () => buildAcrylicPiece('blue', _kBlue, 1)),
  TrophyArt(key: 'acrylic-piece-red-1', build: () => buildAcrylicPiece('red', _kRed, 1)),
];

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

VPath _local(VPath p) => shifted(p, -120, 0);

Map<String, dynamic> _turnPos(TurnTrack turn, double z, [double y = 0]) => anim2(
      turn.times,
      <double>[for (final double s in turn.sinT) 120 + z * s],
      <double>[for (int i = 0; i < turn.times.length; i++) y],
    );

Map<String, dynamic> _turnScale(TurnTrack turn) => anim2(
      turn.times,
      <double>[for (final double c in turn.cosT) 100 * c],
      <double>[for (int i = 0; i < turn.times.length; i++) 100],
    );

Map<String, dynamic> _turnKs(TurnTrack turn, double z) => tr(p: _turnPos(turn, z), s: _turnScale(turn));

/// Symmetric closed path about x = 120. [segs] run down the right side from
/// (120, topY) to (bottomX, bottomY), each entry a cubic [c1x, c1y, c2x, c2y, x, y].
VPath _symClosed(double topY, List<List<double>> segs, double bottomX, double bottomY) {
  final P p = P()..m(120, topY);
  for (final List<double> s in segs) {
    p.c(s[0], s[1], s[2], s[3], s[4], s[5]);
  }
  p.l(240 - bottomX, bottomY);
  for (int i = segs.length - 1; i >= 0; i--) {
    final List<double> s = segs[i];
    final double ex = i == 0 ? 120.0 : segs[i - 1][4];
    final double ey = i == 0 ? topY : segs[i - 1][5];
    p.c(240 - s[2], s[3], 240 - s[0], s[1], 240 - ex, ey);
  }
  p.z();
  return p.build();
}

/// Rounded slot (stadium) from (x1, y1) to (x2, y2) with radius r.
VPath _capsule(double x1, double y1, double x2, double y2, double r) {
  final double dx = x2 - x1, dy = y2 - y1;
  final double len = math.sqrt(dx * dx + dy * dy);
  final double ux = dx / len, uy = dy / len;
  final double nx = -uy, ny = ux;
  final double k = kKappa * r;
  final P p = P()
    ..m(x1 + nx * r, y1 + ny * r)
    ..l(x2 + nx * r, y2 + ny * r)
    ..c(x2 + nx * r + ux * k, y2 + ny * r + uy * k, x2 + ux * r - nx * k, y2 + uy * r - ny * k, x2 + ux * r, y2 + uy * r)
    ..c(x2 + ux * r - nx * k, y2 + uy * r - ny * k, x2 - nx * r - ux * k, y2 - ny * r - uy * k, x2 - nx * r, y2 - ny * r)
    ..l(x1 - nx * r, y1 - ny * r)
    ..c(x1 - nx * r - ux * k, y1 - ny * r - uy * k, x1 - ux * r + nx * k, y1 - uy * r + ny * k, x1 - ux * r, y1 - uy * r)
    ..c(x1 - ux * r + nx * k, y1 - uy * r + ny * k, x1 + nx * r + ux * k, y1 + ny * r + uy * k, x1 + nx * r, y1 + ny * r)
    ..z();
  return p.build();
}

// ---------------------------------------------------------------------------
// Black lacquer base with silver foot band and shared pip plaque
// ---------------------------------------------------------------------------

const List<double> _kLacquerStops = <double>[0, 0.08, 0.25, 0.38, 0.58, 0.72, 0.88, 1];
const List<int> _kLacquerCols = <int>[0xFF07080A, 0xFF1A1E24, 0xFF4E5866, 0xFF242932, 0xFF0C0E12, 0xFF060709, 0xFF2C3340, 0xFF050608];

Map<String, dynamic> _sidePlatesGroup(TurnTrack turn) {
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  for (final int side in const <int>[-1, 1]) {
    final double x = side * 44.5;
    items.add(grp('sp$side', <Map<String, dynamic>>[
      grp('rv', <Map<String, dynamic>>[
        elShape('e', x - 6.0, 0, 1.15, 1.15),
        elShape('e', x + 6.0, 0, 1.15, 1.15),
        gfStatic('g', const <Stop>[Stop(0, 0xFFFFFF), Stop(0.5, 0xC4D0DC), Stop(1, 0x5E6B7A)], <double>[x - 7.4, -1.2], <double>[x + 7.4, 1.2]),
      ]),
      grp('ol', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(x, 0, 19.5, 11, 2.8)),
        st('s', 0x0B0E12, 0.9, 1.05, join: 2),
      ]),
      grp('fl', <Map<String, dynamic>>[
        shStatic('r', rrectCenter(x, 0, 19.5, 11, 2.8)),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0xFFFFFF), Stop(0.22, 0xE3EBF2), Stop(0.5, 0xA9B6C4), Stop(0.8, 0x6C7988), Stop(1, 0xC9D5E0)],
          <double>[x - 9.5, -5.5],
          <double>[x + 9.5, 5.5],
        ),
      ]),
    ]));
  }
  return grp('plates', items, tr: tr(p: _turnPos(turn, 10, 245.4), s: _turnScale(turn)));
}

Map<String, dynamic> _blackBaseTopLayer({
  required int ind,
  required int parent,
  required TurnTrack turn,
  required int pips,
  required BaseGeometry g,
  bool plates = false,
  String nm = 'base-top',
}) {
  final Map<String, dynamic> plaque = buildPlaqueGroup(
    metal: kGold,
    pips: pips,
    turn: turn,
    style: PlaqueStyle.medal,
    medalPalette: kMedalGold,
  );
  final List<Map<String, dynamic>> shapes = <Map<String, dynamic>>[
    plaque,
    if (plates) _sidePlatesGroup(turn),
    grp('topHi', <Map<String, dynamic>>[
      elShape('e', 120, g.topY, g.topRx - 1.3, g.topRy - 1.3),
      gsStatic(
        'g',
        const <Stop>[Stop(0, 0xC9D7E6, 0), Stop(0.5, 0xC9D7E6, 0), Stop(0.64, 0xC9D7E6, 0.70), Stop(1, 0xC9D7E6, 0.70)],
        g.topGradS,
        g.topGradE,
        1.1,
      ),
    ]),
    grp('topOutline', <Map<String, dynamic>>[
      elShape('e', 120, g.topY, g.topRx, g.topRy),
      st('s', 0x030405, 0.95, 1.3, cap: 1, join: 1),
    ]),
    grp('objRefl', <Map<String, dynamic>>[
      elShape('e', 120, 232.4, 27, 4.6),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0xBFD4E8, 0.0), Stop(0.5, 0xBFD4E8, 0.10), Stop(1, 0xBFD4E8, 0.0)],
        const <double>[93, 232.4],
        const <double>[147, 232.4],
      ),
    ]),
    grp('topFace', <Map<String, dynamic>>[
      elShape('e', 120, g.topY, g.topRx, g.topRy),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0x4A5462), Stop(0.22, 0x262C35), Stop(0.5, 0x12151A), Stop(0.8, 0x0A0B0E), Stop(1, 0x07080A)],
        g.topGradS,
        g.topGradE,
      ),
    ]),
    grp('rimLight', <Map<String, dynamic>>[
      shStatic('p', cubicPath(const <double>[72.0, 233.2], const <List<double>>[
        <double>[67.2, 234.7, 64.3, 237.5, 62.9, 240.8],
      ])),
      st('s', 0xB8C8DA, 0.55, 1.1, cap: 2, join: 1),
    ]),
    grp('bodyOutline', <Map<String, dynamic>>[
      shStatic('p', g.body),
      st('s', 0x030405, 0.95, 1.3, cap: 1, join: 2),
    ]),
  ];
  return layer(ind: ind, nm: nm, parent: parent, shapes: shapes);
}

Map<String, dynamic> _blackBaseBodyLayer({
  required int ind,
  required int parent,
  required TurnTrack turn,
  required BaseGeometry g,
  String nm = 'base-body',
}) {
  final List<double> times = turn.times;
  final List<double> sinT = turn.sinT;
  final VPath body = g.body, band = g.band;
  final List<Stop> lacquer = <Stop>[
    for (int i = 0; i < _kLacquerStops.length; i++) Stop(_kLacquerStops[i], _kLacquerCols[i]),
  ];
  final List<int> sCols = metalColors(kSilver);
  final List<Stop> bandStops = <Stop>[
    for (int i = 0; i < kMetalStops.length; i++) Stop(kMetalStops[i], sCols[i]),
  ];
  final VPath groove = quadPath(50, 236.4, 120, 247.2, 190, 236.4);
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[
    grp('lacquer', <Map<String, dynamic>>[
      shStatic('p', body),
      gfStatic(
        'g',
        lacquer,
        g.woodGradS,
        g.woodGradE,
        sProp: anim2(times, <double>[for (final double s in sinT) g.woodGradS[0] - 7 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
        eProp: anim2(times, <double>[for (final double s in sinT) g.woodGradE[0] - 7 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
      ),
    ]),
    grp('groove', <Map<String, dynamic>>[
      shStatic('p', groove),
      st('s', 0x020304, 0.6, 1.2, cap: 1, join: 1),
    ]),
    grp('grooveHi', <Map<String, dynamic>>[
      shStatic('p', shifted(groove, 0, 1.25)),
      st('s', 0x8291A4, 0.3, 0.85, cap: 1, join: 1),
    ]),
    grp('falloff', <Map<String, dynamic>>[
      rectShape('r', 120, 247, 146, 34),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0x000000, 0.25), Stop(0.3, 0x000000, 0), Stop(0.7, 0x000000, 0.05), Stop(1, 0x000000, 0.55)],
        const <double>[0, 231],
        const <double>[0, 263],
      ),
    ]),
    grp('bounce', <Map<String, dynamic>>[
      shStatic('p', quadPath(61, 250.5, 78, 256.0, 104, 258.0)),
      st('s', 0xBFD0E2, 0.36, 1.5, cap: 2, join: 1),
    ]),
    grp('band', <Map<String, dynamic>>[
      shStatic('p', band),
      st('s', 0x05070A, 0.9, 0.9, cap: 1, join: 1),
      gfStatic(
        'g',
        bandStops,
        g.bandGradS,
        g.bandGradE,
        sProp: anim2(times, <double>[for (final double s in sinT) g.bandGradS[0] - 5 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
        eProp: anim2(times, <double>[for (final double s in sinT) g.bandGradE[0] - 5 * s], <double>[for (int i = 0; i < times.length; i++) 0]),
      ),
    ]),
  ];
  return layer(ind: ind, nm: nm, parent: parent, masks: <Map<String, dynamic>>[maskItem('a', body)], shapes: items.reversed.toList());
}

/// Extruded side wall made of filled silhouette slices swept between the back
/// and front planes (for solids without see-through holes).
Map<String, dynamic> _filledEdgeLayer({
  required int ind,
  required int parent,
  required TurnTrack turn,
  required VPath silhouetteL,
  required double thick,
  required List<Stop> stops,
  required List<double> gs,
  required List<double> ge,
  String nm = 'edge',
}) {
  const int steps = 6;
  return layer(
    ind: ind,
    nm: nm,
    parent: parent,
    shapes: <Map<String, dynamic>>[
      for (int i = steps; i >= 0; i--)
        grp('e$i', <Map<String, dynamic>>[
          shStatic('p', silhouetteL),
          gfStatic('g', stops, gs, ge),
        ], tr: tr(p: _turnPos(turn, (i / steps - 0.5) * thick), s: _turnScale(turn))),
    ],
  );
}

/// Extruded side wall drawn as a sweep of contour strokes, so openwork holes
/// stay clear of any fill.
Map<String, dynamic> _strokeEdgeLayer({
  required int ind,
  required int parent,
  required TurnTrack turn,
  required VPath silhouetteL,
  required double thick,
  required List<Stop> stops,
  required List<double> gs,
  required List<double> ge,
  required double width,
  String nm = 'edge',
}) {
  const int steps = 8;
  return layer(
    ind: ind,
    nm: nm,
    parent: parent,
    shapes: <Map<String, dynamic>>[
      for (int i = steps; i >= 0; i--)
        grp('e$i', <Map<String, dynamic>>[
          shStatic('p', silhouetteL),
          gsStatic('g', stops, gs, ge, width),
        ], tr: tr(p: _turnPos(turn, (i / steps - 0.5) * thick), s: _turnScale(turn))),
    ],
  );
}

// ---------------------------------------------------------------------------
// Clear acrylic knight
// ---------------------------------------------------------------------------

VPath _knightOuter() {
  final P p = P()
    ..m(99, 236)
    ..c(97, 222, 93, 210, 87, 200)
    ..c(83, 193, 82, 188, 85, 184)
    ..c(77, 183, 69, 178, 65, 172)
    ..c(63, 170, 62, 168, 63, 166)
    ..c(65, 165, 67, 164, 67, 162)
    ..c(65, 160, 60, 158, 56, 153)
    ..c(50, 147, 47, 138, 51, 130)
    ..c(55, 122, 62, 115, 68, 107)
    ..c(74, 99, 81, 92, 87, 82)
    ..c(89, 78, 90, 74, 91, 70)
    ..c(93, 60, 95, 50, 97, 44)
    ..c(98, 42, 99, 41, 100, 42)
    ..c(106, 49, 111, 59, 114, 70)
    ..c(130, 75, 147, 89, 161, 111)
    ..c(177, 135, 189, 166, 191, 198)
    ..c(191, 214, 180, 228, 156, 236)
    ..z();
  return p.build();
}

const List<List<double>> _kKnightSlots = <List<double>>[
  <double>[131, 112, 143, 104],
  <double>[133, 131, 150, 121],
  <double>[135, 150, 156, 137],
  <double>[136, 169, 160, 153],
  <double>[137, 188, 163, 169],
  <double>[137, 206, 162, 185],
  <double>[136, 222, 159, 201],
];

Map<String, dynamic> buildAcrylicKnightImpl(int pips) {
  final TurnTrack turn = TurnTrack.standard;
  final BaseGeometry g = BaseGeometry.turned();
  const double thick = 11.0;

  final VPath outer = _knightOuter();
  final List<VPath> slots = <VPath>[
    for (final List<double> s in _kKnightSlots) _capsule(s[0], s[1], s[2], s[3], 3.0),
  ];
  final VPath outerL = _local(outer);

  // Front face, drawn bottom first then reversed.
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];

  items.add(grp('body', <Map<String, dynamic>>[
    shStatic('p', outerL),
    gfStatic(
      'g',
      const <Stop>[
        Stop(0, 0xFAFDFF, 0.95),
        Stop(0.2, 0xE4F1F9, 0.95),
        Stop(0.42, 0xB2CEE1, 0.94),
        Stop(0.62, 0x7C9EB8, 0.95),
        Stop(0.82, 0x4F708C, 0.96),
        Stop(1, 0x2F4C67, 0.97),
      ],
      const <double>[-52, 30],
      const <double>[50, 236],
    ),
  ]));

  // Internal refraction and reflection shapes.
  items.add(grp('reflDark', <Map<String, dynamic>>[
    shStatic('p', _local((P()
          ..m(148, 236)
          ..c(152, 214, 168, 196, 183, 186)
          ..c(185, 200, 185, 214, 178, 226)
          ..l(168, 236)
          ..z())
        .build())),
    fl('f', 0x14283C, 0.45),
  ]));
  items.add(grp('reflBand', <Map<String, dynamic>>[
    shStatic('p', _local((P()
          ..m(110, 236)
          ..c(112, 200, 126, 166, 146, 138)
          ..c(136, 172, 126, 202, 126, 236)
          ..z())
        .build())),
    fl('f', 0xFFFFFF, 0.22),
  ]));
  items.add(grp('reflFore', <Map<String, dynamic>>[
    shStatic('p', _local((P()
          ..m(72, 114)
          ..c(78, 98, 86, 82, 96, 66)
          ..c(100, 82, 92, 100, 84, 118)
          ..z())
        .build())),
    fl('f', 0xFFFFFF, 0.36),
  ]));
  items.add(grp('reflBack', <Map<String, dynamic>>[
    shStatic('p', _local((P()
          ..m(146, 90)
          ..c(160, 106, 172, 128, 180, 154)
          ..c(166, 130, 152, 110, 140, 96)
          ..z())
        .build())),
    fl('f', 0xFFFFFF, 0.26),
  ]));
  items.add(grp('jawHi', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[72, 173], const <List<double>>[
      <double>[80, 176, 90, 174, 98, 166],
    ]))),
    st('s', 0xFFFFFF, 0.45, 1.6, cap: 2),
  ]));
  items.add(grp('cheekHi', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[66, 160], const <List<double>>[
      <double>[74, 164, 84, 162, 92, 154],
    ]))),
    st('s', 0xFFFFFF, 0.32, 1.4, cap: 2),
  ]));

  // Mane slots.
  for (int i = 0; i < _kKnightSlots.length; i++) {
    final List<double> s = _kKnightSlots[i];
    items.add(grp('slot$i', <Map<String, dynamic>>[
      shStatic('p', _local(slots[i])),
      st('s', 0xF2F9FD, 0.9, 1.5, join: 2),
      gfStatic(
        'g',
        const <Stop>[Stop(0, 0x06080B), Stop(0.6, 0x0B0F15), Stop(0.86, 0x23384D), Stop(1, 0x6F91AC)],
        <double>[s[0] - 120, s[1]],
        <double>[s[2] - 120, s[3]],
      ),
    ]));
  }

  // Inner bevel highlights and refracted edge lines.
  items.add(grp('inDark', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[152, 230], const <List<double>>[
      <double>[164, 218, 172, 204, 178, 188],
    ]))),
    st('s', 0x16283B, 0.5, 2.2, cap: 2),
  ]));
  items.add(grp('bevL', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[103, 228], const <List<double>>[
      <double>[100, 216, 95, 204, 90, 194],
    ]))),
    st('s', 0xFFFFFF, 0.75, 3.0, cap: 2),
  ]));
  items.add(grp('bevFore', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[57, 136], const <List<double>>[
      <double>[61, 125, 67, 115, 75, 103],
      <double>[81, 94, 86, 86, 92, 76],
    ]))),
    st('s', 0xFFFFFF, 0.6, 2.4, cap: 2),
  ]));
  items.add(grp('bevEar', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[95, 64], const <List<double>>[
      <double>[96, 54, 98, 48, 100, 45],
    ]))),
    st('s', 0xFFFFFF, 0.8, 2.2, cap: 2),
  ]));
  items.add(grp('bevCrest', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[126, 80], const <List<double>>[
      <double>[140, 88, 152, 100, 163, 115],
    ]))),
    st('s', 0xFFFFFF, 0.6, 2.0, cap: 2),
  ]));
  items.add(grp('bevBack', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[146, 92], const <List<double>>[
      <double>[162, 108, 176, 132, 183, 160],
    ]))),
    st('s', 0xFFFFFF, 0.55, 2.0, cap: 2),
  ]));

  // Thick cut edge and outer contour.
  items.add(grp('edgeHi', <Map<String, dynamic>>[
    shStatic('p', outerL),
    gsStatic(
      'g',
      const <Stop>[Stop(0, 0xFFFFFF, 1.0), Stop(0.35, 0xF0F8FD, 0.95), Stop(0.68, 0xB6CEDF, 0.9), Stop(1, 0x7C9AB2, 0.9)],
      const <double>[-54, 32],
      const <double>[50, 238],
      3.2,
    ),
  ]));
  items.add(grp('contour', <Map<String, dynamic>>[
    shStatic('p', outerL),
    st('s', 0x0B1219, 0.7, 1.1, join: 2),
  ]));

  final Map<String, dynamic> faceLayer = layer(
    ind: 4,
    nm: 'knight',
    parent: 10,
    shapes: <Map<String, dynamic>>[
      grp('face', items.reversed.toList(), tr: _turnKs(turn, thick / 2)),
    ],
  );

  final Map<String, dynamic> edge = _filledEdgeLayer(
    ind: 5,
    parent: 10,
    turn: turn,
    silhouetteL: outerL,
    thick: thick,
    stops: const <Stop>[Stop(0, 0xF6FBFF), Stop(0.3, 0xD8E9F5), Stop(0.6, 0xA6C2D6), Stop(0.85, 0x6E8EA8), Stop(1, 0x4A6882)],
    gs: const <double>[-56, 30],
    ge: const <double>[48, 238],
  );

  final List<Map<String, dynamic>> glintMasks = <Map<String, dynamic>>[
    maskItem('a', outer),
    for (final VPath s in slots) maskItem('s', s),
  ];

  return lottieDocument(nm: 'acrylic-knight', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 1, metal: kGold, style: CelebrateStyle.medal, medalPalette: kMedalGold),
    buildGlintLayer(ind: 2, nm: 'glint', parent: 10, maskItems: glintMasks),
    faceLayer,
    edge,
    _blackBaseTopLayer(ind: 7, parent: 10, turn: turn, pips: pips, g: g, plates: false),
    _blackBaseBodyLayer(ind: 8, parent: 10, turn: turn, g: g),
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: 10, style: CelebrateStyle.medal),
  ]);
}

// ---------------------------------------------------------------------------
// Openwork chess piece with checkerboard acrylic
// ---------------------------------------------------------------------------

class PieceColors {
  const PieceColors({required this.light, required this.dark, required this.pane, required this.shade, required this.deep});
  final int light, dark, pane, shade, deep;
}

const PieceColors _kBlue = PieceColors(light: 0xFF5B93E6, dark: 0xFF123A82, pane: 0xFF0E2C66, shade: 0xFF071A44, deep: 0xFF030C24);
const PieceColors _kRed = PieceColors(light: 0xFFE25E56, dark: 0xFF7E1622, pane: 0xFF5E101A, shade: 0xFF3C0A11, deep: 0xFF1E0509);

// Outer silhouette of the queen, right side from top centre to bottom right.
const List<List<double>> _kPieceOuterSegs = <List<double>>[
  <double>[123.6, 33.6, 126.4, 36.4, 126.4, 39.8],
  <double>[126.4, 43.2, 124.0, 45.8, 121.4, 46.4],
  <double>[124.8, 50.6, 128.2, 54.8, 131.2, 58.0],
  <double>[134.6, 55.0, 138.4, 51.2, 141.0, 47.6],
  <double>[140.2, 45.6, 140.8, 43.2, 142.6, 42.2],
  <double>[145.0, 41.0, 147.8, 43.2, 147.8, 45.8],
  <double>[147.8, 47.8, 146.8, 49.4, 145.6, 50.8],
  <double>[146.2, 57.2, 147.4, 64.2, 149.4, 70.2],
  <double>[150.6, 74.2, 146.8, 78.8, 139.8, 81.4],
  <double>[134.8, 83.2, 131.6, 87.4, 131.2, 91.6],
  <double>[134.6, 95.4, 143.6, 99.2, 148.8, 104.8],
  <double>[150.6, 111.0, 148.4, 120.0, 143.6, 128.0],
  <double>[141.2, 132.0, 138.6, 135.4, 136.6, 138.8],
  <double>[141.8, 141.2, 143.2, 146.0, 141.8, 150.2],
  <double>[141.0, 153.0, 138.6, 155.2, 136.0, 157.0],
  <double>[141.4, 160.0, 143.2, 165.0, 141.6, 169.2],
  <double>[140.8, 172.4, 138.6, 174.8, 136.4, 176.8],
  <double>[142.6, 186.0, 153.6, 197.0, 162.6, 205.6],
  <double>[167.0, 209.8, 169.6, 212.6, 171.2, 215.0],
  <double>[177.6, 216.4, 179.4, 223.2, 176.0, 228.2],
  <double>[173.4, 232.0, 167.6, 233.6, 162.4, 234.6],
  <double>[158.0, 235.4, 155.2, 236.4, 154.2, 238.0],
];

// Checkerboard window, inset inside the outer silhouette.
const List<List<double>> _kPieceWindowSegs = <List<double>>[
  <double>[125.0, 97.0, 135.8, 100.0, 141.4, 105.8],
  <double>[143.6, 112.6, 141.6, 121.6, 136.6, 129.4],
  <double>[134.0, 133.2, 131.2, 135.8, 129.4, 139.0],
  <double>[134.6, 141.4, 135.8, 146.0, 134.6, 150.2],
  <double>[133.8, 153.0, 131.4, 155.2, 129.0, 157.0],
  <double>[134.2, 160.0, 135.8, 165.0, 134.4, 169.2],
  <double>[133.6, 172.2, 131.4, 174.6, 129.4, 176.8],
  <double>[135.4, 185.6, 145.6, 196.4, 153.8, 205.0],
  <double>[157.6, 209.2, 160.2, 212.4, 161.4, 215.2],
  <double>[163.2, 219.0, 162.2, 224.0, 157.8, 226.6],
  <double>[154.2, 228.6, 150.4, 229.6, 147.0, 230.0],
];

// Small inner piece silhouette cut through the checkerboard.
const List<List<double>> _kPieceInnerSegs = <List<double>>[
  <double>[121.5, 100.0, 122.6, 101.1, 122.6, 102.4],
  <double>[122.6, 103.7, 121.6, 104.8, 120.6, 105.1],
  <double>[121.9, 107.2, 123.4, 108.9, 125.2, 110.4],
  <double>[127.0, 108.7, 128.6, 106.8, 130.2, 105.2],
  <double>[131.0, 104.6, 131.8, 105.2, 131.6, 106.4],
  <double>[131.0, 109.4, 131.6, 112.8, 132.6, 116.0],
  <double>[133.0, 117.6, 131.6, 119.4, 129.2, 120.8],
  <double>[127.6, 121.8, 126.6, 123.6, 126.6, 125.6],
  <double>[127.6, 127.4, 129.2, 129.2, 129.8, 130.8],
  <double>[130.0, 131.6, 129.8, 132.2, 129.4, 132.4],
];

// Pointed lancet window in the crown.
const List<List<double>> _kPieceCrownSegs = <List<double>>[
  <double>[125.6, 55.4, 130.0, 60.2, 131.4, 65.6],
  <double>[131.9, 68.4, 132.0, 71.4, 131.8, 74.0],
];

Map<String, dynamic> buildAcrylicPiece(String tier, PieceColors c, int pips) {
  final TurnTrack turn = TurnTrack.standard;
  final BaseGeometry g = BaseGeometry.turned();
  const double thick = 11.0;

  final VPath outer = _symClosed(33.4, _kPieceOuterSegs, 154.2, 236.0);
  final VPath window = _symClosed(96.8, _kPieceWindowSegs, 147.0, 230.0);
  final VPath inner = _symClosed(99.8, _kPieceInnerSegs, 129.4, 132.4);
  final VPath crown = _symClosed(52.5, _kPieceCrownSegs, 131.8, 74.0);
  final VPath scrollR = ovalPath(169.4, 220.2, 3.8, 3.8);
  final VPath scrollL = ovalPath(70.6, 220.2, 3.8, 3.8);
  final VPath spine = rrectPath(116.8, 132.0, 123.2, 229.2, 2.8);

  final VPath outerL = _local(outer);
  final VPath windowL = _local(window);
  final VPath innerL = _local(inner);
  final VPath crownL = _local(crown);
  final VPath scrollRL = _local(scrollR);
  final VPath scrollLL = _local(scrollL);
  final VPath spineL = _local(spine);

  final List<VPath> holes = <VPath>[crown, inner, scrollR, scrollL];
  final List<Map<String, dynamic>> holesL = <Map<String, dynamic>>[
    maskItem('s', crownL),
    maskItem('s', innerL),
    maskItem('s', scrollRL),
    maskItem('s', scrollLL),
  ];

  // ---- metal frame fill (masked to the frame band) ----
  final Map<String, dynamic> frameFill = layer(
    ind: 3,
    nm: 'frame-fill',
    parent: 10,
    ks: _turnKs(turn, thick / 2),
    masks: <Map<String, dynamic>>[maskItem('a', outerL), maskItem('s', windowL), ...holesL],
    shapes: <Map<String, dynamic>>[
      grp('bevL', <Map<String, dynamic>>[
        shStatic('p', _local(cubicPath(const <double>[93, 230], const <List<double>>[
          <double>[88, 205, 98, 160, 105, 110],
          <double>[107, 100, 111, 92, 116, 88],
        ]))),
        st('s', 0xFFFFFF, 0.6, 2.0, cap: 2),
      ]),
      grp('bevR', <Map<String, dynamic>>[
        shStatic('p', _local(cubicPath(const <double>[142, 228], const <List<double>>[
          <double>[146, 212, 150, 198, 146, 172],
        ]))),
        st('s', 0xFFFFFF, 0.32, 1.5, cap: 2),
      ]),
      grp('bevTop', <Map<String, dynamic>>[
        shStatic('p', _local(cubicPath(const <double>[106, 86], const <List<double>>[
          <double>[112, 78, 122, 70, 131, 58],
          <double>[134, 54, 138, 50, 142, 47.5],
        ]))),
        st('s', 0xFFFFFF, 0.65, 1.6, cap: 2),
      ]),
      grp('bevKnob', <Map<String, dynamic>>[
        shStatic('p', _local(arcPath(96.0, 45.2, 2.7, 2.7, math.pi * 1.05, math.pi * 0.55))),
        shStatic('p', _local(arcPath(120.0, 39.8, 4.7, 4.7, math.pi * 1.02, math.pi * 0.55))),
        shStatic('p', _local(arcPath(144.0, 45.2, 2.7, 2.7, math.pi * 1.05, math.pi * 0.55))),
        st('s', 0xFFFFFF, 0.85, 1.4, cap: 2),
      ]),
      grp('bevFoot', <Map<String, dynamic>>[
        shStatic('p', _local(cubicPath(const <double>[62, 222], const <List<double>>[
          <double>[64, 214, 70, 210, 78, 206],
        ]))),
        shStatic('p', _local(cubicPath(const <double>[162, 206], const <List<double>>[
          <double>[170, 210, 176, 214, 178, 222],
        ]))),
        st('s', 0xFFFFFF, 0.55, 1.6, cap: 2),
      ]),
      grp('inSh', <Map<String, dynamic>>[
        shStatic('p', windowL),
        shStatic('p', innerL),
        shStatic('p', crownL),
        st('s', 0x0A1018, 0.34, 10.0, join: 2),
      ]),
      grp('sheen', <Map<String, dynamic>>[
        shStatic('p', outerL),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0xFFFFFF, 0.42), Stop(0.3, 0xFFFFFF, 0.12), Stop(0.52, 0xFFFFFF, 0.0), Stop(0.75, 0x0A1018, 0.0), Stop(1, 0x0A1018, 0.38)],
          const <double>[-54, 32],
          const <double>[52, 240],
        ),
      ]),
      grp('fill', <Map<String, dynamic>>[
        shStatic('p', outerL),
        gfStatic(
          'g',
          const <Stop>[
            Stop(0, 0xFFFFFF),
            Stop(0.14, 0xE6EDF3),
            Stop(0.38, 0xB2BECB),
            Stop(0.58, 0x7A8897),
            Stop(0.76, 0x9EAAB9),
            Stop(0.9, 0xE2EAF1),
            Stop(1, 0x677584),
          ],
          const <double>[-54, 32],
          const <double>[52, 240],
        ),
      ]),
    ],
  );

  // ---- frame details: contours, hole rims, spine, rivets (unmasked) ----
  final List<Map<String, dynamic>> det = <Map<String, dynamic>>[];
  det.add(grp('spineHi', <Map<String, dynamic>>[
    shStatic('l', linePath(118.6 - 120, 136.5, 118.6 - 120, 225.0)),
    st('s', 0xFFFFFF, 0.7, 1.1, cap: 2),
  ]));
  det.add(grp('spineOl', <Map<String, dynamic>>[
    shStatic('p', spineL),
    st('s', 0x121820, 0.85, 1.25, join: 2),
  ]));
  det.add(grp('spine', <Map<String, dynamic>>[
    shStatic('p', spineL),
    gfStatic(
      'g',
      const <Stop>[Stop(0, 0xFFFFFF), Stop(0.3, 0xE0E9F1), Stop(0.62, 0xA8B6C4), Stop(0.86, 0x7B8997), Stop(1, 0xBDCAD6)],
      const <double>[-3.2, 0],
      const <double>[3.2, 0],
    ),
  ]));
  for (final int side in const <int>[-1, 1]) {
    final double x = side * 23.8;
    det.add(grp('riv$side', <Map<String, dynamic>>[
      elShape('e', x, 103.4, 1.6, 1.6),
      st('s', 0x121820, 0.8, 0.8, cap: 1, join: 1),
      gfStatic('g', const <Stop>[Stop(0, 0xFFFFFF), Stop(0.55, 0xC7D3DF), Stop(1, 0x6E7C8B)], <double>[x - 1.1, 102.3], <double>[x + 1.1, 104.5], radial: true),
    ]));
  }
  det.add(grp('orbHi', <Map<String, dynamic>>[
    elShape('e', -1.8, 38.2, 1.6, 1.6),
    fl('f', 0xFFFFFF, 0.9),
  ]));
  for (final VPath s in <VPath>[scrollL, scrollR]) {
    det.add(grp('hOl', <Map<String, dynamic>>[
      shStatic('p', _local(s)),
      st('s', 0x121820, 0.85, 1.35, join: 2),
    ]));
    det.add(grp('hHi', <Map<String, dynamic>>[
      shStatic('p', _local(shifted(s, 0.6, 0.7))),
      st('s', 0xFFFFFF, 0.45, 0.9, join: 2),
    ]));
  }
  det.add(grp('crownOl', <Map<String, dynamic>>[
    shStatic('p', crownL),
    st('s', 0x121820, 0.85, 1.4, join: 2),
  ]));
  det.add(grp('crownHi', <Map<String, dynamic>>[
    shStatic('p', shifted(crownL, 0.7, 0.8)),
    st('s', 0xFFFFFF, 0.45, 1.0, join: 2),
  ]));
  det.add(grp('bandHi', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[103.5, 77.6], const <List<double>>[
      <double>[112, 79.8, 128, 79.8, 136.5, 77.6],
    ]))),
    st('s', 0xFFFFFF, 0.55, 0.9, cap: 2),
  ]));
  det.add(grp('bandOl', <Map<String, dynamic>>[
    shStatic('p', _local(cubicPath(const <double>[103.5, 76.5], const <List<double>>[
      <double>[112, 78.7, 128, 78.7, 136.5, 76.5],
    ]))),
    st('s', 0x2A3440, 0.5, 1.2, cap: 2),
  ]));
  det.add(grp('innerOl', <Map<String, dynamic>>[
    shStatic('p', innerL),
    st('s', 0x121820, 0.85, 1.4, join: 2),
  ]));
  det.add(grp('innerHi', <Map<String, dynamic>>[
    shStatic('p', innerL),
    gsStatic(
      'g',
      const <Stop>[Stop(0, 0xFFFFFF, 0.95), Stop(0.5, 0xE6EEF5, 0.75), Stop(1, 0x93A1B0, 0.6)],
      const <double>[-18, 96],
      const <double>[22, 136],
      2.4,
    ),
  ]));
  det.add(grp('winHi', <Map<String, dynamic>>[
    shStatic('p', shifted(windowL, 0.6, 0.8)),
    st('s', 0xFFFFFF, 0.35, 0.9, join: 2),
  ]));
  det.add(grp('winOl', <Map<String, dynamic>>[
    shStatic('p', windowL),
    st('s', 0x10161E, 0.8, 1.35, join: 2),
  ]));
  det.add(grp('outerHi', <Map<String, dynamic>>[
    shStatic('p', outerL),
    gsStatic(
      'g',
      const <Stop>[Stop(0, 0xFFFFFF, 0.95), Stop(0.35, 0xF2F7FB, 0.85), Stop(0.65, 0xB9C6D3, 0.55), Stop(1, 0x7F8D9C, 0.65)],
      const <double>[-54, 32],
      const <double>[52, 240],
      1.6,
    ),
  ]));
  det.add(grp('outerOl', <Map<String, dynamic>>[
    shStatic('p', outerL),
    st('s', 0x10161E, 0.85, 1.4, join: 2),
  ]));

  final Map<String, dynamic> frameDetails = layer(
    ind: 4,
    nm: 'frame-details',
    parent: 10,
    ks: _turnKs(turn, thick / 2),
    shapes: det.reversed.toList(),
  );

  // ---- checkerboard acrylic layer (masked to window minus inner piece) ----
  final List<Map<String, dynamic>> board = <Map<String, dynamic>>[];
  board.add(grp('pane', <Map<String, dynamic>>[
    shStatic('p', windowL),
    fl('f', c.pane, 0.94),
  ]));
  final List<Map<String, dynamic>> sqD = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> sqL = <Map<String, dynamic>>[];
  for (int k = -5; k <= 4; k++) {
    for (int r = 0; r <= 11; r++) {
      final double cx = 11.0 * k + 5.5;
      final double cy = 99.0 + 11.0 * r + 5.5;
      final Map<String, dynamic> sq = rectShape('r', cx, cy, 11.06, 11.06);
      if ((k + r + 5) % 2 == 0) {
        sqL.add(sq);
      } else {
        sqD.add(sq);
      }
    }
  }
  board.add(grp('sqD', <Map<String, dynamic>>[...sqD, fl('f', c.dark, 0.94)]));
  board.add(grp('sqL', <Map<String, dynamic>>[...sqL, fl('f', c.light, 0.94)]));
  board.add(grp('rimW', <Map<String, dynamic>>[
    shStatic('p', windowL),
    st('s', c.shade, 0.55, 6.0, join: 2),
  ]));
  board.add(grp('rimP', <Map<String, dynamic>>[
    shStatic('p', innerL),
    st('s', c.deep, 0.5, 4.0, join: 2),
  ]));
  board.add(grp('sheen', <Map<String, dynamic>>[
    shStatic('p', windowL),
    gfStatic(
      'g',
      const <Stop>[Stop(0, 0xFFFFFF, 0.38), Stop(0.24, 0xFFFFFF, 0.14), Stop(0.5, 0xFFFFFF, 0.0), Stop(0.72, 0x000000, 0.0), Stop(1, 0x000000, 0.42)],
      const <double>[-36, 98],
      const <double>[40, 234],
    ),
  ]));
  board.add(grp('streakA', <Map<String, dynamic>>[
    shStatic('p', _local(poly(const <List<double>>[
      <double>[86, 198],
      <double>[94, 198],
      <double>[118, 128],
      <double>[110, 128],
    ]))),
    fl('f', 0xFFFFFF, 0.17),
  ]));
  board.add(grp('streakB', <Map<String, dynamic>>[
    shStatic('p', _local(poly(const <List<double>>[
      <double>[102, 198],
      <double>[106, 198],
      <double>[130, 128],
      <double>[126, 128],
    ]))),
    fl('f', 0xFFFFFF, 0.10),
  ]));

  final Map<String, dynamic> boardLayer = layer(
    ind: 5,
    nm: 'acrylic-fill',
    parent: 10,
    ks: _turnKs(turn, thick / 2),
    masks: <Map<String, dynamic>>[maskItem('a', windowL), maskItem('s', innerL)],
    shapes: board.reversed.toList(),
  );

  // ---- extruded edge ----
  final Map<String, dynamic> edge = _strokeEdgeLayer(
    ind: 6,
    parent: 10,
    turn: turn,
    silhouetteL: outerL,
    thick: thick,
    stops: const <Stop>[Stop(0, 0xFFFFFF), Stop(0.25, 0xD7E1EB), Stop(0.5, 0x9BA8B6), Stop(0.72, 0xC9D5E0), Stop(1, 0x5E6A78)],
    gs: const <double>[-54, 34],
    ge: const <double>[48, 240],
    width: 1.7,
  );

  final List<Map<String, dynamic>> glintMasks = <Map<String, dynamic>>[
    maskItem('a', outer),
    for (final VPath h in holes) maskItem('s', h),
  ];

  return lottieDocument(nm: 'acrylic-piece-$tier', layers: <Map<String, dynamic>>[
    buildFlecksLayer(ind: 1, metal: kGold, style: CelebrateStyle.medal, medalPalette: kMedalGold),
    buildGlintLayer(ind: 2, nm: 'glint', parent: 10, maskItems: glintMasks),
    frameFill,
    frameDetails,
    boardLayer,
    edge,
    _blackBaseTopLayer(ind: 7, parent: 10, turn: turn, pips: pips, g: g, plates: true),
    _blackBaseBodyLayer(ind: 8, parent: 10, turn: turn, g: g),
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    buildLiftLayer(ind: 10, style: CelebrateStyle.medal),
  ]);
}

Map<String, dynamic> buildAcrylicKnight(int pips) => buildAcrylicKnightImpl(pips);
