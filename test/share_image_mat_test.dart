import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessever2/screens/chessboard/widgets/share_game_card_overlay.dart';
import 'package:chessever2/screens/chessboard/widgets/share_image_mat.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:screenshot/screenshot.dart';

/// Set SHARE_MAT_PNG_DIR to keep the rendered exports for a look.
final String? _pngDir = Platform.environment['SHARE_MAT_PNG_DIR'];

Future<void> _loadInter() async {
  final loader = FontLoader('InterDisplay');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Inter-$weight.otf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

double _contrast(Color ink, Color ground) {
  final fg = Color.alphaBlend(ink, ground).computeLuminance();
  final bg = ground.computeLuminance();
  return (math.max(fg, bg) + 0.05) / (math.min(fg, bg) + 0.05);
}

/// Pumps the share overlay for a finished draw, in [theme].
Future<void> _pumpOverlay(WidgetTester tester, ThemeData theme) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        key: UniqueKey(),
        theme: theme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return ShareGameCardOverlay(
              boardSettings: const ChessboardSettings(),
              positionFen: '8/8/4k3/8/8/4K3/8/8 w - - 0 60',
              lastMove: null,
              pgn: '1. e4 e5 *',
              moveSans: const ['e4', 'e5'],
              whitePlayerName: 'Carlsen, Magnus',
              blackPlayerName: 'Nakamura, Hikaru',
              whitePlayerElo: '2831',
              blackPlayerElo: '2802',
              whitePlayerTitle: 'GM',
              blackPlayerTitle: 'GM',
              whitePlayerClock: '1:57:00',
              blackPlayerClock: '1:55:00',
              tournamentName: 'Norway Chess 2026',
              roundInfo: 'Round 4',
              currentMoveIndex: 1,
              evaluation: 0.0,
              mate: 0,
              isFlipped: false,
              gameStatus: GameStatus.draw,
              isAtGameEnd: true,
              onClose: () {},
              shareUrl: 'https://chessever.com/g/abc123',
              gameId: 'test',
            );
          },
        ),
      ),
    ),
  );
  // Real time for the asset images (the mark, the pieces) to decode, with a
  // frame after each wait so they paint.
  for (var i = 0; i < 25; i++) {
    await tester.runAsync(() async {
      for (final element
          in find.byType(Image, skipOffstage: false).evaluate()) {
        await precacheImage((element.widget as Image).image, element);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Raster {
  _Raster(this.width, this.height, this.rgba);
  final int width;
  final int height;
  final ByteData rgba;

  Color at(int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(
      rgba.getUint8(i + 3),
      rgba.getUint8(i),
      rgba.getUint8(i + 1),
      rgba.getUint8(i + 2),
    );
  }
}

Future<_Raster> _snapshot(
  WidgetTester tester,
  Finder boundary, {
  required double pixelRatio,
  String? pngName,
}) async {
  final render = tester.renderObject<RenderRepaintBoundary>(boundary);
  return (await tester.runAsync(() async {
    final image = await render.toImage(pixelRatio: pixelRatio);
    final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final dir = _pngDir;
    if (dir != null && pngName != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(dir).createSync(recursive: true);
      File('$dir/$pngName.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
    final raster = _Raster(image.width, image.height, raw!);
    image.dispose();
    return raster;
  }))!;
}

/// The ink box of every pixel in [region] that differs from [ground].
Rect? _inkBox(_Raster r, Rect region, Color ground, {int tolerance = 40}) {
  var minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
  for (var y = region.top.toInt(); y < region.bottom.toInt(); y++) {
    for (var x = region.left.toInt(); x < region.right.toInt(); x++) {
      final c = r.at(x, y);
      final d =
          ((c.r - ground.r).abs() +
              (c.g - ground.g).abs() +
              (c.b - ground.b).abs()) *
          255;
      if (d < tolerance) continue;
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }
  }
  if (maxX < 0) return null;
  return Rect.fromLTRB(
    minX.toDouble(),
    minY.toDouble(),
    maxX + 1.0,
    maxY + 1.0,
  );
}

void main() {
  setUpAll(_loadInter);

  for (final (name, theme, colors) in [
    ('dark', AppTheme.darkTheme, AppColors.dark),
    ('light', AppTheme.lightTheme, AppColors.light),
  ]) {
    testWidgets('$name: the export mounts the card on a mat with the mark', (
      tester,
    ) async {
      await _pumpOverlay(tester, theme);

      final shot = find.byType(Screenshot);
      expect(shot, findsOneWidget, reason: 'only the export has a mat');
      final mat = find.descendant(
        of: shot,
        matching: find.byType(ShareImageMat),
      );
      expect(mat, findsOneWidget);
      // The preview on screen carries no mark.
      expect(find.byType(ShareImageMark), findsOneWidget);
      expect(find.text(kShareImageMatAddress), findsOneWidget);

      // The mark is the published asset, bare: no box, shadow or glow.
      final markImage = tester.widget<Image>(
        find.descendant(
          of: find.byType(ShareImageMark),
          matching: find.byType(Image),
        ),
      );
      expect((markImage.image as AssetImage).assetName, PngAsset.chesseverMark);
      expect(
        find.descendant(
          of: find.byType(ShareImageMark),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox ||
                w is ColoredBox ||
                w is PhysicalModel ||
                w is Material,
          ),
        ),
        findsNothing,
      );

      // The card itself is outside the mark's reach: the mark sits wholly
      // below the card's frame, inside the mat, and centred under it.
      final card = find.descendant(
        of: mat,
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_ShareCard',
        ),
      );
      final cardRect = tester.getRect(card);
      final matRect = tester.getRect(mat);
      final markRect = tester.getRect(find.byType(ShareImageMark));
      expect(markRect.top, greaterThanOrEqualTo(cardRect.bottom + 8.w));
      expect(markRect.bottom, lessThanOrEqualTo(matRect.bottom - 12.w));
      expect(markRect.center.dx, closeTo(cardRect.center.dx, 0.01));
      // The export grows about 22dp at the bottom (in the export's own
      // scaled units); the other edges keep their 16.
      expect(cardRect.top - matRect.top, closeTo(16.w, 0.01));
      expect(
        (matRect.bottom - cardRect.bottom - 16.w) / 1.w,
        inInclusiveRange(18.0, 26.0),
      );

      // The address reads at AA on the mat in both editions.
      final address = tester.widget<Text>(find.text(kShareImageMatAddress));
      expect(
        _contrast(address.style!.color!, colors.background),
        greaterThanOrEqualTo(4.5),
      );

      // Render the export as it is shared (3x) and check the pixels.
      final raster = await _snapshot(
        tester,
        find.descendant(of: shot, matching: find.byType(RepaintBoundary)).first,
        pixelRatio: 3,
        pngName: 'share_export_$name',
      );
      final scale = raster.width / matRect.width;
      Rect px(Rect r) => Rect.fromLTRB(
        (r.left - matRect.left) * scale,
        (r.top - matRect.top) * scale,
        (r.right - matRect.left) * scale,
        (r.bottom - matRect.top) * scale,
      );

      // Above the mark row, between the card and the mark: bare mat, no
      // glow or shadow bleeding out of the mark.
      final markPx = px(markRect);
      final band = Rect.fromLTRB(
        markPx.left - 12 * scale,
        markPx.top - 6 * scale,
        markPx.right + 12 * scale,
        markPx.top - 1,
      );
      expect(_inkBox(raster, band, colors.background, tolerance: 6), isNull);

      // The mark's own ink and the address's ink, measured apart.
      final logoRect = tester.getRect(
        find.descendant(
          of: find.byType(ShareImageMark),
          matching: find.byType(Image),
        ),
      );
      final textRect = tester.getRect(find.text(kShareImageMatAddress));
      final logoInk = _inkBox(
        raster,
        px(logoRect).inflate(2),
        colors.background,
      )!;
      final textInk = _inkBox(
        raster,
        px(textRect).inflate(3 * scale),
        colors.background,
      )!;

      // The logo paints in its brand colours: real cyan inside it.
      var cyan = 0;
      for (var y = logoInk.top.toInt(); y < logoInk.bottom; y++) {
        for (var x = logoInk.left.toInt(); x < logoInk.right; x++) {
          final c = raster.at(x, y);
          if ((c.b * 255) > 180 && (c.r * 255) < 80 && (c.g * 255) > 140) {
            cyan++;
          }
        }
      }
      expect(cyan, greaterThan(logoInk.width * logoInk.height * 0.4));

      // Mark and address share one vertical middle (within half a dp).
      expect(
        (logoInk.center.dy - textInk.center.dy).abs() / scale,
        lessThanOrEqualTo(0.5),
        reason: 'logo ink ${logoInk.center.dy}, text ink ${textInk.center.dy}',
      );
      // And the unit (logo left to text right) is centred on the card.
      final unitCentre = (logoInk.left + textInk.right) / 2;
      expect(
        (unitCentre - px(cardRect).center.dx).abs() / scale,
        lessThanOrEqualTo(0.5),
      );
    });
  }
}
