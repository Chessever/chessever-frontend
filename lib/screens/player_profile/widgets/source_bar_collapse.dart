import 'dart:math' as math;

import 'package:chessever2/widgets/scroll_chrome.dart' show scrollChromeMotion;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:motor/motor.dart';

/// How open a profile's source bar is: 1 at the top of the list, where each
/// account shows its whole username, 0 once the list has scrolled on, where
/// each shows its mark and the first letters of its name. The bar stays on
/// screen either way.
///
/// The reader's own scroll moves it, pixel for pixel, never a timed
/// animation: over the first [travel] pixels of the list the bar gives up
/// its [range], and each pixel of height it gives up is taken back from the
/// list's own movement, so the games under the finger move exactly with
/// the finger while the bar folds above them. Pulled down at the top, the
/// pull opens the bar. Only a scroll that stops part-way settles the bar to
/// the nearer end, and the top of the list always opens it.
class SourceBarCollapse extends ChangeNotifier
    implements ValueListenable<double> {
  SourceBarCollapse({required TickerProvider vsync})
    : _spring = BoundedSingleMotionController(
        motion: scrollChromeMotion,
        vsync: vsync,
        initialValue: 1,
      ) {
    _spring.addListener(_onSpring);
  }

  final BoundedSingleMotionController _spring;
  bool _springing = false;
  bool _disposed = false;

  @override
  double get value => _value;
  double _value = 1;

  /// The height the bar gives up as it folds, set by the bar from its
  /// open and folded heights.
  double get range => _range;
  double _range = 0;
  set range(double value) => _range = math.max(0, value);

  /// The list's scroll across which the bar folds: four times [range], so
  /// the change can be followed, and never less than a thumb's flick.
  double get travel => math.max(_range * 4, 48);

  /// Off (a screen reader is navigating), the bar stays open.
  bool get enabled => _enabled;
  bool _enabled = true;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (!value) {
      _stopSpring();
      _set(1);
    }
  }

  /// Reduced motion: a scroll that stops part-way snaps the bar instead of
  /// springing it. The finger still moves it.
  bool reduceMotion = false;

  /// How close to its top a list counts as at its top.
  static const double topSlack = 4;

  /// Bars on screen (see [SourceBarCarry]). With none, scrolls are ignored.
  int _bars = 0;

  /// The list the owed correction belongs to, and the correction, applied in
  /// the bar's own layout before the list lays out ([_flush]).
  ScrollPosition? _list;
  double _owed = 0;

  /// The way the reader's last scroll went: 1 down the list, -1 up.
  int _direction = 0;

  void _set(double next) {
    final v = next.clamp(0.0, 1.0);
    if ((v - _value).abs() < 1e-6) return;
    _value = v;
    notifyListeners();
  }

  void _onSpring() {
    if (_springing) _set(_spring.value);
  }

  void _stopSpring() {
    _springing = false;
    if (_spring.isAnimating) _spring.stop(canceled: true);
  }

  void _settle(double target) {
    if (_value == target) {
      _stopSpring();
      return;
    }
    if (reduceMotion) {
      _stopSpring();
      _set(target);
      return;
    }
    _springing = true;
    _spring.animateTo(target, from: _value);
  }

  /// Opens the bar for a list that starts at its top (another source picked).
  void open() => _settle(1);

  void _owe(ScrollPosition list, double by) {
    if (!identical(list, _list)) {
      _list = list;
      _owed = 0;
    }
    _owed += by;
  }

  /// One scroll notification of the outermost vertical list under the bar.
  @visibleForTesting
  void handle(ScrollNotification notification, ScrollPosition list) {
    if (_bars == 0 || !_enabled || _range <= 0) return;
    if (!identical(list, _list)) {
      _list = list;
      _owed = 0;
    }
    final m = notification.metrics;
    final top = m.minScrollExtent;
    // Where the list lays out this frame, with what is already owed to it.
    final at = m.pixels + _owed;
    final k = _range / travel;
    final band = top + travel - _range;
    switch (notification) {
      case ScrollStartNotification():
        _stopSpring();
        _direction = 0;
      case ScrollUpdateNotification(:final scrollDelta?) when scrollDelta != 0:
        _direction = scrollDelta > 0 ? 1 : -1;
        if (at < top - 0.5) {
          // Pulled past the top (iOS): the pull opens the bar, the list held
          // at its top, so the games come down with the finger.
          if (scrollDelta < 0 && _value < 1) {
            final give = math.min(top - at, (1 - _value) * _range);
            _owe(list, give);
            _set(_value + give / _range);
          }
        } else if (scrollDelta > 0) {
          final from = at - scrollDelta;
          // The rubber band easing back from past the top is not the reader.
          if (_value > 0 && from >= top - 0.5 && from < band) {
            final fold = math.min(
              math.min(scrollDelta * k, _value * _range),
              at - top,
            );
            if (fold > 0) {
              _owe(list, -fold);
              _set(_value - fold / _range);
            }
          }
        } else if (_value < 1 && at < band) {
          final give = math.min(-scrollDelta * k, (1 - _value) * _range);
          _owe(list, give);
          _set(_value + give / _range);
        }
      case OverscrollNotification(:final overscroll):
        _direction = overscroll > 0 ? 1 : -1;
        // Pulled against the top (Android): the list cannot move, the bar
        // opens by the pull.
        if (overscroll < 0 && _value < 1 && m.pixels <= top + 0.5) {
          final give = math.min(-overscroll, (1 - _value) * _range);
          _set(_value + give / _range);
        }
      case ScrollEndNotification():
        if (at <= top + topSlack && _direction <= 0) {
          _settle(1);
        } else if (_value > 0 && _value < 1) {
          _settle(at <= top + topSlack || _value >= .5 ? 1 : 0);
        }
      default:
        break;
    }
  }

  /// Gives the list what it is owed. Run from the bar's layout, which comes
  /// before the list's in the frame: a fling restarts from the corrected
  /// offset instead of overwriting it.
  void _flush() {
    final list = _list;
    final by = _owed;
    _owed = 0;
    if (list == null || by == 0 || !list.hasPixels) return;
    if (list.context.notificationContext == null) return;
    final pixels = list.pixels;
    final top = list.minScrollExtent;
    // Folding never takes the list above its first row; opening only brings
    // a list pulled past its top back to it.
    final applied = by < 0
        ? math.max(by, math.min(0.0, top - pixels))
        : pixels < top
        ? math.min(by, top - pixels)
        : by;
    if (applied.abs() > 0.01) list.correctBy(applied);
  }

  @override
  void dispose() {
    _disposed = true;
    _spring
      ..removeListener(_onSpring)
      ..dispose();
    super.dispose();
  }
}

