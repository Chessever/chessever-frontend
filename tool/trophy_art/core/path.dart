import 'dart:math' as math;

import 'num.dart';

const double kKappa = 0.5522847498307936;

// ---------------------------------------------------------------------------
// Tiny vector path model (Lottie vertices with relative in/out tangents)
// ---------------------------------------------------------------------------

class VNode {
  VNode(this.x, this.y);
  double x, y;
  double ix = 0, iy = 0; // incoming tangent, relative to the vertex
  double ox = 0, oy = 0; // outgoing tangent, relative to the vertex
}

class VPath {
  VPath(this.nodes, this.closed);
  final List<VNode> nodes;
  final bool closed;
  int get length => nodes.length;
}

class P {
  final List<VNode> _n = <VNode>[];
  bool _closed = false;

  void m(double x, double y) {
    _n.add(VNode(x, y));
  }

  void l(double x, double y) {
    _n.add(VNode(x, y));
  }

  void c(double c1x, double c1y, double c2x, double c2y, double x, double y) {
    final VNode prev = _n.last;
    prev.ox = c1x - prev.x;
    prev.oy = c1y - prev.y;
    final VNode n = VNode(x, y);
    n.ix = c2x - x;
    n.iy = c2y - y;
    _n.add(n);
  }

  void q(double cx, double cy, double x, double y) {
    final VNode p0 = _n.last;
    c(
      p0.x + 2 / 3 * (cx - p0.x),
      p0.y + 2 / 3 * (cy - p0.y),
      x + 2 / 3 * (cx - x),
      y + 2 / 3 * (cy - y),
      x,
      y,
    );
  }

  void z() {
    if (_n.length > 1) {
      final VNode f = _n.first;
      final VNode last = _n.last;
      if ((f.x - last.x).abs() < 1e-7 && (f.y - last.y).abs() < 1e-7) {
        f.ix = last.ix;
        f.iy = last.iy;
        _n.removeLast();
      }
    }
    _closed = true;
  }

  VPath build() => VPath(List<VNode>.unmodifiable(_n), _closed);
}

void addArc(
  P p, {
  required double cx,
  required double cy,
  required double rx,
  required double ry,
  required double start,
  required double sweep,
  bool moveToStart = true,
}) {
  final int segs = math.max(1, (sweep.abs() / (math.pi / 2) - 1e-9).ceil());
  final double d = sweep / segs;
  final double k = 4 / 3 * math.tan(d / 4);
  double a0 = start;
  if (moveToStart) {
    p.m(cx + rx * math.cos(a0), cy + ry * math.sin(a0));
  }
  for (int i = 0; i < segs; i++) {
    final double a1 = a0 + d;
    final double x0 = cx + rx * math.cos(a0);
    final double y0 = cy + ry * math.sin(a0);
    final double x1 = cx + rx * math.cos(a1);
    final double y1 = cy + ry * math.sin(a1);
    p.c(
      x0 - k * rx * math.sin(a0),
      y0 + k * ry * math.cos(a0),
      x1 + k * rx * math.sin(a1),
      y1 - k * ry * math.cos(a1),
      x1,
      y1,
    );
    a0 = a1;
  }
}

VPath arcPath(double cx, double cy, double rx, double ry, double start, double sweep) {
  final P p = P();
  addArc(p, cx: cx, cy: cy, rx: rx, ry: ry, start: start, sweep: sweep);
  return p.build();
}

VPath ovalPath(double cx, double cy, double rx, double ry) {
  final P p = P();
  addArc(p, cx: cx, cy: cy, rx: rx, ry: ry, start: 0, sweep: 2 * math.pi);
  p.z();
  return p.build();
}

VPath ellipsePath(double cx, double cy, double rx, double ry) => ovalPath(cx, cy, rx, ry);

VPath rrectPath(double l, double t, double r, double b, double rad) {
  final P p = P();
  p.m(l + rad, t);
  p.l(r - rad, t);
  addArc(p, cx: r - rad, cy: t + rad, rx: rad, ry: rad, start: -math.pi / 2, sweep: math.pi / 2, moveToStart: false);
  p.l(r, b - rad);
  addArc(p, cx: r - rad, cy: b - rad, rx: rad, ry: rad, start: 0, sweep: math.pi / 2, moveToStart: false);
  p.l(l + rad, b);
  addArc(p, cx: l + rad, cy: b - rad, rx: rad, ry: rad, start: math.pi / 2, sweep: math.pi / 2, moveToStart: false);
  p.l(l, t + rad);
  addArc(p, cx: l + rad, cy: t + rad, rx: rad, ry: rad, start: math.pi, sweep: math.pi / 2, moveToStart: false);
  p.z();
  return p.build();
}

VPath rrectCenter(double cx, double cy, double w, double h, double rad) =>
    rrectPath(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2, rad);

VPath linePath(double x1, double y1, double x2, double y2) {
  final P p = P()
    ..m(x1, y1)
    ..l(x2, y2);
  return p.build();
}

VPath poly(List<List<double>> pts, {bool closed = true}) {
  final P p = P();
  p.m(pts.first[0], pts.first[1]);
  for (int i = 1; i < pts.length; i++) {
    p.l(pts[i][0], pts[i][1]);
  }
  if (closed) p.z();
  return p.build();
}

