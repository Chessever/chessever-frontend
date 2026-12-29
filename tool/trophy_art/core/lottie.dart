import 'num.dart';
import 'path.dart';
import 'turn.dart';

const int kEnd = 255;

// ---------------------------------------------------------------------------
// Lottie JSON builders
// ---------------------------------------------------------------------------

Map<String, dynamic> shStatic(String nm, VPath p) => <String, dynamic>{
  'ty': 'sh',
  'ks': <String, dynamic>{'k': shapeData(p)},
};

Map<String, dynamic> shAnim(String nm, List<double> times, List<VPath> frames) {
  final int n = frames.first.length;
  final bool c = frames.first.closed;
  for (final VPath f in frames) {
    if (f.length != n || f.closed != c) {
      throw StateError('Topology changed in animated path $nm');
    }
  }
  return <String, dynamic>{
    'ty': 'sh',
    'ks': <String, dynamic>{
      'a': 1,
      'k': <dynamic>[
        for (int i = 0; i < frames.length; i++)
          <String, dynamic>{'t': r2(times[i]), 's': <dynamic>[shapeData(frames[i])]},
      ],
    },
  };
}

Map<String, dynamic> elShape(
  String nm,
  double cx,
  double cy,
  double rx,
  double ry, {
  Map<String, dynamic>? pAnim,
  Map<String, dynamic>? sAnim,
}) => <String, dynamic>{
  'ty': 'el',
  'p': pAnim ?? <String, dynamic>{'k': <num>[r2(cx), r2(cy)]},
  's': sAnim ?? <String, dynamic>{'k': <num>[r2(rx * 2), r2(ry * 2)]},
};

Map<String, dynamic> st1(num v) => <String, dynamic>{'k': v};
Map<String, dynamic> st2(num x, num y) => <String, dynamic>{
  'k': <num>[x, y],
};

class Ease {
  const Ease(this.ox, this.oy, this.ix, this.iy);
  final double ox, oy, ix, iy;
}

Map<String, dynamic> anim1(List<double> times, List<double> values, {List<Ease?>? eases}) {
  final int n = times.length;
  return <String, dynamic>{
    'a': 1,
    'k': <dynamic>[
      for (int i = 0; i < n; i++)
        <String, dynamic>{
          't': r2(times[i]),
          's': <num>[r2(values[i])],
          if (eases != null && i < n - 1 && eases[i] != null) 'o': <String, dynamic>{'x': r3(eases[i]!.ox), 'y': r3(eases[i]!.oy)},
          if (eases != null && i < n - 1 && eases[i] != null) 'i': <String, dynamic>{'x': r3(eases[i]!.ix), 'y': r3(eases[i]!.iy)},
        },
    ],
  };
}

Map<String, dynamic> anim2(List<double> times, List<double> xs, List<double> ys, {List<Ease?>? eases}) {
  final int n = times.length;
  return <String, dynamic>{
    'a': 1,
    'k': <dynamic>[
      for (int i = 0; i < n; i++)
        <String, dynamic>{
          't': r2(times[i]),
          's': <num>[r2(xs[i]), r2(ys[i])],
          if (eases != null && i < n - 1 && eases[i] != null) 'o': <String, dynamic>{'x': r3(eases[i]!.ox), 'y': r3(eases[i]!.oy)},
          if (eases != null && i < n - 1 && eases[i] != null) 'i': <String, dynamic>{'x': r3(eases[i]!.ix), 'y': r3(eases[i]!.iy)},
        },
    ],
  };
}

class Stop {
  const Stop(this.pos, this.color, [this.alpha = 1.0]);
  final double pos;
  final int color;
  final double alpha;
}

List<num> flatStops(List<Stop> stops) {
  final List<num> out = <num>[];
  for (final Stop s in stops) {
    final List<double> c = rgb(s.color);
    out
      ..add(r3(s.pos))
      ..add(r3(c[0]))
      ..add(r3(c[1]))
      ..add(r3(c[2]));
  }
  if (stops.any((Stop s) => s.alpha != 1.0)) {
    for (final Stop s in stops) {
      out
        ..add(r3(s.pos))
        ..add(r3(s.alpha));
    }
  }
  return out;
}

Map<String, dynamic> gfStatic(
  String nm,
  List<Stop> stops,
  List<double> s,
  List<double> e, {
  bool radial = false,
  double opacity = 100,
  Map<String, dynamic>? sProp,
  Map<String, dynamic>? eProp,
}) => <String, dynamic>{
  'ty': 'gf',
  'g': <String, dynamic>{
    'p': stops.length,
    'k': <String, dynamic>{'k': flatStops(stops)},
  },
  if (opacity != 100) 'o': st1(r2(opacity)),
  's': sProp ?? st2(r2(s[0]), r2(s[1])),
  'e': eProp ?? st2(r2(e[0]), r2(e[1])),
  't': radial ? 2 : 1,
};

Map<String, dynamic> gfAnim(
  String nm,
  List<double> times,
  List<List<Stop>> frames,
  List<double> s,
  List<double> e, {
  double opacity = 100,
  Map<String, dynamic>? sProp,
  bool staticStops = false,
}) {
  final int n = frames.first.length;
  for (final List<Stop> f in frames) {
    if (f.length != n) throw StateError('Gradient stop count changed in $nm');
  }
  return <String, dynamic>{
    'ty': 'gf',
    'g': <String, dynamic>{
      'p': n,
      'k': staticStops
          ? <String, dynamic>{'k': flatStops(frames.first)}
          : <String, dynamic>{
              'a': 1,
              'k': <dynamic>[
                for (int i = 0; i < times.length; i++)
                  <String, dynamic>{'t': r2(times[i]), 's': flatStops(frames[i])},
              ],
            },
    },
    if (opacity != 100) 'o': st1(r2(opacity)),
    's': sProp ?? st2(r2(s[0]), r2(s[1])),
    'e': st2(r2(e[0]), r2(e[1])),
    't': 1,
  };
}

