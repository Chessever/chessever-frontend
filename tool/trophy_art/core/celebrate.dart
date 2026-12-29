import 'lottie.dart';
import 'palette.dart';
import 'path.dart';

enum CelebrateStyle { cup, medal }

// ---------------------------------------------------------------------------
// Celebrate: flecks, lift and contact shadow
// ---------------------------------------------------------------------------

Map<String, dynamic> buildFlecksLayer({
  required int ind,
  required Metal metal,
  CelebrateStyle style = CelebrateStyle.cup,
  MedalPalette? medalPalette,
  int? parent,
}) {
  if (style == CelebrateStyle.cup) {
    final List<Map<String, dynamic>> fleckShapes = <Map<String, dynamic>>[];
    final List<List<double>> flecks = <List<double>>[
      // x, y, radius, drift, rotation, t0, color
      <double>[170, 88, 5.0, 6.0, 34, 67, metal.spec.toDouble()],
      <double>[66, 80, 3.8, 5.0, -28, 72, metal.reflect.toDouble()],
      <double>[156, 136, 3.2, 5.0, 30, 77, metal.spec.toDouble()],
      <double>[84, 200, 3.0, 4.0, -24, 81, metal.light.toDouble()],
      <double>[186, 170, 2.6, 4.0, 26, 83, metal.reflect.toDouble()],
    ];
    const List<Ease?> fleckEase = <Ease?>[Ease(0.2, 0.6, 0.4, 1.0), Ease(0.4, 0, 0.6, 1.0), Ease(0.5, 0, 0.7, 0.6)];
    for (int i = 0; i < flecks.length; i++) {
      final double x = flecks[i][0], y = flecks[i][1], rad = flecks[i][2], drift = flecks[i][3], rot = flecks[i][4], t0 = flecks[i][5];
      final int color = flecks[i][6].toInt();
      final List<double> ft = <double>[t0, t0 + 5, t0 + 11, t0 + 20];
      fleckShapes.add(grp(
        'fl$i',
        <Map<String, dynamic>>[
          grp('f', <Map<String, dynamic>>[
            shStatic('p', starPath(rad)),
            st('o', metal.deep, 0.5, 0.6),
            fl('f', color, 0.95),
          ]),
        ],
        tr: tr(
          p: anim2(<double>[t0, t0 + 20], <double>[x, x + 1.2], <double>[y, y - drift]),
          s: anim2(ft, <double>[0, 100, 86, 0], <double>[0, 100, 86, 0], eases: fleckEase),
          r: anim1(<double>[t0, t0 + 20], <double>[0, rot]),
          o: anim1(ft, <double>[0, 100, 90, 0], eases: fleckEase),
        ),
      ));
    }
    return layer(ind: ind, nm: 'flecks', parent: parent, shapes: fleckShapes);
  }

  final MedalPalette p = medalPalette ?? medalPaletteFromMetal(metal);
  const List<List<double>> data = <List<double>>[
    <double>[1, 69.5, 43.9, 5.0, -9, -10, 48],
    <double>[1, 107.8, 28.9, 4.2, -2, -9, -36],
    <double>[1, 147.2, 32.3, 3.6, 4, -10, 40],
    <double>[1, 185.4, 57.1, 3.2, 9, -8, -44],
    <double>[0, 206.7, 100.7, 3.8, 9, 2, 28],
    <double>[0, 37.3, 85.9, 3.4, -8, -3, -24],
  ];
  const Ease easeOut = Ease(0.16, 0.6, 0.36, 1);
  final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
  for (int i = 0; i < data.length; i++) {
    final bool star = data[i][0] == 1;
    final double x = data[i][1], y = data[i][2], r = data[i][3];
    final double dx = data[i][4], dy = data[i][5], rot = data[i][6];
    final VPath path = star ? starPath(r, inner: 0.30) : diamondPath(r);
    items.add(grp(
      'f$i',
      <Map<String, dynamic>>[
        shStatic('p', path),
        st('s', p.deep, 0.55, 0.7, cap: 1, join: 2),
        gfStatic(
          'g',
          <Stop>[Stop(0, p.hi), Stop(0.55, p.bright), Stop(1, p.mid)],
          <double>[-r, -r],
          <double>[r, r],
        ),
      ],
      tr: tr(
        p: anim2(
          const <double>[75, 83, 109, 133],
          <double>[x, x + dx * 0.7, x + dx, x + dx],
          <double>[y, y + dy * 0.7, y + dy, y + dy],
          eases: const <Ease?>[easeOut, null, null],
        ),
        s: anim2(
          const <double>[75, 83, 109, 133],
          const <double>[30, 100, 52, 52],
          const <double>[30, 100, 52, 52],
          eases: const <Ease?>[easeOut, null, null],
        ),
        r: anim1(
          const <double>[75, 109, 133],
          <double>[0, rot, rot],
        ),
      ),
    ));
  }
  return layer(
    ind: ind,
    nm: 'flecks',
    parent: parent,
    ks: tr(
      p: st2(0, 0),
      a: st2(0, 0),
      s: st2(100, 100),
      r: st1(0),
      o: anim1(const <double>[61, 75, 80, 90, 109, 133], const <double>[0, 0, 100, 100, 0, 0]),
    ),
    shapes: items.reversed.toList(),
  );
}

