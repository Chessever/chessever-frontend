import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Representative compact and expanded window sizes. Layouts depend on the
// available logical space, without relying on a particular device model.
const _duoOuter = Size(466, 678);
const _duoInnerLandscape = Size(951, 669);
const _duoInnerPortrait = Size(669, 951);

void main() {
  group('ResponsiveHelper on iPhone Duo', () {
    test('the outer display is a phone', () {
      ResponsiveHelper.initFromSize(_duoOuter);
      expect(ResponsiveHelper.isPhone, isTrue);
      expect(ResponsiveHelper.isPortrait, isTrue);
    });

    test('the inner display is a tablet in both orientations', () {
      ResponsiveHelper.initFromSize(_duoInnerLandscape);
      expect(ResponsiveHelper.isTablet, isTrue);
      expect(ResponsiveHelper.isLandscape, isTrue);

      ResponsiveHelper.initFromSize(_duoInnerPortrait);
      expect(ResponsiveHelper.isTablet, isTrue);
      expect(ResponsiveHelper.isPortrait, isTrue);
    });

    test('the inner display stays a tablet with the side column removed', () {
      ResponsiveHelper.initFromSize(Size(_duoInnerLandscape.width - 80, 669));
      expect(ResponsiveHelper.isTablet, isTrue);
    });

    test('half of the inner display in Split View is a phone', () {
      ResponsiveHelper.initFromSize(const Size(475, 669));
      expect(ResponsiveHelper.isPhone, isTrue);
    });

    test('a tall narrow window keeps compact navigation', () {
      ResponsiveHelper.initFromSize(const Size(500, 1300));
      expect(ResponsiveHelper.isPhone, isTrue);
    });

    test('column count respects local pane width including gaps', () {
      expect(ResponsiveHelper.columnsForWidth(270), 1);
      expect(ResponsiveHelper.columnsForWidth(575), 1);
      expect(ResponsiveHelper.columnsForWidth(576), 2);
      expect(ResponsiveHelper.columnsForWidth(871), 2);
      expect(ResponsiveHelper.columnsForWidth(872), 3);
      expect(ResponsiveHelper.columnsForWidth(2000), 3);
    });
  });

  group('resolveWindowFold', () {
    WindowFold? resolve(
      Size size, {
      List<DisplayFeature> features = const [],
    }) => resolveWindowFold(windowSize: size, displayFeatures: features);

    test('a reported horizontal hinge retains its occluded area', () {
      final fold = resolve(
        _duoInnerPortrait,
        features: const [
          DisplayFeature(
            bounds: Rect.fromLTRB(0, 465, 669, 485),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureHalfOpened,
          ),
        ],
      )!;
      expect(fold.axis, Axis.horizontal);
      expect(fold.bounds.top, 465);
      expect(fold.bounds.height, 20);
      expect(fold.leadingExtentFrom(0), isNull);
      expect(fold.trailingStart, isNull);
    });

    test('window dimensions alone never invent a hinge', () {
      expect(resolve(_duoInnerLandscape), isNull);
      expect(resolve(_duoInnerPortrait), isNull);
      expect(resolve(_duoOuter), isNull, reason: 'outer display');
      expect(resolve(const Size(475, 669)), isNull, reason: 'Split View');
      expect(resolve(const Size(956, 440)), isNull, reason: 'Pro Max');
      expect(resolve(const Size(1180, 820)), isNull, reason: 'iPad');
      expect(resolve(const Size(744, 1133)), isNull, reason: 'mini');
    });

    test('a reported hinge wins and keeps its width', () {
      final fold = resolve(
        const Size(840, 700),
        features: const [
          DisplayFeature(
            bounds: Rect.fromLTRB(410, 0, 430, 700),
            type: DisplayFeatureType.hinge,
            state: DisplayFeatureState.postureHalfOpened,
          ),
        ],
      )!;
      expect(fold.axis, Axis.vertical);
      expect(fold.reported, isTrue);
      expect(fold.trailingStart, 430 + WindowFold.clearance);
    });

    test('a camera cutout is not a fold', () {
      expect(
        resolve(
          const Size(840, 700),
          features: const [
            DisplayFeature(
              bounds: Rect.fromLTRB(400, 0, 440, 30),
              type: DisplayFeatureType.cutout,
              state: DisplayFeatureState.unknown,
            ),
          ],
        ),
        isNull,
      );
    });
  });
}