/// Feeds [controller] the scrolls of the outermost vertical list in [child].
/// A horizontal scroll (the profile's pages) or a list nested in another
/// never moves the bar.
class SourceBarScrollRegion extends StatefulWidget {
  const SourceBarScrollRegion({
    super.key,
    required this.controller,
    required this.child,
  });

  final SourceBarCollapse controller;
  final Widget child;

  @override
  State<SourceBarScrollRegion> createState() => _SourceBarScrollRegionState();
}

class _SourceBarScrollRegionState extends State<SourceBarScrollRegion> {
  Expando<bool> _nested = Expando<bool>('sourceBarNested');

  @override
  void didUpdateWidget(SourceBarScrollRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _nested = Expando<bool>('sourceBarNested');
    }
  }

  bool _isNested(ScrollableState scrollable) {
    final known = _nested[scrollable];
    if (known != null) return known;
    final region = context;
    var nested = false;
    scrollable.context.visitAncestorElements((element) {
      if (element == region) return false;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is ScrollableState &&
            axisDirectionToAxis(state.widget.axisDirection) == Axis.vertical) {
          nested = true;
          return false;
        }
      }
      return true;
    });
    _nested[scrollable] = nested;
    return nested;
  }

  @override
  Widget build(BuildContext context) {
    widget.controller
      ..reduceMotion = MediaQuery.disableAnimationsOf(context)
      ..enabled = !MediaQuery.accessibleNavigationOf(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis != Axis.vertical) return false;
        final scrollable = notification.context
            ?.findAncestorStateOfType<ScrollableState>();
        if (scrollable == null || _isNested(scrollable)) return false;
        widget.controller.handle(notification, scrollable.position);
        return false;
      },
      child: widget.child,
    );
  }
}

/// Wraps the bar: marks it on screen for [controller], and gives the list
/// the bar's change in height in the bar's own layout, so the games hold
/// under the finger while the bar folds.
class SourceBarCarry extends SingleChildRenderObjectWidget {
  const SourceBarCarry({
    super.key,
    required this.controller,
    required Widget super.child,
  });

  final SourceBarCollapse controller;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderSourceBarCarry(controller);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSourceBarCarry renderObject,
  ) {
    renderObject.controller = controller;
  }
}

/// The render object of [SourceBarCarry].
class RenderSourceBarCarry extends RenderProxyBox {
  RenderSourceBarCarry(this._controller);

  SourceBarCollapse _controller;
  set controller(SourceBarCollapse value) {
    if (identical(value, _controller)) return;
    if (attached) _leave();
    _controller = value;
    if (attached) _join();
  }

  void _join() {
    _controller._bars++;
    _controller.addListener(markNeedsLayout);
  }

  void _leave() {
    if (_controller._disposed) return;
    _controller._bars--;
    _controller.removeListener(markNeedsLayout);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _join();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  @override
  void performLayout() {
    if (!_controller._disposed) _controller._flush();
    super.performLayout();
  }
}
