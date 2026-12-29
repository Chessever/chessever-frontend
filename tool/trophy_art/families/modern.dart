import 'dart:math' as math;

import '../art.dart';
import '../core/celebrate.dart';
import '../core/glint.dart';
import '../core/lottie.dart';
import '../core/palette.dart';
import '../core/path.dart';
import '../core/turn.dart';

// ---------------------------------------------------------------------------
// Awards with their own character: a silver crown on a blue cushion, a turned
// wooden king with a medallion, and a pierced ceramic tower.
//
// Round bodies keep their outline when they turn, so light and everything on
// their surface travels around them instead.
// ---------------------------------------------------------------------------

final List<TrophyArt> arts = <TrophyArt>[
  TrophyArt(key: 'crown-cushion-1', build: _buildCrown),
  TrophyArt(key: 'wood-king-1', build: () => _buildWoodKing(kGold, 1)),
  TrophyArt(key: 'wood-king-2', build: () => _buildWoodKing(kSilver, 2)),
  TrophyArt(key: 'wood-king-3', build: () => _buildWoodKing(kBronze, 3)),
  TrophyArt(key: 'ceramic-tower-1', build: () => _buildTower(kGold, 1, 1)),
  TrophyArt(key: 'ceramic-tower-2', build: () => _buildTower(kSilver, 2, 0.91)),
  TrophyArt(key: 'ceramic-tower-3', build: () => _buildTower(kBronze, 3, 0.83)),
  TrophyArt(key: 'clear-pane-1', build: () => _buildClearPane(kGold, 1, 1)),
  TrophyArt(key: 'clear-pane-2', build: () => _buildClearPane(kSilver, 2, 0.9)),
  TrophyArt(key: 'clear-pane-3', build: () => _buildClearPane(kBronze, 3, 0.81)),
];

const double _cx = 120;
final TurnTrack _turn = TurnTrack.standard;
final List<double> _t = _turn.times;
int get _n => _t.length;

typedef _J = Map<String, dynamic>;

/// Eight tones from the left edge to the right edge of a round body.
class _Mat {
  const _Mat(this.cols, this.ink);
  final List<int> cols;
  final int ink;
}

const List<double> _matPos = <double>[0, 0.10, 0.27, 0.38, 0.55, 0.76, 0.91, 1];
const _Mat _silver = _Mat(<int>[0xFF4A535D, 0xFFA9B3BD, 0xFFE9EEF2, 0xFFFFFFFF, 0xFFC3CBD3, 0xFF69737E, 0xFFBFC9D2, 0xFF4B545E], 0xFF20252B);
const _Mat _maple = _Mat(<int>[0xFF7B5227, 0xFFC79A60, 0xFFEBCB97, 0xFFFBE9C8, 0xFFDDB57C, 0xFFA9773F, 0xFFCDA068, 0xFF704A22], 0xFF38210D);
const _Mat _velvet = _Mat(<int>[0xFF0A1C6B, 0xFF1B3FC4, 0xFF3F6BF2, 0xFF6E93FF, 0xFF2A52DC, 0xFF12309F, 0xFF274CCB, 0xFF08185C], 0xFF050D33);
const _Mat _ebony = _Mat(<int>[0xFF0B0A0C, 0xFF2A262B, 0xFF5B555E, 0xFF77717A, 0xFF2F2B31, 0xFF121014, 0xFF37323A, 0xFF0A090B], 0xFF030304);
const _Mat _glaze = _Mat(<int>[0xFF8E8472, 0xFFD5CBB8, 0xFFF6F1E6, 0xFFFFFFFF, 0xFFEBE3D3, 0xFFB5AA96, 0xFFDDD4C3, 0xFF857B69], 0xFF3A3328);

/// A closed outline mirrored about the middle. [segs] runs down the right side
/// in half widths: `[h, y]` for a line, six numbers for a curve. [top] and
/// [bot] are how far the ends bow, as seen from slightly above.
VPath _sym(double h0, double y0, List<List<double>> segs, {double top = 0, double bot = 0}) {
  final P p = P()..m(_cx + h0, y0);
  for (final List<double> s in segs) {
    if (s.length == 2) {
      p.l(_cx + s[0], s[1]);
    } else {
      p.c(_cx + s[0], s[1], _cx + s[2], s[3], _cx + s[4], s[5]);
    }
  }
  List<double> end(int i) => i < 0 ? <double>[h0, y0] : segs[i].sublist(segs[i].length - 2);
  final List<double> last = end(segs.length - 1);
  p.q(_cx, last[1] + bot * 2, _cx - last[0], last[1]);
  for (int i = segs.length - 1; i >= 0; i--) {
    final List<double> s = segs[i], e = end(i - 1);
    if (s.length == 2) {
      p.l(_cx - e[0], e[1]);
    } else {
      p.c(_cx - s[2], s[3], _cx - s[0], s[1], _cx - e[0], e[1]);
    }
  }
  if (h0 > 0) p.q(_cx, y0 - top * 2, _cx + h0, y0);
  p.z();
  return p.build();
}

/// A round body in one material.
_J _round(String nm, VPath p, _Mat m, double half, {double ink = 1.3, double shift = 0.055}) => grp(nm, <_J>[
      shStatic('p', p),
      st('s', m.ink, 0.94, ink, join: 2),
      gfAnim(
        'g',
        _t,
        <List<Stop>>[for (final double s in _turn.sinT) shiftedStops(_matPos, m.cols, shift * s)],
        <double>[_cx - half, 0],
        <double>[_cx + half, 0],
      ),
    ]);

/// Shade that falls from [y0] to [y1] over a body.
_J _fall(String nm, VPath p, int color, double a0, double a1, double y0, double y1) => grp(nm, <_J>[
      shStatic('p', p),
      gfStatic('g', <Stop>[Stop(0, color, a0), Stop(1, color, a1)], <double>[_cx, y0], <double>[_cx, y1]),
    ]);

_J _line(String nm, VPath p, int color, double alpha, double w) => grp(nm, <_J>[shStatic('p', p), st('s', color, alpha, w)]);