Map<String, dynamic> buildLiftLayer({
  required int ind,
  CelebrateStyle style = CelebrateStyle.cup,
  String nm = 'lift',
}) {
  if (style == CelebrateStyle.cup) {
    const List<double> cT = <double>[61, 69, 79, 90, 95, 100, 105];
    const List<double> cY = <double>[0, -7.0, -8.2, -0.6, 0, -1.4, 0];
    const Ease e1 = Ease(0.2, 0.65, 0.4, 1.0);
    const Ease e2 = Ease(0.4, 0.0, 0.6, 1.0);
    const Ease e3 = Ease(0.5, 0.0, 0.8, 0.55);
    const Ease e4 = Ease(0.25, 0.4, 0.5, 1.0);
    const List<Ease?> cEase = <Ease?>[e1, e2, e3, e4, e2, e2];
    return layer(
      ind: ind,
      nm: nm,
      ty: 3,
      ks: tr(p: anim2(cT, <double>[for (int i = 0; i < cT.length; i++) 0], cY, eases: cEase)),
    );
  }
  const Ease eIn = Ease(0.4, 0, 0.8, 0.6);
  const Ease eOut = Ease(0.25, 0.5, 0.45, 1);
  const Ease eIn2 = Ease(0.55, 0, 0.8, 0.55);
  const Ease eOut2 = Ease(0.25, 0.45, 0.5, 1);
  const Ease eIO = Ease(0.45, 0, 0.55, 1);
  return layer(
    ind: ind,
    nm: nm,
    ty: 3,
    ks: tr(
      p: anim2(
        const <double>[61, 70, 82, 93, 100, 107, 133],
        const <double>[0, 0, 0, 0, 0, 0, 0],
        const <double>[0, -2.4, -8.2, -2.6, 0.8, 0, 0],
        eases: const <Ease?>[eIn, eOut, eIn2, eOut2, eIO, null],
      ),
    ),
  );
}

Map<String, dynamic> buildShadowLayer({
  required int ind,
  CelebrateStyle style = CelebrateStyle.cup,
  String nm = 'shadow',
}) {
  if (style == CelebrateStyle.cup) {
    const List<double> cT = <double>[61, 69, 79, 90, 95, 100, 105];
    const List<double> cO = <double>[100, 62, 58, 96, 100, 88, 100];
    const Ease e1 = Ease(0.2, 0.65, 0.4, 1.0);
    const Ease e2 = Ease(0.4, 0.0, 0.6, 1.0);
    const Ease e3 = Ease(0.5, 0.0, 0.8, 0.55);
    const Ease e4 = Ease(0.25, 0.4, 0.5, 1.0);
    const List<Ease?> cEase = <Ease?>[e1, e2, e3, e4, e2, e2];
    return layer(
      ind: ind,
      nm: nm,
      ks: tr(o: anim1(cT, cO, eases: cEase)),
      shapes: <Map<String, dynamic>>[
        grp(
          'sh-t',
          <Map<String, dynamic>>[
            elShape('c', 0, 0, 50, 50),
            gfStatic(
              'g',
              const <Stop>[Stop(0, 0x000000, 0.42), Stop(0.6, 0x000000, 0.22), Stop(1, 0x000000, 0.0)],
              const <double>[0, 0],
              const <double>[50, 0],
              radial: true,
            ),
          ],
          tr: tr(p: st2(120, 261.0), s: st2(1.32, 0.072)),
        ),
        grp(
          'sh-s',
          <Map<String, dynamic>>[
            elShape('c', 0, 0, 50, 50),
            gfStatic(
              'g',
              const <Stop>[Stop(0, 0x000000, 0.55), Stop(0.5, 0x000000, 0.42), Stop(0.8, 0x000000, 0.22), Stop(1, 0x000000, 0.0)],
              const <double>[0, 0],
              const <double>[50, 0],
              radial: true,
            ),
          ],
          tr: tr(p: st2(120, 262), s: st2(1.72, 0.17)),
        ),
      ],
    );
  }

  const Ease easeIO = Ease(0.42, 0, 0.58, 1);
  final List<Map<String, dynamic>> shapes = <Map<String, dynamic>>[
    grp('s1', <Map<String, dynamic>>[
      elShape('e', 0, 0.4, 80, 7),
      fl('f', 0x000000, 0.10),
    ]),
    grp('s2', <Map<String, dynamic>>[
      elShape('e', 0, 0.0, 71, 5.25),
      fl('f', 0x000000, 0.17),
    ]),
    grp('s3', <Map<String, dynamic>>[
      elShape('e', 0, -0.5, 60, 3.1),
      fl('f', 0x000000, 0.36),
    ]),
  ];
  return layer(
    ind: ind,
    nm: nm,
    shapes: <Map<String, dynamic>>[
      grp(
        'shadow',
        shapes.reversed.toList(),
        tr: tr(
          p: st2(120, 261.5),
          s: anim2(
            const <double>[61, 82, 106, 133],
            const <double>[100, 88, 100, 100],
            const <double>[100, 100, 100, 100],
            eases: const <Ease?>[easeIO, easeIO, null],
          ),
          o: anim1(
            const <double>[61, 82, 106, 133],
            const <double>[100, 58, 100, 100],
            eases: const <Ease?>[easeIO, easeIO, null],
          ),
        ),
      ),
    ],
  );
}