Map<String, dynamic> gsStatic(
  String nm,
  List<Stop> stops,
  List<double> s,
  List<double> e,
  double width, {
  double opacity = 100,
  Map<String, dynamic>? sProp,
  Map<String, dynamic>? eProp,
}) => <String, dynamic>{
  'ty': 'gs',
  'g': <String, dynamic>{
    'p': stops.length,
    'k': <String, dynamic>{'k': flatStops(stops)},
  },
  if (opacity != 100) 'o': st1(r2(opacity)),
  's': sProp ?? st2(r2(s[0]), r2(s[1])),
  'e': eProp ?? st2(r2(e[0]), r2(e[1])),
  't': 1,
  'w': st1(r2(width)),
  'lc': 1,
  'lj': 2,
  'ml': 4,
};

Map<String, dynamic> fl(String nm, int color, double alpha) {
  final List<double> c = rgb(color);
  return <String, dynamic>{
    'ty': 'fl',
    'c': <String, dynamic>{'k': <num>[r3(c[0]), r3(c[1]), r3(c[2])]},
    if (alpha != 1.0) 'o': st1(r2(alpha * 100)),
  };
}

Map<String, dynamic> flAnim(String nm, int color, Map<String, dynamic> opacityTrack) {
  final List<double> c = rgb(color);
  return <String, dynamic>{
    'ty': 'fl',
    'c': <String, dynamic>{'k': <num>[r3(c[0]), r3(c[1]), r3(c[2])]},
    'o': opacityTrack,
  };
}

Map<String, dynamic> st(
  String nm,
  int color,
  double alpha,
  double width, {
  int cap = 2,
  int? join,
  List<double>? dash,
}) {
  final List<double> c = rgb(color);
  return <String, dynamic>{
    'ty': 'st',
    'c': <String, dynamic>{'k': <num>[r3(c[0]), r3(c[1]), r3(c[2])]},
    'o': st1(r2(alpha * 100)),
    'w': st1(r2(width)),
    if (cap != 1) 'lc': cap,
    'lj': ?join,
    if (dash != null)
      'd': <dynamic>[
        <String, dynamic>{'n': 'd', 'nm': 'dash', 'v': st1(r2(dash[0]))},
        <String, dynamic>{'n': 'g', 'nm': 'gap', 'v': st1(r2(dash[1]))},
        <String, dynamic>{'n': 'o', 'nm': 'offset', 'v': st1(0)},
      ],
  };
}

Map<String, dynamic> rectShape(String nm, double cx, double cy, double w, double h, [double r = 0]) => <String, dynamic>{
  'ty': 'rc',
  's': st2(r2(w), r2(h)),
  'p': st2(r2(cx), r2(cy)),
  'r': st1(r2(r)),
};

Map<String, dynamic> grp(String nm, List<Map<String, dynamic>> items, {Map<String, dynamic>? tr}) => <String, dynamic>{
  'ty': 'gr',
  'nm': nm,
  'it': <dynamic>[...items, ?tr],
};

Map<String, dynamic> tr({
  Map<String, dynamic>? p,
  Map<String, dynamic>? a,
  Map<String, dynamic>? s,
  Map<String, dynamic>? r,
  Map<String, dynamic>? o,
}) => <String, dynamic>{
  'ty': 'tr',
  'p': p ?? st2(0, 0),
  'a': a ?? st2(0, 0),
  's': s ?? st2(100, 100),
  'r': r ?? st1(0),
  'o': o ?? st1(100),
};

Map<String, dynamic> layer({
  required int ind,
  required String nm,
  int ty = 4,
  int? parent,
  int? tt,
  int? td,
  Map<String, dynamic>? ks,
  List<Map<String, dynamic>>? shapes,
  List<Map<String, dynamic>>? masks,
}) => <String, dynamic>{
  'ind': ind,
  'ty': ty,
  'nm': nm,
  'ip': 0,
  'op': kEnd,
  'parent': ?parent,
  'ks': ks ?? tr(),
  'tt': ?tt,
  'td': ?td,
  if (masks != null) 'hasMask': true,
  'masksProperties': ?masks,
  'shapes': ?shapes,
};

Map<String, dynamic> maskItem(String mode, VPath path) => <String, dynamic>{
  'inv': false,
  'mode': mode,
  'pt': <String, dynamic>{'a': 0, 'k': shapeData(path)},
  'o': st1(100),
  'x': st1(0),
  'nm': mode == 'a' ? 'add' : 'sub',
};

Map<String, dynamic> matteGroup(String nm, List<Map<String, dynamic>> shapes, {Map<String, dynamic>? tr}) =>
    grp(nm, <Map<String, dynamic>>[...shapes, fl('w', 0xFFFFFF, 1.0)], tr: tr);

Map<String, dynamic> lottieDocument({
  required String nm,
  required List<Map<String, dynamic>> layers,
}) => <String, dynamic>{
  'v': '5.9.0',
  'fr': kFps,
  'ip': 0,
  'op': kEnd,
  'w': 240,
  'h': 280,
  'nm': nm,
  'ddd': 0,
  'layers': layers,
  'markers': <Map<String, dynamic>>[
    <String, dynamic>{'cm': 'glint', 'tm': kGlintStart, 'dr': kGlintDur},
    <String, dynamic>{'cm': 'celebrate', 'tm': kCelebrateStart, 'dr': kCelebrateDur},
    <String, dynamic>{'cm': 'turn', 'tm': kTurnStart, 'dr': kTurnDur},
  ],
};