/// Something fixed to a round body at angle [phi], drawn around (0, 0). It
/// narrows towards the edge and is gone behind it. With [back] it shows only
/// while it is on the far side.
_J _onRound(String nm, List<_J> items, double phi, double r, double y, double dip, {bool back = false}) {
  final List<double> x = <double>[], yy = <double>[], sx = <double>[];
  for (int i = 0; i < _n; i++) {
    final double a = phi + _turn.t[i] * kMaxTurn;
    final double c = math.cos(a) * (back ? -1 : 1);
    x.add(_cx + r * math.sin(a));
    yy.add(y + dip * math.cos(a));
    sx.add(100 * math.max(0, c));
  }
  return grp(nm, items, tr: tr(p: anim2(_t, x, yy), s: anim2(_t, sx, <double>[for (int i = 0; i < _n; i++) 100])));
}

/// A line in space, given as `[r, y]` points of cubic pieces on the half plane
/// at angle [phi].
VPath _meridian(List<double> start, List<List<double>> cubics, double phi, double dip, int i) {
  final double a = phi + _turn.t[i] * kMaxTurn;
  double x(double r) => _cx + r * math.sin(a);
  double y(double r, double v) => v + dip * r * math.cos(a);
  final P p = P()..m(x(start[0]), y(start[0], start[1]));
  for (final List<double> c in cubics) {
    p.c(x(c[0]), y(c[0], c[1]), x(c[2]), y(c[2], c[3]), x(c[4]), y(c[4], c[5]));
  }
  return p.build();
}

_J _pip(double x, double y, double r, Metal m) => grp('pip', <_J>[
      grp('h', <_J>[elShape('e', x - r * 0.3, y - r * 0.35, r * 0.28, r * 0.28), fl('f', m.spec, 0.95)]),
      grp('b', <_J>[
        elShape('e', x, y, r, r),
        st('s', m.deep, 0.95, 1.0),
        gfStatic('g', <Stop>[Stop(0, m.spec), Stop(0.4, m.light), Stop(0.75, m.mid), Stop(1, m.shadow)], <double>[x - r * 0.4, y - r * 0.45], <double>[x + r, y + r], radial: true),
      ]),
    ]);

List<_J> _pips(int count, double y, double r, double gap, Metal m) => <_J>[for (int i = 0; i < count; i++) _pip((i - (count - 1) / 2) * gap, y, r, m)];

/// A cross and its stem, flat like a cut king's cross, around (0, 0) with its
/// foot at y = 0.
VPath _cross(double h, double w, double arm) {
  final double a = arm / 2, top = -h, mid = -h * 0.6;
  return (P()
        ..m(-a * 1.15, 0)
        ..q(-a * 0.7, mid * 0.4, -a * 0.95, mid + a)
        ..l(-w / 2, mid + a * 1.25)
        ..l(-w / 2, mid - a * 1.25)
        ..l(-a * 0.95, mid - a)
        ..l(-a * 1.3, top)
        ..l(a * 1.3, top)
        ..l(a * 0.95, mid - a)
        ..l(w / 2, mid - a * 1.25)
        ..l(w / 2, mid + a * 1.25)
        ..l(a * 0.95, mid + a)
        ..q(a * 0.7, mid * 0.4, a * 1.15, 0)
        ..z())
      .build();
}

List<_J> _crossItems(double h, double w, double arm, _Mat m) => <_J>[
      grp('hi', <_J>[shStatic('l', linePath(-arm * 0.28, -h * 0.94, -arm * 0.28, -h * 0.1)), st('s', m.cols[3], 0.85, 1.1)]),
      grp('c', <_J>[
        shStatic('p', _cross(h, w, arm)),
        st('s', m.ink, 0.94, 1.2, join: 2),
        gfStatic('g', <Stop>[Stop(0, m.cols[3]), Stop(0.35, m.cols[2]), Stop(0.7, m.cols[4]), Stop(1, m.cols[5])], <double>[-w / 2, -h], <double>[w / 2, 0]),
      ]),
    ];

/// The flat cross standing on the axis: it narrows with the turn and shows its
/// cut edge.
_J _standingCross(double y, double h, double w, double arm, _Mat m) {
  _J at(String nm, List<_J> items, double z) => grp(nm, items,
      tr: tr(
        p: anim2(_t, <double>[for (final double s in _turn.sinT) _cx + z * s], <double>[for (int i = 0; i < _n; i++) y]),
        s: anim2(_t, <double>[for (final double c in _turn.cosT) 100 * c], <double>[for (int i = 0; i < _n; i++) 100]),
      ));
  return grp('cross', <_J>[
    at('front', _crossItems(h, w, arm, m), 1.8),
    at('edge', <_J>[
      grp('e', <_J>[shStatic('p', _cross(h, w, arm)), st('s', m.ink, 0.94, 1.2, join: 2), fl('f', m.cols[5], 1)]),
    ], -1.8),
  ]);
}

// ---------------------------------------------------------------------------
// Rectangular base, really turned
// ---------------------------------------------------------------------------

const double _tilt = 0.17;

List<double> _proj(double x, double y, double z, int i) {
  final double s = _turn.sinT[i], c = _turn.cosT[i];
  return <double>[_cx + x * c + z * s, y + _tilt * (z * c - x * s)];
}

_J _face(String nm, List<List<double>> pts, List<Stop> stops, List<double> a, List<double> b, int ink) => grp(nm, <_J>[
      shAnim('p', _t, <VPath>[for (int i = 0; i < _n; i++) poly(<List<double>>[for (final List<double> q in pts) _proj(q[0], q[1], q[2], i)])]),
      st('s', ink, 0.95, 1.3, join: 2),
      gfStatic('g', stops, a, b),
    ]);

