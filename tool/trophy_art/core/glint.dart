import 'lottie.dart';
import 'path.dart';

// ---------------------------------------------------------------------------
// Glint layers
// ---------------------------------------------------------------------------

/// Standard masked glint: a soft white band that sweeps across the metal
/// silhouette during glint (frames 0..60) and again during celebrate
/// (frames 77..109). Pass the metal silhouettes you want it to cross.
/// The layer is parked off the object at rest, so frames 0, 60, 61, 133 and
/// 194 stay identical.
Map<String, dynamic> buildGlintLayer({
  required int ind,
  required String nm,
  required int parent,
  List<VPath> masks = const <VPath>[],
  List<Map<String, dynamic>>? maskItems,
  bool cupStyle = false,
}) {
  if (cupStyle) return buildCupGlintLayer(ind: ind, nm: nm, parent: parent);
  final List<Map<String, dynamic>>? ms = maskItems ?? (masks.isEmpty ? null : <Map<String, dynamic>>[for (final VPath p in masks) maskItem('a', p)]);
  const Ease easeIn = Ease(0.42, 0, 0.75, 0.62);
  const Ease easeOut = Ease(0.25, 0.38, 0.58, 1);
  const Ease linearish = Ease(0.33, 0.33, 0.67, 0.67);
  final List<double> times = <double>[0, 15, 30, 45, 60, 77, 86, 93, 100, 109, 133];
  final List<double> xs = <double>[0, 46, 125, 204, 250, 250, 204, 125, 46, 0, 0];
  final List<Ease?> eases = <Ease?>[easeIn, linearish, linearish, easeOut, null, easeIn, linearish, linearish, easeOut, null];
  final Map<String, dynamic> band = grp(
    'band',
    <Map<String, dynamic>>[
      grp('core', <Map<String, dynamic>>[
        rectShape('r', 0, 0, 5.5, 340),
        gfStatic(
          'g',
          const <Stop>[Stop(0, 0xFFFFFF, 0), Stop(0.5, 0xFFFFFF, 0.55), Stop(1, 0xFFFFFF, 0)],
          const <double>[-2.75, 0],
          const <double>[2.75, 0],
        ),
      ]),
      grp('wide', <Map<String, dynamic>>[
        rectShape('r', 0, 0, 22, 340),
        gfStatic(
          'g',
          const <Stop>[
            Stop(0, 0xFFFCF2, 0),
            Stop(0.28, 0xFFFCF2, 0.22),
            Stop(0.5, 0xFFFDF7, 0.80),
            Stop(0.72, 0xFFFCF2, 0.22),
            Stop(1, 0xFFFCF2, 0),
          ],
          const <double>[-11, 0],
          const <double>[11, 0],
        ),
      ]),
    ],
    tr: tr(
      p: anim2(times, xs, <double>[for (int i = 0; i < times.length; i++) 140], eases: eases),
      r: st1(-14),
    ),
  );
  return layer(
    ind: ind,
    nm: nm,
    parent: parent,
    masks: ms,
    shapes: <Map<String, dynamic>>[band],
  );
}

/// Cup-style glint used by the classic cup: a tall narrow white band matted by
/// a separate metal-matte layer (pass tt: 1 on this layer and td: 1 on the
/// matte layer).
Map<String, dynamic> buildCupGlintLayer({
  required int ind,
  required String nm,
  required int parent,
}) {
  final List<double> bandT = <double>[0, 60, 69, 93, 133, 134];
  final List<double> bandX = <double>[4, 248, 248, 4, 4, -12];
  final Map<String, dynamic> bandGroup = grp(
    'band',
    <Map<String, dynamic>>[
      grp('bi', <Map<String, dynamic>>[
        rectShape('r', 0, 0, 21, 460),
        gfStatic(
          'g',
          const <Stop>[
            Stop(0, 0xFFFFFF, 0),
            Stop(0.27, 0xFFFFFF, 0.30),
            Stop(0.39, 0xFFFFFF, 0.58),
            Stop(0.5, 0xFFFFFF, 0.86),
            Stop(0.61, 0xFFFFFF, 0.58),
            Stop(0.73, 0xFFFFFF, 0.30),
            Stop(1, 0xFFFFFF, 0),
          ],
          const <double>[-10.5, 0],
          const <double>[10.5, 0],
        ),
      ]),
    ],
    tr: tr(
      p: anim2(bandT, bandX, <double>[for (int i = 0; i < bandT.length; i++) 138]),
      r: st1(-17.76),
    ),
  );
  return layer(ind: ind, nm: nm, tt: 1, parent: parent, shapes: <Map<String, dynamic>>[bandGroup]);
}
