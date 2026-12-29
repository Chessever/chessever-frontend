// ignore_for_file: prefer_interpolation_to_compose_strings
// Contract checks and contact sheets for one trophy family, drawn with
// package:lottie.
//
// Run with:
//   flutter test tool/trophy_art/render_test.dart --dart-define=FAMILY=classic
//
// Build the family first:
//   dart run tool/trophy_art/build.dart classic

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Canvas, Color, Offset, Paint, Rect;

import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart' as lottie;
import 'art.dart';
import 'registry.dart';

const Color kDarkBg = Color(0xFF0C0C0E);
const double kW = 240, kH = 280;
const int kOp = 255;
const String kFamily = String.fromEnvironment('FAMILY', defaultValue: 'classic');

late Directory gRoot;
late Directory gShots;
late List<TrophyArt> gArts;

class LoadedArt {
  LoadedArt(this.art, this.bytes, this.json, this.comp);
  final TrophyArt art;
  final Uint8List bytes;
  final Map<String, dynamic> json;
  final lottie.LottieComposition comp;
}

Directory _root() => Directory('build/trophy_art');

LoadedArt loadArt(TrophyArt art) {
  final File f = File(gRoot.path + '/out/' + art.key + '.json');
  expect(f.existsSync(), isTrue, reason: 'Missing ' + f.path + '. Run: dart run tool/trophy_art/build.dart ' + kFamily);
  final Uint8List bytes = f.readAsBytesSync();
  final Map<String, dynamic> json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final lottie.LottieComposition comp = lottie.LottieComposition.parseJsonBytes(bytes);
  return LoadedArt(art, bytes, json, comp);
}

class Frame {
  Frame(this.image, this.width, this.height, this.rgba);
  final ui.Image image;
  final int width, height;
  final Uint8List rgba;
}

Future<Frame> _finish(ui.Picture pic, int w, int h) async {
  final ui.Image img = await pic.toImage(w, h);
  pic.dispose();
  final ByteData? bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Frame(img, w, h, bd!.buffer.asUint8List());
}

Future<Frame> renderComp(
  lottie.LottieComposition comp,
  double frame, {
  double logicalW = kW,
  double logicalH = kH,
  double scale = 1,
  Color? background,
}) async {
  final int w = (logicalW * scale).round(), h = (logicalH * scale).round();
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec);
  canvas.scale(scale);
  if (background != null) {
    canvas.drawRect(Rect.fromLTWH(0, 0, logicalW, logicalH), Paint()..color = background);
  }
  final lottie.LottieDrawable d = lottie.LottieDrawable(comp, frameRate: lottie.FrameRate.max);
  d.setProgress(frame / kOp);
  d.draw(canvas, Rect.fromLTWH(0, 0, logicalW, logicalH), fit: BoxFit.fill);
  return _finish(rec.endRecording(), w, h);
}

Future<Frame> renderArt(
  LoadedArt art,
  double frame, {
  double logicalW = kW,
  double logicalH = kH,
  double scale = 1,
  Color? background,
}) =>
    renderComp(art.comp, frame, logicalW: logicalW, logicalH: logicalH, scale: scale, background: background);

double meanAbsDiff(Frame a, Frame b) {
  if (a.width != b.width || a.height != b.height) return double.infinity;
  final Uint8List x = a.rgba, y = b.rgba;
  int sum = 0;
  for (int i = 0; i < x.length; i++) {
    final int d = x[i] - y[i];
    sum += d < 0 ? -d : d;
  }
  return sum / x.length;
}

Future<void> writePng(String name, ui.Image image) async {
  final ByteData? png = await image.toByteData(format: ui.ImageByteFormat.png);
  File(gShots.path + '/' + name).writeAsBytesSync(png!.buffer.asUint8List());
}