/// Top first. The foot is a little wider than the top.
List<_J> _boxBase({required double top, required double bottom, required double hw, required double hd, required double flare}) {
  const int ink = 0xFF120904;
  final double w = hw + flare, d = hd + flare;
  _J edge(String nm, List<double> p, List<double> q, double alpha, double width) => grp(nm, <_J>[
        shAnim('p', _t, <VPath>[
          for (int i = 0; i < _n; i++)
            linePath(_proj(p[0], p[1], p[2], i)[0], _proj(p[0], p[1], p[2], i)[1], _proj(q[0], q[1], q[2], i)[0], _proj(q[0], q[1], q[2], i)[1]),
        ]),
        st('s', 0xFFE0A873, alpha, width),
      ]);
  return <_J>[
    edge('hiF', <double>[-hw + 1, top + 0.8, hd], <double>[hw - 1, top + 0.8, hd], 0.8, 1.2),
    for (int g = 0; g < 3; g++)
      grp('grain$g', <_J>[
        shAnim('p', _t, <VPath>[
          for (int i = 0; i < _n; i++)
            (() {
              final double y = top + (bottom - top) * (0.3 + g * 0.24);
              final List<double> a = _proj(-hw, y, hd + 1, i), b = _proj(hw, y + (g == 1 ? 1.6 : -1.2), hd + 1, i);
              return quadPath(a[0], a[1], (a[0] + b[0]) / 2, (a[1] + b[1]) / 2 + (g == 1 ? -2.6 : 2.2), b[0], b[1]);
            })(),
        ]),
        st('s', 0xFF1C0D06, 0.42, 0.9),
      ]),
    _face('front', <List<double>>[<double>[-hw, top, hd], <double>[hw, top, hd], <double>[w, bottom, d], <double>[-w, bottom, d]],
        const <Stop>[Stop(0, 0xFF8A5030), Stop(0.3, 0xFF6E3C22), Stop(0.7, 0xFF4A2615), Stop(1, 0xFF2C150B)], <double>[_cx - hw, top], <double>[_cx + hw, bottom], ink),
    _face('left', <List<double>>[<double>[-hw, top, -hd], <double>[-hw, top, hd], <double>[-w, bottom, d], <double>[-w, bottom, -d]],
        const <Stop>[Stop(0, 0xFF9A5C38), Stop(1, 0xFF4B2716)], <double>[_cx - hw, top], <double>[_cx - hw, bottom], ink),
    _face('right', <List<double>>[<double>[hw, top, hd], <double>[hw, top, -hd], <double>[w, bottom, -d], <double>[w, bottom, d]],
        const <Stop>[Stop(0, 0xFF4F2A18), Stop(1, 0xFF1D0E07)], <double>[_cx + hw, top], <double>[_cx + hw, bottom], ink),
    _face('topF', <List<double>>[<double>[-hw, top, -hd], <double>[hw, top, -hd], <double>[hw, top, hd], <double>[-hw, top, hd]],
        const <Stop>[Stop(0, 0xFFC98C5B), Stop(0.45, 0xFF97603A), Stop(1, 0xFF5B331D)], <double>[_cx - hw, top - 6], <double>[_cx + hw, top + 6], ink),
  ];
}

_J _doc(String nm, Metal metal, List<_J> body, List<VPath> masks, {double size = 1}) {
  const int lift = 10, sized = 11;
  return lottieDocument(nm: nm, layers: <_J>[
    buildFlecksLayer(ind: 0, metal: metal, style: CelebrateStyle.medal, parent: lift),
    buildGlintLayer(ind: 1, nm: 'glint', parent: sized, masks: masks),
    layer(ind: 2, nm: 'award', parent: sized, shapes: body),
    buildShadowLayer(ind: 9, style: CelebrateStyle.medal),
    layer(ind: sized, nm: 'size', ty: 3, parent: lift, ks: tr(p: st2(_cx, 262), a: st2(_cx, 262), s: st2(size * 100, size * 100))),
    buildLiftLayer(ind: lift, style: CelebrateStyle.medal),
  ]);
}

// ---------------------------------------------------------------------------
// Silver crown on a blue cushion, on a drum ringed with silver plates
// ---------------------------------------------------------------------------

