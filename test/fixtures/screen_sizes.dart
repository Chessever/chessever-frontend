import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The two widths every main screen must open at: a phone and a tablet (which
/// is also the unfolded iPhone Duo).
class DuoWindowCase {
  const DuoWindowCase(this.name, this.size, {required this.unfolded});

  final String name;
  final Size size;
  final bool unfolded;

  bool get landscape => size.width > size.height;
}

const duoWindowCases = <DuoWindowCase>[
  DuoWindowCase('phone', Size(393, 852), unfolded: false),
  DuoWindowCase('tablet', Size(820, 1180), unfolded: true),
];

/// Conservative safe-edge fixtures in both landscape directions. These are
/// stress inputs, not a prediction of the native device's reported insets.
/// Preserve an open keyboard while updating the physical window and safe area.
void applyDuoWindow(
  WidgetTester tester,
  DuoWindowCase window, {
  bool mirrorInsets = false,
}) {
  final dpr = tester.view.devicePixelRatio;
  final keyboardOpen = tester.view.viewInsets.bottom > 0;
  final left = window.landscape ? (mirrorInsets ? 20.0 : 62.0) : 0.0;
  final right = window.landscape ? (mirrorInsets ? 62.0 : 20.0) : 0.0;
  final top = window.landscape ? 0.0 : 59.0;
  final bottom = window.landscape ? 21.0 : 34.0;
  tester.view
    ..physicalSize = window.size * dpr
    ..viewPadding = FakeViewPadding(
      left: left * dpr,
      right: right * dpr,
      top: top * dpr,
      bottom: bottom * dpr,
    )
    ..padding = FakeViewPadding(
      left: left * dpr,
      right: right * dpr,
      top: top * dpr,
      bottom: keyboardOpen ? 0 : bottom * dpr,
    );
}