VPath quadPath(double x0, double y0, double cx, double cy, double x1, double y1) =>
    (P()
          ..m(x0, y0)
          ..q(cx, cy, x1, y1))
        .build();

VPath cubicPath(List<double> start, List<List<double>> segs) {
  final P p = P()..m(start[0], start[1]);
  for (final List<double> s in segs) {
    p.c(s[0], s[1], s[2], s[3], s[4], s[5]);
  }
  return p.build();
}

VPath ellipseArcPath(double cx, double cy, double rx, double ry, double a0, double a1, int segs) {
  final double da = (a1 - a0) / segs;
  final double k = 4 / 3 * math.tan(da / 4);
  final List<VNode> out = <VNode>[];
  for (int i = 0; i <= segs; i++) {
    final double a = a0 + da * i;
    final double x = cx + rx * math.cos(a), y = cy + ry * math.sin(a);
    final double tx = -rx * math.sin(a) * k, ty = ry * math.cos(a) * k;
    final VNode n = VNode(x, y);
    if (i > 0) {
      n.ix = -tx;
      n.iy = -ty;
    }
    if (i < segs) {
      n.ox = tx;
      n.oy = ty;
    }
    out.add(n);
  }
  return VPath(List<VNode>.unmodifiable(out), false);
}

VPath shifted(VPath p, double dx, double dy) => VPath(
  List<VNode>.unmodifiable(p.nodes.map((VNode n) {
    final VNode o = VNode(n.x + dx, n.y + dy);
    o.ix = n.ix;
    o.iy = n.iy;
    o.ox = n.ox;
    o.oy = n.oy;
    return o;
  })),
  p.closed,
);

List<List<double>> flattenPath(VPath p, {int steps = 12}) {
  final List<List<double>> out = <List<double>>[];
  final List<VNode> n = p.nodes;
  final int count = p.closed ? n.length : n.length - 1;
  out.add(<double>[n[0].x, n[0].y]);
  for (int i = 0; i < count; i++) {
    final VNode a = n[i];
    final VNode b = n[(i + 1) % n.length];
    final double c1x = a.x + a.ox, c1y = a.y + a.oy;
    final double c2x = b.x + b.ix, c2y = b.y + b.iy;
    for (int k = 1; k <= steps; k++) {
      final double t = k / steps, u = 1 - t;
      out.add(<double>[
        u * u * u * a.x + 3 * u * u * t * c1x + 3 * u * t * t * c2x + t * t * t * b.x,
        u * u * u * a.y + 3 * u * u * t * c1y + 3 * u * t * t * c2y + t * t * t * b.y,
      ]);
    }
  }
  return out;
}

List<double> boundsOf(VPath p) {
  double l = double.infinity, t = double.infinity, r = double.negativeInfinity, b = double.negativeInfinity;
  for (final List<double> q in flattenPath(p, steps: 16)) {
    if (q[0] < l) l = q[0];
    if (q[0] > r) r = q[0];
    if (q[1] < t) t = q[1];
    if (q[1] > b) b = q[1];
  }
  return <double>[l, t, r, b];
}

// Both players fill every path of a group as one combined path with the
// non-zero rule, so overlapping contours with opposite winding would punch
// holes. Every closed contour is therefore normalised to clockwise.
VPath clockwise(VPath p) {
  if (!p.closed || p.nodes.length < 3) return p;
  double area = 0;
  for (int i = 0; i < p.nodes.length; i++) {
    final VNode a = p.nodes[i], b = p.nodes[(i + 1) % p.nodes.length];
    area += a.x * b.y - b.x * a.y;
  }
  if (area >= 0) return p;
  final List<VNode> rev = <VNode>[];
  for (final VNode n in p.nodes.reversed) {
    final VNode o = VNode(n.x, n.y);
    o.ix = n.ox;
    o.iy = n.oy;
    o.ox = n.ix;
    o.oy = n.iy;
    rev.add(o);
  }
  return VPath(List<VNode>.unmodifiable(rev), true);
}

Map<String, dynamic> shapeData(VPath src) {
  final VPath p = clockwise(src);
  return <String, dynamic>{
    'i': <dynamic>[for (final VNode n in p.nodes) <num>[r1(n.ix), r1(n.iy)]],
    'o': <dynamic>[for (final VNode n in p.nodes) <num>[r1(n.ox), r1(n.oy)]],
    'v': <dynamic>[for (final VNode n in p.nodes) <num>[r2(n.x), r2(n.y)]],
    'c': p.closed,
  };
}

VPath starPath(double radius, {double inner = 0.26}) {
  final P p = P();
  final double ri = radius * inner;
  final List<List<double>> pts = <List<double>>[];
  for (int i = 0; i < 8; i++) {
    final double a = -math.pi / 2 + i * math.pi / 4;
    final double r = i.isEven ? radius : ri;
    pts.add(<double>[r * math.cos(a), r * math.sin(a)]);
  }
  p.m(pts[0][0], pts[0][1]);
  for (int i = 1; i < 8; i++) {
    p.l(pts[i][0], pts[i][1]);
  }
  p.z();
  return p.build();
}

VPath diamondPath(double r) => poly(<List<double>>[
      <double>[0, -r],
      <double>[r, 0],
      <double>[0, r],
      <double>[-r, 0],
    ]);