_J _buildCrown() {
  const double deg = math.pi / 180;
  // Drum.
  final VPath drum = _sym(82, 223, <List<double>>[<double>[84, 251]], top: 0, bot: 9);
  final VPath drumLip = _sym(80, 217, <List<double>>[<double>[84, 218, 86, 220, 85, 224]], top: 0, bot: 9);
  final VPath drumFoot = _sym(85, 248, <List<double>>[<double>[88, 249, 88, 254, 84, 254]], bot: 9);
  // Cushion.
  final VPath cushion = _sym(52, 178, <List<double>>[
    <double>[72, 178, 82, 190, 80, 203],
    <double>[79, 211, 76, 216, 74, 219],
  ], top: 6, bot: 9);
  // Circlet.
  const double r = 50, dip = 0.19;
  final VPath band = _sym(r, 157, <List<double>>[<double>[r + 1.5, 177]], top: -9.5, bot: 9.5);
  final VPath bandLow = _sym(r + 2, 173, <List<double>>[<double>[r + 4, 174, r + 4, 178, r + 1, 179]], top: -9.5, bot: 9.5);

  final List<_J> plates = <_J>[
    for (int k = -5; k <= 5; k++)
      _onRound('pl$k', <_J>[
        if (k == 0) ..._pips(1, 0, 4.0, 0, kGold),
        grp('hi', <_J>[shStatic('l', linePath(-12.5, -7.6, 12.5, -7.6)), st('s', 0xFFFFFFFF, 0.75, 1)]),
        grp('p', <_J>[
          shStatic('r', rrectCenter(0, 0, 30.5, 18.5, 1.8)),
          st('s', 0xFF1B1E23, 0.95, 1.1, join: 2),
          gfStatic('g', k.isEven
              ? const <Stop>[Stop(0, 0xFFF3F5F6), Stop(0.4, 0xFFC4CBD1), Stop(0.75, 0xFF8D969F), Stop(1, 0xFFBBC3CA)]
              : const <Stop>[Stop(0, 0xFFE9E4D6), Stop(0.4, 0xFFBDB59F), Stop(0.75, 0xFF877F6C), Stop(1, 0xFFB5AE9B)], const <double>[-15, -9], const <double>[15, 9]),
        ]),
      ], k * 23 * deg, 83, 237, 9),
  ];

  final List<_J> folds = <_J>[
    for (int k = -4; k <= 4; k++)
      grp('fd$k', <_J>[
        shAnim('p', _t, <VPath>[
          for (int i = 0; i < _n; i++)
            _meridian(<double>[54, 181], <List<double>>[<double>[73, 183, 81, 192, 79, 206], <double>[78.5, 211, 77, 215, 75, 219]], (k * 26 + 13) * deg, 0.12, i),
        ]),
        st('s', 0xFF0A1E7A, 0.55, 1.7),
        st('s2', 0xFF6D92FF, 0.18, 4.5),
      ]),
  ];

  // Ornaments standing on the circlet.
  List<_J> leaf(bool far) => <_J>[
        if (!far) grp('dot', <_J>[elShape('e', 0, -9, 2.2, 2.2), st('s', 0xFF20252B, 0.8, 0.8), fl('f', 0xFFFFFFFF, 1)]),
        grp('l', <_J>[
          shStatic('p', (P()
                ..m(-4, 2)
                ..c(-4, -3, -10, -3, -10, -9)
                ..c(-10, -13, -5, -13, -4, -10)
                ..c(-5, -15, -3, -18, 0, -21)
                ..c(3, -18, 5, -15, 4, -10)
                ..c(5, -13, 10, -13, 10, -9)
                ..c(10, -3, 4, -3, 4, 2)
                ..z())
              .build()),
          st('s', 0xFF20252B, 0.94, 1.15, join: 2),
          gfStatic('g', far
              ? const <Stop>[Stop(0, 0xFF9AA4AE), Stop(1, 0xFF4F5963)]
              : const <Stop>[Stop(0, 0xFFFFFFFF), Stop(0.45, 0xFFD3DAE0), Stop(1, 0xFF7B8691)], const <double>[-8, -20], const <double>[8, 2]),
        ]),
      ];
  final List<_J> near = <_J>[for (int k = -3; k <= 3; k++) _onRound('lf$k', leaf(false), k * 45 * deg, r, 156, 9.5)];
  final List<_J> farLeaves = <_J>[for (int k = 1; k <= 7; k++) _onRound('lb$k', leaf(true), k * 45 * deg, r - 1, 156, 9.5, back: true)];
  final List<_J> gems = <_J>[
    for (int k = -5; k <= 5; k++)
      _onRound('gm$k', <_J>[
        grp('h', <_J>[elShape('e', -1.2, -1.4, 1.2, 1.2), fl('f', 0xFFFFFFFF, 0.95)]),
        grp('g', <_J>[
          k.isEven ? elShape('e', 0, 0, 4.4, 4.4) : shStatic('d', poly(const <List<double>>[<double>[0, -5.4], <double>[4.4, 0], <double>[0, 5.4], <double>[-4.4, 0]])),
          st('s', 0xFF252B32, 0.9, 1, join: 2),
          gfStatic('g', const <Stop>[Stop(0, 0xFFFFFFFF), Stop(0.5, 0xFFC5CDD5), Stop(1, 0xFF6A7580)], const <double>[-3, -4], const <double>[4, 4]),
        ]),
      ], k * 22.5 * deg, r + 0.8, 166.5, 9.5),
  ];

  // Two crossing hoops, as four half hoops.
  _J hoop(String nm, double phi, bool far) => grp(nm, <_J>[
        shAnim('p', _t, <VPath>[
          for (int i = 0; i < _n; i++)
            _meridian(const <double>[49, 150], const <List<double>>[<double>[64, 118, 50, 82, 26, 80], <double>[14, 79, 5, 84, 0, 92]], phi, dip, i),
        ]),
        if (!far) st('b', 0xFFFFFFFF, 0.9, 1.5),
        st('c', far ? 0xFF8C96A0 : 0xFFC9D1D8, 1, far ? 4.4 : 5.6),
        st('d', far ? 0xFF3C444D : 0xFF6F7A85, 1, far ? 6.4 : 7.8),
        st('e', 0xFF1C2127, 0.96, far ? 8.6 : 10.2),
      ]);
  final List<_J> beads = <_J>[
    for (final double phi in const <double>[-45, 45])
      for (final List<double> q in const <List<double>>[<double>[55.5, 126], <double>[52, 107], <double>[42.5, 91.5], <double>[29, 82]])
        grp('bd', <_J>[elShape('e', 0, 0, 3.2, 3.2), st('s', 0xFF20252B, 0.85, 0.9), gfStatic('g', const <Stop>[Stop(0, 0xFFFFFFFF), Stop(1, 0xFF97A2AC)], const <double>[-2, -2], const <double>[3, 3])],
            tr: tr(p: anim2(_t, <double>[for (int i = 0; i < _n; i++) _cx + q[0] * math.sin(phi * deg + _turn.t[i] * kMaxTurn)],
                <double>[for (int i = 0; i < _n; i++) q[1] + dip * q[0] * math.cos(phi * deg + _turn.t[i] * kMaxTurn)]))),
  ];

  // The piece on top.
  final VPath orb = ovalPath(_cx, 86, 9.5, 9);
  final VPath neck = _sym(8.5, 76, <List<double>>[<double>[8.5, 79]], top: 1.6, bot: 1.8);
  final VPath piece = _sym(3.6, 62, <List<double>>[<double>[3.6, 69, 5, 73, 7, 76]], bot: 1.4);
  final VPath head = _sym(7.4, 54, <List<double>>[<double>[7.2, 58, 5, 61, 4, 63]], top: 2.6, bot: 1);
  final VPath cap = ovalPath(_cx, 63.5, 6.2, 2.3);

  final List<_J> body = <_J>[
    _standingCross(51.5, 16, 11, 4.2, _silver),
    _round('head', head, _silver, 8),
    _round('cap', cap, _silver, 7),
    _round('piece', piece, _silver, 8),
    _round('neck', neck, _silver, 9),
    _line('orbHi', arcPath(_cx, 86, 6.6, 6.2, math.pi * 1.05, math.pi * 0.45), 0xFFFFFFFF, 0.95, 1.5),
    _round('orb', orb, _silver, 10),
    ...beads,
    hoop('h1', -45 * deg, false),
    hoop('h2', 45 * deg, false),
    ...near,
    ...gems,
    _line('bandHi', arcPath(_cx, 158.5, r - 1, 9.5, math.pi * 0.12, math.pi * 0.76), 0xFFFFFFFF, 0.8, 1.2),
    _round('bandLow', bandLow, _silver, r + 4),
    _round('band', band, _silver, r + 2),
    ...farLeaves,
    hoop('h3', 135 * deg, true),
    hoop('h4', -135 * deg, true),
    grp('in', <_J>[elShape('e', _cx, 157, r, 9.5), st('s', 0xFF20252B, 0.9, 1.2), gfStatic('g', const <Stop>[Stop(0, 0xFF2B3138), Stop(0.6, 0xFF59636D), Stop(1, 0xFF88939D)], const <double>[70, 150], const <double>[170, 164])]),
    ...folds,
    grp('sheen', <_J>[shStatic('p', quadPath(56, 192, 64, 183, 82, 183)), st('s', 0xFFA9BFFF, 0.75, 3.2)]),
    _fall('cuSh', cushion, 0xFF040B30, 0.0, 0.62, 188, 230),
    _round('cushion', cushion, _velvet, 80),
    _line('lipHi', arcPath(_cx, 217.5, 81, 9, math.pi * 0.42, math.pi * 0.5), 0xFFB9B2BE, 0.7, 1.3),
    _round('drumLip', drumLip, _ebony, 86),
    ...plates,
    _line('footHi', arcPath(_cx, 250, 85, 9, math.pi * 0.45, math.pi * 0.45), 0xFFA8A1AD, 0.6, 1.2),
    _round('drumFoot', drumFoot, _ebony, 88),
    _round('drum', drum, _ebony, 86),
  ];
  return _doc('crown-cushion', kSilver, body, <VPath>[drum, cushion, band, orb, head]);
}

