import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Carries a vertical drag past an inner scrollable's edge onto the enclosing
/// vertical scrollable, or onto [target] when the scrollable that should go on
/// with the drag sits beside the inner one. Use clamping physics on the inner
/// scrollable so it reports the unused drag as overscroll, with an
/// [AlwaysScrollableScrollPhysics] parent when its content can fit: a
/// scrollable with nowhere to go otherwise takes no drag at all.
class ScrollDragHandoff extends StatefulWidget {
  const ScrollDragHandoff({
    required this.child,
    this.enabled = true,
    this.leadingEdgeOnly = false,
    this.target,
    super.key,
  });

  final bool enabled;
  final bool leadingEdgeOnly;

  /// The scrollable that goes on with the drag, in place of the enclosing
  /// one. Asked once per drag, when the inner scrollable first has no use for
  /// it. It takes the drag only while it can move the way the finger pushes,
  /// so a list the finger is not on never bounces.
  final ScrollableState? Function()? target;
  final Widget child;

  @override
  State<ScrollDragHandoff> createState() => _ScrollDragHandoffState();
}

class _ScrollDragHandoffState extends State<ScrollDragHandoff> {
  ScrollableState? _outer;
  Drag? _outerDrag;
  ScrollHoldController? _innerHold;
  VelocityTracker? _velocity;
  int? _pointer;
  ScrollableState? _target;
  bool _targetAsked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _outer = Scrollable.maybeOf(context, axis: Axis.vertical);
  }

  @override
  void dispose() {
    // The enclosing Scrollable owns its drag activity's disposal. Avoid
    // calling back into that ancestor while its subtree is being removed.
    _outerDrag = null;
    _innerHold = null;
    super.dispose();
  }

  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _target = null;
    _targetAsked = false;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _velocity?.addPosition(event.timeStamp, event.position);
    _outerDrag?.update(
      DragUpdateDetails(
        sourceTimeStamp: event.timeStamp,
        delta: Offset(0, event.delta.dy),
        primaryDelta: event.delta.dy,
        globalPosition: event.position,
        localPosition: event.localPosition,
      ),
    );
  }

  void _pointerEnd(PointerEvent event, {bool cancelled = false}) {
    if (event.pointer != _pointer) return;
    _velocity?.addPosition(event.timeStamp, event.position);
    final drag = _outerDrag;
    _outerDrag = null;
    if (cancelled) {
      drag?.cancel();
    } else {
      final speed = (_velocity?.getVelocity().pixelsPerSecond.dy ?? 0).clamp(
        -4000.0,
        4000.0,
      );
      drag?.end(
        DragEndDetails(
          velocity: Velocity(pixelsPerSecond: Offset(0, speed)),
          primaryVelocity: speed,
        ),
      );
    }
    _innerHold?.cancel();
    _innerHold = null;
    _pointer = null;
    _velocity = null;
  }

  bool _handoff(ScrollNotification notification) {
    if (!widget.enabled ||
        notification.depth != 0 ||
        notification is! OverscrollNotification ||
        notification.metrics.axis != Axis.vertical ||
        notification.dragDetails == null ||
        (widget.leadingEdgeOnly && notification.overscroll > 0) ||
        _outerDrag != null ||
        _pointer == null) {
      return false;
    }
    final beside = widget.target;
    if (beside != null && !_targetAsked) {
      _targetAsked = true;
      _target = beside();
    }
    final outer = beside == null ? _outer : _target;
    if (outer == null ||
        !outer.mounted ||
        !outer.position.hasContentDimensions ||
        !outer.position.physics.shouldAcceptUserOffset(outer.position)) {
      return false;
    }
    if (beside != null &&
        (notification.overscroll > 0
                ? outer.position.extentAfter
                : outer.position.extentBefore) <=
            0) {
      return false;
    }
    final details = notification.dragDetails!;
    final remainder = -notification.overscroll;
    _outerDrag = outer.position.drag(
      DragStartDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        globalPosition: details.globalPosition - Offset(0, remainder),
        localPosition: details.localPosition - Offset(0, remainder),
      ),
      () => _outerDrag = null,
    );
    // Cancel the inner recognizer's scroll activity. Its Scrollable clears
    // its drag reference, and the raw pointer listener continues the SAME
    // gesture on the outer position until release or cancellation.
    final from = notification.context;
    final inner = from == null ? null : Scrollable.maybeOf(from);
    if (inner != null && !identical(inner, outer)) {
      _innerHold = inner.position.hold(() => _innerHold = null);
    }
    _outerDrag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0, remainder),
        primaryDelta: remainder,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
    return false;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _pointerDown,
    onPointerMove: _pointerMove,
    onPointerUp: _pointerEnd,
    onPointerCancel: (event) => _pointerEnd(event, cancelled: true),
    child: NotificationListener<ScrollNotification>(
      onNotification: _handoff,
      child: widget.child,
    ),
  );
}

/// The vertical scrollable on screen under [root], for a
/// [ScrollDragHandoff.target] beside the drag's own scrollable. Paged content
/// can keep a neighbouring page laid out off to the side, so the scrollable
/// sharing the most width with [root] is the one being read. Nothing inside a
/// vertical scrollable is a candidate.
ScrollableState? visibleVerticalScrollableIn(BuildContext root) {
  Rect? boundsOf(RenderObject? object) =>
      object is RenderBox && object.attached && object.hasSize
      ? MatrixUtils.transformRect(
          object.getTransformTo(null),
          Offset.zero & object.size,
        )
      : null;
  final bounds = boundsOf(root.findRenderObject());
  if (bounds == null) return null;
  ScrollableState? found;
  var foundWidth = 0.0;
  void visit(Element element) {
    final state = element is StatefulElement ? element.state : null;
    if (state is ScrollableState &&
        axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
      final rect = boundsOf(element.findRenderObject());
      if (rect != null) {
        final shared =
            math.min(rect.right, bounds.right) -
            math.max(rect.left, bounds.left);
        if (shared > foundWidth) {
          found = state;
          foundWidth = shared;
        }
      }
      return;
    }
    element.visitChildElements(visit);
  }

  root.visitChildElements(visit);
  return found;
}

/// Stops a list at its top edge and reports the rest of the drag as
/// overscroll, so a [ScrollDragHandoff] around it can pass a pull-down at the
/// top on to the page above. The other edge keeps the platform's behaviour
/// (a bounce on iOS).
class LeadingEdgeClampingScrollPhysics extends ScrollPhysics {
  const LeadingEdgeClampingScrollPhysics({super.parent});

  @override
  LeadingEdgeClampingScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      LeadingEdgeClampingScrollPhysics(parent: buildParent(ancestor));

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    final min = position.minScrollExtent;
    // Further past the top than it already is.
    if (value < position.pixels && position.pixels <= min) {
      return value - position.pixels;
    }
    // Reaching the top edge from inside the content.
    if (value < min && min < position.pixels) return value - min;
    return super.applyBoundaryConditions(position, value);
  }
}
