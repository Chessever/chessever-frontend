import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Carries a vertical drag past an inner scrollable's edge onto the enclosing
/// vertical scrollable. Use clamping physics on the inner scrollable so it
/// reports the unused drag as overscroll.
class ScrollDragHandoff extends StatefulWidget {
  const ScrollDragHandoff({
    required this.child,
    this.enabled = true,
    this.leadingEdgeOnly = false,
    super.key,
  });

  final bool enabled;
  final bool leadingEdgeOnly;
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
    final outer = _outer;
    if (outer == null ||
        !outer.mounted ||
        !outer.position.physics.shouldAcceptUserOffset(outer.position)) {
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