// ---------------------------------------------------------------------------
// Turned maple king with a round medallion, on a dark wooden block
// ---------------------------------------------------------------------------

_J _buildWoodKing(Metal place, int pips) {
  final VPath foot = _sym(35, 211, <List<double>>[<double>[40, 212, 40, 222, 36, 224]], top: 5, bot: 6);
  final VPath footRing = _sym(31, 203, <List<double>>[<double>[35, 204, 35, 210, 32, 211.5]], top: 4, bot: 5);
  final VPath bodyP = _sym(12.5, 126, <List<double>>[<double>[13, 152, 20, 176, 30, 205]], bot: 4.6);
  final VPath collar1 = _sym(21, 119, <List<double>>[<double>[25.5, 120, 25.5, 126.5, 21, 127.5]], top: 3.2, bot: 3.6);
  final VPath collar2 = _sym(15.5, 110.5, <List<double>>[<double>[19, 111.5, 19, 117, 15.5, 118]], top: 2.4, bot: 2.8);
  final VPath headP = _sym(22, 74, <List<double>>[<double>[21, 88, 14, 98, 11.5, 111]], top: 0, bot: 2);
  final VPath dome = _sym(23.5, 74.5, <List<double>>[<double>[23.5, 77, 22, 78.5, 20, 79]], top: 8.5, bot: 3.4);
  final VPath knob = _sym(5.5, 62, <List<double>>[<double>[7.6, 63, 7.6, 67, 5.5, 68]], top: 1.2, bot: 1.4);

  // Year rings of the turned wood, bending with the round form.
  final List<_J> rings = <_J>[
    for (final List<double> q in const <List<double>>[<double>[14.6, 144, 2.4], <double>[17.8, 160, 3.0], <double>[21.6, 176, 3.6], <double>[26, 191, 4.2]])
      _line('rg', arcPath(_cx, q[1], q[0], q[2], math.pi * 0.1, math.pi * 0.8), 0xFF8A5C2D, 0.34, 0.9),
    for (final List<double> q in const <List<double>>[<double>[19.8, 84, 2.8], <double>[16, 94, 2.4]])
      _line('rh', arcPath(_cx, q[1], q[0], q[2], math.pi * 0.1, math.pi * 0.8), 0xFF8A5C2D, 0.32, 0.9),
  ];

  // Medallion on the front of the body.
  _J onFront(String nm, List<_J> items, double z) => grp(nm, items,
      tr: tr(
        p: anim2(_t, <double>[for (final double s in _turn.sinT) _cx + z * s], <double>[for (int i = 0; i < _n; i++) 184]),
        s: anim2(_t, <double>[for (final double c in _turn.cosT) 100 * c], <double>[for (int i = 0; i < _n; i++) 100]),
      ));
  final List<_J> medallion = <_J>[
    onFront('mFace', <_J>[
      ..._pips(pips, 0, pips == 3 ? 3.7 : 4.3, pips == 3 ? 9.6 : 11.4, place),
      grp('arc', <_J>[shStatic('a', arcPath(0, 0, 19, 19, math.pi * 1.02, math.pi * 0.5)), st('s', place.spec, 0.95, 1.5)]),
      grp('in', <_J>[
        elShape('e', 0, 0, 16.2, 16.2),
        st('s', place.deep, 0.55, 1),
        gfStatic('g', <Stop>[Stop(0, place.light), Stop(0.5, place.mid), Stop(1, place.shadow)], const <double>[-12, -12], const <double>[13, 14]),
      ]),
      grp('rim', <_J>[
        elShape('e', 0, 0, 21, 21),
        st('s', place.deep, 0.95, 1.3),
        gfStatic('g', <Stop>[Stop(0, place.spec), Stop(0.3, place.light), Stop(0.65, place.mid), Stop(1, place.shadow)], const <double>[-15, -16], const <double>[16, 17]),
      ]),
    ], 33),
    onFront('mEdge', <_J>[
      grp('e', <_J>[elShape('e', 0, 0, 21, 21), st('s', place.deep, 0.95, 1.3), fl('f', place.shadow, 1)]),
    ], 27),
    onFront('mSh', <_J>[
      grp('e', <_J>[elShape('e', 2.5, 3.5, 21, 21), fl('f', 0xFF3A220D, 0.38)]),
    ], 24),
  ];

  // A blank brass plate on the block.
  final _J plate = grp('plate', <_J>[
    grp('h', <_J>[shStatic('l', linePath(-24, -3.6, 24, -3.6)), st('s', kGold.spec, 0.8, 0.9)]),
    grp('p', <_J>[
      shStatic('r', rrectCenter(0, 0, 54, 10, 2)),
      st('s', kGold.deep, 0.95, 1.1, join: 2),
      gfStatic('g', <Stop>[Stop(0, kGold.spec), Stop(0.25, kGold.light), Stop(0.6, kGold.mid), Stop(1, kGold.shadow)], const <double>[-27, -5], const <double>[27, 5]),
    ]),
  ], tr: tr(
    p: anim2(_t, <double>[for (final double s in _turn.sinT) _cx + 30 * s], <double>[for (final double c in _turn.cosT) 243.5 + _tilt * 30 * c]),
    s: anim2(_t, <double>[for (final double c in _turn.cosT) 100 * c], <double>[for (int i = 0; i < _n; i++) 100]),
  ));

  final List<_J> body = <_J>[
    ...medallion,
    _standingCross(63, 27, 20, 7.4, _maple),
    _round('knob', knob, _maple, 8),
    _line('domeHi', arcPath(_cx - 1, 75, 17, 6, math.pi * 1.08, math.pi * 0.4), 0xFFFFFAEC, 0.85, 1.6),
    _round('dome', dome, _maple, 24),
    _line('c2h', arcPath(_cx, 111.5, 15.5, 2.6, math.pi * 0.45, math.pi * 0.45), 0xFFFFF4DC, 0.8, 1.1),
    _round('collar2', collar2, _maple, 19),
    ...rings,
    _line('headHi', cubicPath(const <double>[105, 82], const <List<double>>[<double>[106, 92, 111, 99, 112.5, 107]]), 0xFFFFFAEC, 0.7, 1.7),
    _round('headP', headP, _maple, 22),
    _line('c1h', arcPath(_cx, 120, 21, 3.4, math.pi * 0.45, math.pi * 0.45), 0xFFFFF4DC, 0.8, 1.2),
    _round('collar1', collar1, _maple, 25),
    _line('bodyHi', cubicPath(const <double>[112.5, 134], const <List<double>>[<double>[111, 156, 106, 176, 98, 197]]), 0xFFFFFAEC, 0.7, 2),
    _fall('bodySh', bodyP, 0xFF3B220E, 0.36, 0.0, 124, 150),
    _round('bodyP', bodyP, _maple, 29),
    _line('frh', arcPath(_cx, 204.5, 31, 4.6, math.pi * 0.45, math.pi * 0.45), 0xFFFFF4DC, 0.75, 1.2),
    _round('footRing', footRing, _maple, 34),
    _line('fh', arcPath(_cx, 213, 36, 5.6, math.pi * 0.45, math.pi * 0.45), 0xFFFFF4DC, 0.75, 1.3),
    _round('foot', foot, _maple, 39),
    grp('contact', <_J>[elShape('e', 124, 225, 42, 7), fl('f', 0xFF170B05, 0.5)]),
    plate,
    ..._boxBase(top: 224, bottom: 256, hw: 60, hd: 24, flare: 5),
  ];
  final VPath block = poly(const <List<double>>[<double>[60, 228], <double>[180, 228], <double>[185, 261], <double>[55, 261]]);
  return _doc('wood-king-$pips', place, body, <VPath>[foot, bodyP, collar1, headP, dome, block]);
}

