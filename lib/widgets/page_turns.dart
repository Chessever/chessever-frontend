import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Turns a [PageView] from a button that stands on its page.
///
/// A second tap on such a button lands on the page while it moves, and a
/// finger on a moving [PageView] stops it: it fell back to the page it was
/// leaving, so a double tap on Continue did nothing. [shield] goes around the
/// [PageView] and lets no touch through until the page has turned.
class PageTurns {
  bool _turning = false;

  Future<void> to(
    PageController pages,
    int page, {
    required Duration duration,
    required Curve curve,
  }) async {
    _turning = true;
    try {
      await pages.animateToPage(page, duration: duration, curve: curve);
    } finally {
      _turning = false;
    }
  }

  Widget shield({required Widget child}) =>
      _TurnShield(turns: this, child: child);
}

/// An [AbsorbPointer] that asks at each touch. Told by a rebuild, it stood up
/// one frame late, and the second tap of a quick pair came before it.
class _TurnShield extends SingleChildRenderObjectWidget {
  const _TurnShield({required this.turns, required super.child});

  final PageTurns turns;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTurnShield(turns);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderTurnShield renderObject,
  ) => renderObject.turns = turns;
}

class _RenderTurnShield extends RenderProxyBox {
  _RenderTurnShield(this.turns);

  PageTurns turns;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      turns._turning
      ? size.contains(position)
      : super.hitTest(result, position: position);
}
