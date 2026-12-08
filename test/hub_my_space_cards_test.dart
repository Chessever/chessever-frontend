import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/hub_context_art.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Set to a directory to write each card, in both themes and both widths,
/// as a PNG.
const _previewDir = String.fromEnvironment('HUB_PREVIEW_DIR');

/// My Space's four hub cards, as the page words them.
const _cards = <HubScene, (String, String)>{
  HubScene.myGames: ('My Games', 'Games you played'),
  HubScene.repertoire: ('Repertoire', 'Your openings'),
  HubScene.myPrep: ('Prep', 'Profiles and players'),
  HubScene.library: ('Library', 'Your databases'),
};

/// The dark tile's ink and the paper tile's ground the drawings are made on.
const _ink = [0x0C, 0x0C, 0x0E];
const _paper = [0xEA, 0xF2, 0xF2];

List<int> _rgb(ByteData data, int width, int x, int y) => [
  for (var c = 0; c < 3; c++) data.getUint8((y * width + x) * 4 + c),
];

Matcher _near(List<int> rgb, int levels) => predicate<List<int>>(
  (px) => [
    for (var c = 0; c < 3; c++) (px[c] - rgb[c]).abs() <= levels,
  ].every((ok) => ok),
  'within $levels levels of $rgb',
);

Future<(ui.Image, ByteData)> _pixels(String asset) async {
  final bytes = await rootBundle.load(asset);
  final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
  final frame = await codec.getNextFrame();
  codec.dispose();
  final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return (frame.image, data!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('InterDisplay');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(
        File(
          'assets/fonts/Inter-$weight.otf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await loader.load();
  });

  test('each card ships a dark and a light drawing at 768 x 512, on the '
      "tile's own ground", () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final scene in _cards.keys) {
      for (final asset in [
        HubSceneBackdrop.darkAsset(scene),
        HubSceneBackdrop.lightAsset(scene),
      ]) {
        expect(manifest.listAssets(), contains(asset));
        final (image, data) = await _pixels(asset);
        expect([image.width, image.height], [768, 512], reason: asset);
        // The label's corner is the tile's own ground (ink in dark, paper
        // in light), so no edge shows where a whole-row tile's picture ends.
        final light = asset == HubSceneBackdrop.lightAsset(scene);
        for (final (x, y) in [(4, 4), (4, 507), (120, 300), (240, 480)]) {
          expect(
            _rgb(data, image.width, x, y),
            _near(light ? _paper : _ink, light ? 0 : 3),
            reason: '$asset ($x, $y)',
          );
        }
        image.dispose();
      }
    }
  });

  for (final light in [false, true]) {
    for (final width in [160.0, 173.0, 358.0, 720.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('My Space cards at $width, $scale text, '
            '${light ? 'light' : 'dark'}', (tester) async {
          tester.view.physicalSize = Size(width > 393 ? width : 393, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          var taps = 0;
          double? titleOffset;
          for (final MapEntry(key: scene, value: (title, caption))
              in _cards.entries) {
            await tester.pumpWidget(
              MaterialApp(
                theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
                home: Builder(
                  builder: (context) {
                    ResponsiveHelper.init(context);
                    return MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(scale)),
                      child: Material(
                        child: Center(
                          child: OverflowBox(
                            maxWidth: width,
                            minWidth: width,
                            child: RepaintBoundary(
                              key: const ValueKey('capture'),
                              child: HubTile(
                                title: title,
                                caption: caption,
                                artwork: HubSeatedSceneBackdrop(scene: scene),
                                onTap: () => taps++,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
            final image = tester.widget<Image>(find.byType(Image));
            final asset = light
                ? HubSceneBackdrop.lightAsset(scene)
                : HubSceneBackdrop.darkAsset(scene);
            // Each theme shows its own drawing: never the dark one on paper.
            expect(
              ((image.image as ResizeImage).imageProvider as AssetImage)
                  .assetName,
              asset,
            );
            await tester.runAsync(
              () => precacheImage(
                image.image,
                tester.element(find.byType(Image)),
              ),
            );
            await tester.pump();
            final tile = tester.getRect(find.byType(HubTile));
            if (scale == 1) expect(tile.height, closeTo(108.sp, .01));
            // The four cards set their titles on one line.
            final offset = tester.getRect(find.text(title)).top - tile.top;
            if (titleOffset != null) {
              expect(offset, closeTo(titleOffset, .01));
            }
            titleOffset = offset;

            // The picture keeps a paired tile's proportions on the card's
            // right at either width, drawn as Discovery draws its own: no
            // painted floor, no key, nothing dimmed.
            final picture = tester.getRect(find.byType(Image));
            final box = tester.getRect(find.byType(HubSeatedSceneBackdrop));
            expect(picture.right, closeTo(box.right, .01));
            expect(picture.top, closeTo(box.top, .01));
            expect(picture.height, closeTo(box.height, .01));
            expect(
              picture.width,
              closeTo(
                math.min(
                  box.width,
                  box.height * HubSeatedSceneBackdrop.pairedAspect,
                ),
                .01,
              ),
            );
            Finder inArt(Type type) => find.descendant(
              of: find.byType(HubSeatedSceneBackdrop),
              matching: find.byType(type),
            );
            expect(inArt(ColorFiltered), findsNothing);
            expect(inArt(CustomPaint), findsNothing);
            // The light picture is drawn in Discovery's light tones, so the
            // light tile shows it as drawn, as it shows Discovery's.
            expect(inArt(ShaderMask), findsNothing);
            expect(
              HubSeatedSceneBackdrop(scene: scene),
              isA<HubPaperArtwork>(),
            );

            final paragraph = tester.renderObject<RenderParagraph>(
              find.text(caption),
            );
            expect(tester.widget<Text>(find.text(caption)).maxLines, 1);
            expect(paragraph.didExceedMaxLines, isFalse);
            final words = [
              tester.getRect(find.text(title)),
              tester.getRect(find.text(caption)),
            ];
            for (final rect in words) {
              expect(tile.deflate(1).contains(rect.topLeft), isTrue);
              expect(tile.deflate(1).contains(rect.bottomRight), isTrue);
            }

            expect(tester.takeException(), isNull);

            if (_previewDir.isNotEmpty && (width == 173 || width == 358)) {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('capture')),
              );
              await tester.runAsync(() async {
                final capture = await boundary.toImage(pixelRatio: 3);
                final bytes = await capture.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                capture.dispose();
                await Directory(_previewDir).create(recursive: true);
                await File(
                  '$_previewDir/${scene.name}_${width.toInt()}_'
                  '${light ? 'light' : 'dark'}${scale == 1 ? '' : '_x2'}.png',
                ).writeAsBytes(bytes!.buffer.asUint8List());
              });
            }
            // Every card remains a working native navigation control.
            await tester.tap(find.byType(HubTile));
            await tester.pump(const Duration(milliseconds: 300));
          }
          expect(taps, _cards.length);
        });
      }
    }
  }
}