// ---------------------------------------------------------------------------
// Pierced white ceramic tower with a king on its roof
// ---------------------------------------------------------------------------

_J _buildTower(Metal place, int pips, double size) {
  const double deg = math.pi / 180;
  final VPath foot = _sym(48, 243, <List<double>>[<double>[53, 244, 53, 254, 48, 255.5]], top: 5, bot: 6.5);
  final VPath wall = _sym(41, 142, <List<double>>[<double>[42, 180, 43, 210, 45, 244]], bot: 6);
  final VPath ring = _sym(43, 137, <List<double>>[<double>[47, 138, 47, 144, 43, 145.5]], top: 5, bot: 6);
  final VPath roof = _sym(17, 104, <List<double>>[<double>[24, 118, 40, 122, 60, 130], <double>[61, 134, 58, 137, 54, 137.5]], top: 2.4, bot: 8);
  final VPath neckP = _sym(15, 92, <List<double>>[<double>[13, 97, 14, 101, 18, 105]], top: 2, bot: 3);
  final VPath collar = _sym(15.5, 86.5, <List<double>>[<double>[19, 87.5, 19, 92.5, 15.5, 93.5]], top: 2.4, bot: 2.8);
  final VPath headP = _sym(17, 62, <List<double>>[<double>[16, 72, 11, 79, 9.5, 88]], bot: 1.8);
  final VPath dome = _sym(18, 62.5, <List<double>>[<double>[18, 65, 16.5, 66, 15, 66.5]], top: 6.5, bot: 2.8);

  // The holes, dark inside with a lit lower edge where the clay is thick.
  List<_J> hole(VPath p) => <_J>[
        grp('lip', <_J>[shStatic('p', p), st('s', 0xFF6E6453, 0.95, 1.2, join: 2)]),
        grp('deep', <_J>[shStatic('p', shifted(p, -1.2, -1.4)), fl('f', 0xFF17130D, 0.62)]),
        grp('in', <_J>[
          shStatic('p', p),
          gfStatic('g', const <Stop>[Stop(0, 0xFF2A241A), Stop(0.6, 0xFF4B4233), Stop(1, 0xFF9C907B)], const <double>[-8, -10], const <double>[9, 11]),
        ]),
      ];
  VPath petal(double a, double r0, double r1, double w) {
    List<double> q(double r, double s) => <double>[r * math.sin(a) + s * math.cos(a), -r * math.cos(a) + s * math.sin(a)];
    final List<double> b = q(r0, 0), l = q((r0 + r1) / 2, -w), t = q(r1, 0), rr = q((r0 + r1) / 2, w);
    return (P()
          ..m(b[0], b[1])
          ..q(l[0], l[1], t[0], t[1])
          ..q(rr[0], rr[1], b[0], b[1])
          ..z())
        .build();
  }

  final List<_J> holes = <_J>[
    for (int f = -2; f <= 2; f++) ...<_J>[
      _onRound('fl$f', <_J>[for (int k = 0; k < 6; k++) grp('pt$k', hole(petal(k * 60 * deg, 3.4, 17, 8.5)))], f * 72 * deg, 43, 188, 5.6),
      for (final double y in const <double>[161, 216])
        _onRound('lv$f${y.toInt()}', hole(petal(0, -11, 11, 9)), (f * 72 + 36) * deg, 43, y, 5.6),
      _onRound('dt$f', <_J>[
        for (final double y in const <double>[-28, 28]) grp('d', hole(ovalPath(0, y, 3.2, 3.2))),
      ], f * 72 * deg, 43, 188, 5.6),
    ],
  ];

  // The wavy edge of the roof.
  final List<_J> waves = <_J>[
    for (int k = -5; k <= 5; k++)
      _onRound('wv$k', <_J>[
        grp('w', <_J>[
          shStatic('p', (P()
                ..m(-9.6, -3)
                ..l(9.6, -3)
                ..c(9.6, 6.6, -9.6, 6.6, -9.6, -3)
                ..z())
              .build()),
          st('s', _glaze.ink, 0.8, 1.05, join: 2),
          gfStatic('g', const <Stop>[Stop(0, 0xFFFFFFFF), Stop(0.5, 0xFFEAE2D2), Stop(1, 0xFFAEA38F)], const <double>[-5, -3], const <double>[5, 6]),
        ]),
      ], k * 19 * deg, 58, 133.5, 8),
  ];

  final List<_J> body = <_J>[
    _standingCross(54.5, 23, 17, 6.4, _glaze),
    _line('domeHi', arcPath(_cx - 1, 63, 12.5, 4.6, math.pi * 1.08, math.pi * 0.4), 0xFFFFFFFF, 0.95, 1.5),
    _round('dome', dome, _glaze, 18),
    _line('headHi', cubicPath(const <double>[109, 69], const <List<double>>[<double>[110, 76, 113, 80, 114, 85]]), 0xFFFFFFFF, 0.8, 1.5),
    _round('headP', headP, _glaze, 17),
    _round('collar', collar, _glaze, 19),
    _round('neckP', neckP, _glaze, 17),
    ...waves,
    _line('roofHi', cubicPath(const <double>[104, 109], const <List<double>>[<double>[98, 118, 84, 122, 70, 126]]), 0xFFFFFFFF, 0.95, 2.4),
    _fall('roofSh', roof, 0xFF6A5E4A, 0.0, 0.34, 112, 142),
    _round('roof', roof, _glaze, 60),
    _round('ring', ring, _glaze, 47),
    _onRound('pips', _pips(pips, 0, 3.6, 10.5, place), 0, 51, 244, 7.2),
    _line('footHi', arcPath(_cx, 244.6, 48, 6.2, math.pi * 0.45, math.pi * 0.45), 0xFFFFFFFF, 0.9, 1.3),
    _round('foot', foot, _glaze, 53),
    ...holes,
    _line('wallHi', cubicPath(const <double>[88, 152], const <List<double>>[<double>[87, 180, 86, 210, 85, 240]]), 0xFFFFFFFF, 0.55, 2.6),
    _fall('wallSh', wall, 0xFF4A4030, 0.5, 0.0, 142, 168),
    _round('wall', wall, _glaze, 45),
  ];
  return _doc('ceramic-tower-$pips', place, body, <VPath>[foot, wall, roof, headP, dome], size: size);
}
// ---------------------------------------------------------------------------
// Clear upright pane on a clear foot, with frosted chess pieces inside
// ---------------------------------------------------------------------------

