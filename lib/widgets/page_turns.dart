import 'package:flutter/widgets.dart';

/// Turns a [PageView] from a button that stands on its page.
///
/// A second tap on such a button lands on the page while it moves, and a
/// finger on a moving [PageView] stops it: it fell back to the page it was
/// leaving, so a double tap on Continue did nothing. [shield] goes around the
/// [PageView] and lets no touch through until the page has turned.
class PageTurns {
  final _turning = ValueNotifier(false);
  bool _disposed = false;

  Future<void> to(
    PageController pages,
    int page, {
    required Duration duration,
    required Curve curve,
  }) async {
    _turning.value = true;
    try {
      await pages.animateToPage(page, duration: duration, curve: curve);
    } finally {
      if (!_disposed) _turning.value = false;
    }
  }

  Widget shield({required Widget child}) => ValueListenableBuilder(
    valueListenable: _turning,
    builder: (context, turning, child) =>
        AbsorbPointer(absorbing: turning, child: child),
    child: child,
  );

  void dispose() {
    _disposed = true;
    _turning.dispose();
  }
}
