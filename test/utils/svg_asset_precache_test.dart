import 'dart:io';

import 'package:chessever2/utils/svg_asset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Home first-frame marks are a subset of the precached set', () {
    for (final asset in SvgAsset.homeFirstFrameAssets) {
      expect(SvgAsset.allAssets, contains(asset));
      expect(File(asset).existsSync(), isTrue, reason: asset);
    }
  });

  test("the dock's marks are precached before Home", () {
    expect(
      SvgAsset.homeFirstFrameAssets,
      containsAll([
        SvgAsset.eventsNavIcon,
        SvgAsset.botvinnikNavIcon,
        SvgAsset.feedNavIcon,
        SvgAsset.searchIcon,
      ]),
    );
  });
}