List<_J> _glassBox(String nm, double top, double bottom, double hw, double hd, List<Stop> front) {
  const int ink = 0xFF050C12;
  _J edge(String n, List<double> a, List<double> b, double alpha, double w) => grp(n, <_J>[
        shAnim('p', _t, <VPath>[
          for (int i = 0; i < _n; i++) linePath(_proj(a[0], a[1], a[2], i)[0], _proj(a[0], a[1], a[2], i)[1], _proj(b[0], b[1], b[2], i)[0], _proj(b[0], b[1], b[2], i)[1]),
        ]),
        st('s', 0xFFF4FCFF, alpha, w),
      ]);
  return <_J>[
    edge('${nm}T', <double>[-hw + 1, top + 0.9, hd], <double>[hw - 1, top + 0.9, hd], 0.95, 1.7),
    edge('${nm}L', <double>[-hw + 1, top + 1, hd], <double>[-hw + 1, bottom - 1, hd], 0.85, 1.6),
    edge('${nm}R', <double>[hw - 1, top + 1, hd], <double>[hw - 1, bottom - 1, hd], 0.4, 1.1),
    edge('${nm}B', <double>[-hw + 1, bottom - 1, hd], <double>[hw - 1, bottom - 1, hd], 0.5, 1.2),
    _face('${nm}F', <List<double>>[<double>[-hw, top, hd], <double>[hw, top, hd], <double>[hw, bottom, hd], <double>[-hw, bottom, hd]], front, <double>[_cx - hw, top], <double>[_cx + hw, bottom], ink),
    _face('${nm}Sl', <List<double>>[<double>[-hw, top, -hd], <double>[-hw, top, hd], <double>[-hw, bottom, hd], <double>[-hw, bottom, -hd]],
        const <Stop>[Stop(0, 0xFFF1FAFD), Stop(0.5, 0xFF9CC3D2), Stop(1, 0xFF4C7A8D)], <double>[_cx, top], <double>[_cx, bottom], ink),
    _face('${nm}Sr', <List<double>>[<double>[hw, top, hd], <double>[hw, top, -hd], <double>[hw, bottom, -hd], <double>[hw, bottom, hd]],
        const <Stop>[Stop(0, 0xFFB4D4E0), Stop(0.5, 0xFF4C7A8D), Stop(1, 0xFF1D3744)], <double>[_cx, top], <double>[_cx, bottom], ink),
    _face('${nm}Tp', <List<double>>[<double>[-hw, top, -hd], <double>[hw, top, -hd], <double>[hw, top, hd], <double>[-hw, top, hd]],
        const <Stop>[Stop(0, 0xFFFFFFFF), Stop(1, 0xFF9CC3D2)], <double>[_cx - hw, top], <double>[_cx + hw, top], ink),
  ];
}