Future<void> composeAndSave({
  required String name,
  required int width,
  required int height,
  required List<(ui.Image, double, double)> cells,
}) async {
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec);
  canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = kDarkBg);
  for (final (ui.Image img, double x, double y) in cells) {
    canvas.drawImage(img, Offset(x, y), Paint());
    img.dispose();
  }
  final Frame out = await _finish(rec.endRecording(), width, height);
  await writePng(name, out.image);
  out.image.dispose();
}

// ---------------------------------------------------------------------------
// File contract
// ---------------------------------------------------------------------------
void checkContract(LoadedArt la) {
  final String key = la.art.key;
  final Map<String, dynamic> j = la.json;
  expect(j['w'], 240, reason: key + ' width');
  expect(j['h'], 280, reason: key + ' height');
  expect(j['fr'], 60, reason: key + ' fps');
  expect(j['ip'], 0, reason: key + ' ip');
  expect(j['op'], kOp, reason: key + ' op');
  expect(j['ddd'], 0, reason: key + ' ddd');
  final dynamic assets = j['assets'];
  expect(assets == null || (assets is List && assets.isEmpty), isTrue, reason: key + ' assets must be empty');
  expect(j['fonts'], isNull, reason: key + ' no fonts');
  expect(j['chars'], isNull, reason: key + ' no chars');

  final List<dynamic> markers = j['markers'] as List<dynamic>;
  final Map<String, List<num>> spans = <String, List<num>>{};
  for (final dynamic m in markers) {
    final Map<String, dynamic> mm = m as Map<String, dynamic>;
    spans[mm['cm'] as String] = <num>[mm['tm'] as num, mm['dr'] as num];
  }
  expect(spans.keys.toSet(), <String>{'glint', 'celebrate', 'turn'}, reason: key + ' marker names');
  expect(spans['glint'], <num>[0, 60], reason: key + ' glint span');
  expect(spans['celebrate'], <num>[61, 72], reason: key + ' celebrate span');
  expect(spans['turn'], <num>[134, 120], reason: key + ' turn span');

  final Map<String, lottie.Marker> lm = <String, lottie.Marker>{
    for (final lottie.Marker m in la.comp.markers) m.name: m,
  };
  expect(lm.keys.toSet(), <String>{'glint', 'celebrate', 'turn'}, reason: key + ' parsed markers');
  expect(lm['glint']!.startFrame, 0);
  expect(lm['glint']!.durationFrames, 60);
  expect(lm['celebrate']!.startFrame, 61);
  expect(lm['celebrate']!.durationFrames, 72);
  expect(lm['turn']!.startFrame, 134);
  expect(lm['turn']!.durationFrames, 120);
  expect(la.comp.warnings, isEmpty, reason: key + ' lottie warnings: ' + la.comp.warnings.toString());

  final Set<String> allowedShapes = <String>{'sh', 'el', 'rc', 'fl', 'st', 'gf', 'gs', 'gr', 'tr'};
  final Set<String> forbiddenShapes = <String>{'tm', 'mm', 'rp', 'sr', 'op', 'zz'};
  bool sawLayer = false;
  int turnAnimatedTracks = 0;

  void walk(dynamic node, String path) {
    if (node is Map<String, dynamic>) {
      if (node['ty'] is int && node.containsKey('ind')) {
        sawLayer = true;
        final int ty = node['ty'] as int;
        expect(ty == 3 || ty == 4, isTrue, reason: key + ': only shape and null layers at ' + path);
        expect(node['ef'], isNull, reason: key + ': no effects at ' + path);
        expect(node['sy'], isNull, reason: key + ': no layer styles at ' + path);
        expect(node['ddd'] == null || node['ddd'] == 0, isTrue, reason: key + ': no 3D at ' + path);
      }
      if (node['ty'] is String) {
        final String ty = node['ty'] as String;
        if (ty != 'tr') {
          expect(forbiddenShapes.contains(ty), isFalse, reason: key + ': forbidden shape type ' + ty + ' at ' + path);
          expect(allowedShapes.contains(ty), isTrue, reason: key + ': unexpected shape type ' + ty + ' at ' + path);
        }
      }
      if (node.containsKey('k') && node['x'] != null) {
        expect(node['x'], '', reason: key + ': no expressions at ' + path);
      }
      if (node['hasMask'] == true) {
        final List<dynamic> ms = node['masksProperties'] as List<dynamic>;
        expect(ms, isNotEmpty, reason: key + ': mask list at ' + path);
        for (final dynamic m in ms) {
          final Map<String, dynamic> mm = m as Map<String, dynamic>;
          expect(mm['mode'], anyOf('a', 's'), reason: key + ': simple add/sub mask only at ' + path);
          expect(mm['inv'], false, reason: key + ': no inverted masks at ' + path);
          expect(mm['pt'], isNotNull, reason: key + ': mask path at ' + path);
        }
      }
      if (node['a'] == 1 && node['k'] is List) {
        final List<dynamic> ks = node['k'] as List<dynamic>;
        num lastT = -1;
        bool inTurn = false;
        for (final dynamic k in ks) {
          final Map<String, dynamic> km = k as Map<String, dynamic>;
          expect(km['t'], isA<num>(), reason: key + ': keyframe time at ' + path);
          final num t = km['t'] as num;
          expect(t > lastT, isTrue, reason: key + ': ascending keyframes at ' + path);
          lastT = t;
          if (t >= 134 && t <= 254) inTurn = true;
          final dynamic s = km['s'];
          if (s is List && s.isNotEmpty && s.first is Map) {
            final Map<String, dynamic> shape = s.first as Map<String, dynamic>;
            expect((shape['v'] is List) && (shape['i'] is List) && (shape['o'] is List), isTrue, reason: key + ': path keyframe at ' + path);
            final int n = (shape['v'] as List<dynamic>).length;
            for (final dynamic kk in ks) {
              final dynamic ss = (kk as Map<String, dynamic>)['s'];
              expect(ss is List && ss.isNotEmpty && ss.first is Map, isTrue, reason: key + ': path track stays path at ' + path);
              final Map<String, dynamic> sh = ss.first as Map<String, dynamic>;
              expect((sh['v'] as List<dynamic>).length, n, reason: key + ': vertex count constant at ' + path);
              expect((sh['i'] as List<dynamic>).length, n, reason: key + ': in-tangent count constant at ' + path);
              expect((sh['o'] as List<dynamic>).length, n, reason: key + ': out-tangent count constant at ' + path);
            }
          }
        }
        if (inTurn) turnAnimatedTracks++;
      }
      node.forEach((String k, dynamic v) => walk(v, path + '.' + k));
    } else if (node is List) {
      for (int i = 0; i < node.length; i++) {
        walk(node[i], path + '[' + i.toString() + ']');
      }
    }
  }

  walk(j, r'$');
  expect(sawLayer, isTrue, reason: key + ': has layers');
  expect(turnAnimatedTracks, greaterThan(0), reason: key + ': turn must animate the object');
  expect(la.bytes.length, lessThan(110 * 1024), reason: key + ': raw JSON must be under 110 KB');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    gRoot = _root();
    gShots = Directory(gRoot.path + '/shots');
    if (!gShots.existsSync()) gShots.createSync(recursive: true);
    gArts = artForFamily(kFamily);
  });

  test('file contract for family ' + kFamily, () async {
    if (gArts.isEmpty) {
      // ignore: avoid_print
      print('Family ' + kFamily + ' has no art yet.');
      return;
    }
    for (final TrophyArt art in gArts) {
      final LoadedArt la = loadArt(art);
      checkContract(la);
      final int gz = gzip.encode(la.bytes).length;
      // ignore: avoid_print
      print('SIZE ' + art.key + ': raw ' + (la.bytes.length / 1024).toStringAsFixed(1) + ' KB (' + la.bytes.length.toString() + ' B), gzip ' + (gz / 1024).toStringAsFixed(1) + ' KB');
    }
  });

  test('rest pose is identical at 0, 60, 61, 133 and 194', () async {
    if (gArts.isEmpty) return;
    for (final TrophyArt art in gArts) {
      final LoadedArt la = loadArt(art);
      final Frame ref = await renderArt(la, 0, background: kDarkBg);
      for (final double f in const <double>[60, 61, 133, 194]) {
        final Frame cur = await renderArt(la, f, background: kDarkBg);
        final double diff = meanAbsDiff(ref, cur);
        // ignore: avoid_print
        print('REST ' + art.key + ' frame ' + f.toString() + ': diff ' + diff.toStringAsFixed(4));
        expect(diff, lessThanOrEqualTo(0.05), reason: art.key + ' frame ' + f.toString() + ' differs from rest (' + diff.toString() + ')');
        cur.image.dispose();
      }
      ref.image.dispose();
    }
  });

  test('write sheet, turn and motion shots', () async {
    if (gArts.isEmpty) return;
    final List<LoadedArt> loaded = <LoadedArt>[for (final TrophyArt a in gArts) loadArt(a)];

    // Sheet: each art at 3x plus a 48 px wide row, on #0C0C0E.
    const double pad = 24, gap = 16, rowGap = 24;
    const int bigW = 720, bigH = 840, smallW = 48, smallH = 56;
    final int sheetW = (pad * 2 + loaded.length * bigW + (loaded.length - 1) * gap).round();
    final int sheetH = (pad * 2 + bigH + rowGap + smallH).round();
    final List<(ui.Image, double, double)> sheetCells = <(ui.Image, double, double)>[];
    for (int i = 0; i < loaded.length; i++) {
      final double x = pad + (i * (bigW + gap)).toDouble();
      final Frame big = await renderArt(loaded[i], 194, scale: 3);
      sheetCells.add((big.image, x, pad));
      final Frame small = await renderArt(loaded[i], 194, logicalW: 48, logicalH: 56, scale: 1);
      sheetCells.add((small.image, x + (bigW - smallW) / 2, pad + bigH + rowGap));
    }
    await composeAndSave(name: kFamily + '-sheet.png', width: sheetW, height: sheetH, cells: sheetCells);

    // Turn: -35, -17, 0, 17, 35 degrees.
    const List<double> angles = <double>[-35, -17, 0, 17, 35];
    final List<double> turnFrames = <double>[
      for (final double a in angles) 134 + (a + 35) / 70 * 120,
    ];
    const int tCellW = 480, tCellH = 560, tGap = 12, tPad = 16;
    final int turnW = (tPad * 2 + turnFrames.length * tCellW + (turnFrames.length - 1) * tGap).round();
    final int turnH = (tPad * 2 + loaded.length * tCellH + (loaded.length - 1) * tGap).round();
    final List<(ui.Image, double, double)> turnCells = <(ui.Image, double, double)>[];
    for (int a = 0; a < loaded.length; a++) {
      final double y = tPad + (a * (tCellH + tGap)).toDouble();
      for (int i = 0; i < turnFrames.length; i++) {
        final Frame f = await renderArt(loaded[a], turnFrames[i], scale: 2);
        turnCells.add((f.image, tPad + (i * (tCellW + tGap)).toDouble(), y));
      }
    }
    await composeAndSave(name: kFamily + '-turn.png', width: turnW, height: turnH, cells: turnCells);

    // Motion: glint mid frame 30, celebrate mid frame 82.
    const List<double> motionFrames = <double>[30, 82];
    const int mCellW = 480, mCellH = 560, mGap = 12, mPad = 16;
    final int motionW = (mPad * 2 + motionFrames.length * mCellW + (motionFrames.length - 1) * mGap).round();
    final int motionH = (mPad * 2 + loaded.length * mCellH + (loaded.length - 1) * mGap).round();
    final List<(ui.Image, double, double)> motionCells = <(ui.Image, double, double)>[];
    for (int a = 0; a < loaded.length; a++) {
      final double y = mPad + (a * (mCellH + mGap)).toDouble();
      for (int i = 0; i < motionFrames.length; i++) {
        final Frame f = await renderArt(loaded[a], motionFrames[i], scale: 2);
        motionCells.add((f.image, mPad + (i * (mCellW + mGap)).toDouble(), y));
      }
    }
    await composeAndSave(name: kFamily + '-motion.png', width: motionW, height: motionH, cells: motionCells);
  });

  test('classic matches the original cup and medal renders', () async {
    if (kFamily != 'classic') return;
    final File cupRefFile = File(gRoot.path + '/../cup/out/cup-gold.json');
    final File medalRefFile = File(gRoot.path + '/../medal/out/medal-gold.json');
    if (!cupRefFile.existsSync() || !medalRefFile.existsSync()) {
      // ignore: avoid_print
      print('Reference renders not found next to events; skipping visual comparison.');
      return;
    }
    final lottie.LottieComposition cupRef = lottie.LottieComposition.parseJsonBytes(cupRefFile.readAsBytesSync());
    final lottie.LottieComposition medalRef = lottie.LottieComposition.parseJsonBytes(medalRefFile.readAsBytesSync());
    final LoadedArt cupNew = loadArt(gArts.firstWhere((TrophyArt a) => a.key == 'cup-gold'));
    final LoadedArt medalNew = loadArt(gArts.firstWhere((TrophyArt a) => a.key == 'medal-gold'));

    Future<void> compare(String label, lottie.LottieComposition ref, double refFrame, lottie.LottieComposition cur, double curFrame) async {
      final Frame a = await renderComp(ref, refFrame, background: kDarkBg);
      final Frame b = await renderComp(cur, curFrame, background: kDarkBg);
      final double diff = meanAbsDiff(a, b);
      // ignore: avoid_print
      print('COMPARE ' + label + ' (ref ' + refFrame.toString() + ' vs new ' + curFrame.toString() + '): diff ' + diff.toStringAsFixed(4));
      expect(diff, lessThan(1.0), reason: label + ' differs from reference (' + diff.toString() + ')');
      a.image.dispose();
      b.image.dispose();
    }

    // Cup shares the timeline: compare the same frames.
    await compare('cup rest', cupRef, 194, cupNew.comp, 194);
    for (final double f in const <double>[134, 164, 194, 224, 254]) {
      await compare('cup turn ' + f.toString(), cupRef, f, cupNew.comp, f);
    }
    for (final double f in const <double>[10, 30, 50]) {
      await compare('cup glint ' + f.toString(), cupRef, f, cupNew.comp, f);
    }
    for (final double f in const <double>[68, 75, 82, 92]) {
      await compare('cup celebrate ' + f.toString(), cupRef, f, cupNew.comp, f);
    }

    // Medal reference used the old order: turn 0..120, glint 121..181,
    // celebrate 182..254. Map old frames to the new shared timeline.
    await compare('medal rest', medalRef, 60, medalNew.comp, 194);
    const List<double> oldTurn = <double>[0, 30, 60, 90, 120];
    const List<double> newTurn = <double>[134, 164, 194, 224, 254];
    for (int i = 0; i < oldTurn.length; i++) {
      await compare('medal turn ' + oldTurn[i].toString(), medalRef, oldTurn[i], medalNew.comp, newTurn[i]);
    }
    for (final double f in const <double>[136, 151, 166]) {
      await compare('medal glint ' + f.toString(), medalRef, f, medalNew.comp, f - 121);
    }
    for (final double f in const <double>[191, 203, 214]) {
      await compare('medal celebrate ' + f.toString(), medalRef, f, medalNew.comp, f - 121);
    }
  });
}
