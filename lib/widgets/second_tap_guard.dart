import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps the second half of a double tap off whatever the first half put
/// under the finger.
///
/// A popup (sheet, dialog, menu) takes touches from the moment it is pushed
/// and lets them through from the moment it is popped. So a double tap on a
/// locked event opened the paywall and closed it again, and one on "Apply
/// Filters" opened the player that stood behind the button. Pages need no
/// guard: they keep their own touches while they slide.
///
/// Goes around the app, with [observer] on its navigator.
class SecondTapGuard extends SingleChildRenderObjectWidget {
  const SecondTapGuard({super.key, required super.child});

  static final NavigatorObserver observer = _PopupObserver();

  /// How long after the change a tap still counts as the second half.
  static const _pair = Duration(milliseconds: 400);

  static Offset? _lastUp;
  static Timer? _changed;

  static void _popupChanged() {
    _changed?.cancel();
    _changed = Timer(_pair, () => _changed = null);
  }

  static bool _isSecondHalf(Offset at) =>
      _changed != null &&
      _lastUp != null &&
      (at - _lastUp!).distance < kTouchSlop * 2;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSecondTapGuard();
}

class _PopupObserver extends NavigatorObserver {
  void _note(Route<dynamic> route) {
    if (route is PopupRoute) SecondTapGuard._popupChanged();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _note(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _note(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _note(route);
}

class _RenderSecondTapGuard extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (SecondTapGuard._isSecondHalf(localToGlobal(position))) return true;
    final hit = super.hitTest(result, position: position);
    if (hit) result.add(BoxHitTestEntry(this, position));
    return hit;
  }

  /// Called before the gestures of the same touch are, so a tap that opens a
  /// popup has left its place here by then.
  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerUpEvent) SecondTapGuard._lastUp = event.position;
  }
}