/// A small frosted chess piece around (0, 0), foot at y = 0.
VPath _frostPiece(int kind) {
  final P p = P()
    ..m(-8, 0)
    ..l(-8, -3.5)
    ..c(-4.5, -6, -3.6, -11, -3.2, kind == 0 ? -15 : -20);
  if (kind == 0) {
    p
      ..c(-8, -18, -6.5, -26, 0, -26)
      ..c(6.5, -26, 8, -18, 3.2, -15);
  } else if (kind == 1) {
    p
      ..l(-6.5, -29)
      ..l(-1.6, -30.5)
      ..l(-1.6, -33)
      ..l(-4, -33)
      ..l(-4, -36)
      ..l(-1.6, -36)
      ..l(-1.6, -39)
      ..l(1.6, -39)
      ..l(1.6, -36)
      ..l(4, -36)
      ..l(4, -33)
      ..l(1.6, -33)
      ..l(1.6, -30.5)
      ..l(6.5, -29)
      ..l(3.2, -20);
  } else {
    p
      ..l(-6.5, -22)
      ..l(-6.5, -30)
      ..l(-3.4, -30)
      ..l(-3.4, -27.4)
      ..l(-1.5, -27.4)
      ..l(-1.5, -30)
      ..l(1.5, -30)
      ..l(1.5, -27.4)
      ..l(3.4, -27.4)
      ..l(3.4, -30)
      ..l(6.5, -30)
      ..l(6.5, -22)
      ..l(3.2, -20);
  }
  p
    ..c(3.6, -11, 4.5, -6, 8, -3.5)
    ..l(8, 0)
    ..z();
  return p.build();
}

_J _buildClearPane(Metal place, int pips, double size) {
  const double hw = 52, hd = 5, top = 66, bottom = 240;
  // Everything etched into the glass follows the plane of the pane.
  _J inGlass(String nm, List<_J> items, double x, double y, double z) => grp(nm, items,
      tr: tr(
        p: anim2(_t, <double>[for (int i = 0; i < _n; i++) _proj(x, y, z, i)[0]], <double>[for (int i = 0; i < _n; i++) _proj(x, y, z, i)[1]]),
        s: anim2(_t, <double>[for (final double c in _turn.cosT) 100 * c], <double>[for (int i = 0; i < _n; i++) 100]),
      ));
  _J beam(String nm, List<List<double>> pts, double alpha) => grp(nm, <_J>[
        shAnim('p', _t, <VPath>[for (int i = 0; i < _n; i++) poly(<List<double>>[for (final List<double> q in pts) _proj(q[0] + 5 * _turn.sinT[i], q[1], hd, i)])]),
        gfStatic('g', <Stop>[Stop(0, 0xFFFFFFFF, alpha), Stop(1, 0xFFFFFFFF, alpha * 0.12)], const <double>[90, 70], const <double>[130, 236]),
      ]);
  final List<_J> body = <_J>[
    inGlass('pips', _pips(pips, 0, 4.4, 13, place), 0, 214, hd),
    for (int k = 0; k < 3; k++)
      inGlass('pc$k', <_J>[
        grp('p', <_J>[
          shStatic('p', _frostPiece(k)),
          st('s', 0xFFFFFFFF, 0.75, 0.8, join: 2),
          gfStatic('g', const <Stop>[Stop(0, 0xFFF3FBFE), Stop(1, 0xFF9FC3D0)], const <double>[-6, -36], const <double>[7, 0]),
        ]),
      ], (k - 1) * 22.0, 190, 0),
    inGlass('disc', <_J>[
      grp('in', <_J>[elShape('e', 0, 0, 11, 11), st('s', 0xFF3A6274, 0.8, 1.1)]),
      grp('d', <_J>[
        elShape('e', 0, 0, 16, 16),
        st('s', 0xFFFFFFFF, 0.8, 1.1),
        gfStatic('g', const <Stop>[Stop(0, 0xFFF3FBFE), Stop(1, 0xFF94BAC8)], const <double>[-11, -12], const <double>[12, 13]),
      ]),
    ], 0, 106, 0),
    beam('b1', const <List<double>>[<double>[-40, 68], <double>[-22, 68], <double>[-6, 238], <double>[-30, 238]], 0.26),
    beam('b2', const <List<double>>[<double>[24, 68], <double>[30, 68], <double>[46, 238], <double>[36, 238]], 0.16),
    ..._glassBox('pane', top, bottom, hw, hd, const <Stop>[Stop(0, 0xFF5C8DA0), Stop(0.35, 0xFF2F5566), Stop(0.7, 0xFF1B3643), Stop(1, 0xFF274B5B)]),
    ..._glassBox('foot', 240, 258, 60, 20, const <Stop>[Stop(0, 0xFFA9CEDB), Stop(0.35, 0xFF4C7A8D), Stop(0.7, 0xFF1D3744), Stop(1, 0xFF3A6274)]),
  ];
  return _doc('clear-pane-$pips', place, body, <VPath>[rrectPath(_cx - hw, top, _cx + hw, bottom, 0.5)], size: size);
}