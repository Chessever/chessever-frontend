import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:sprung/sprung.dart';

/// Continuous scroll metrics derived from [ItemPositionsListener] positions.
@immutable
class PositionedListScrollMetrics {
  const PositionedListScrollMetrics({
    required this.canScroll,
    required this.progress,
    required this.visibleItems,
    required this.lastItemExtent,
  });

  static const PositionedListScrollMetrics empty = PositionedListScrollMetrics(
    canScroll: false,
    progress: 0.0,
    visibleItems: 1.0,
    lastItemExtent: 0.2,
  );

  final bool canScroll;
  final double progress;
  final double visibleItems;
  final double lastItemExtent;
}

/// Computes C0-continuous, strictly monotonic scroll metrics using
/// `above / (above + below)` across heterogeneous item heights.
PositionedListScrollMetrics computePositionedListScrollMetrics(
  Iterable<ItemPosition> positions,
  int itemCount,
) {
  if (itemCount <= 0) return PositionedListScrollMetrics.empty;

  ItemPosition? first;
  ItemPosition? last;
  for (final position in positions) {
    if (position.index < 0) continue;
    if (first == null || position.index < first.index) first = position;
    if (last == null || position.index > last.index) last = position;
  }
  if (first == null || last == null) return PositionedListScrollMetrics.empty;

  final n = math.max(itemCount, last.index + 1);
  const double eps = 1e-3;
  final canScroll =
      first.index > 0 ||
      last.index < n - 1 ||
      first.itemLeadingEdge < -eps ||
      last.itemTrailingEdge > 1.0 + eps;

  final firstExtent = first.itemTrailingEdge - first.itemLeadingEdge;
  final firstHiddenAbove = firstExtent > 1e-6
      ? (-first.itemLeadingEdge / firstExtent).clamp(0.0, 1.0)
      : (first.itemLeadingEdge < 0.0 ? 1.0 : 0.0);

  final lastExtent = last.itemTrailingEdge - last.itemLeadingEdge;
  final lastHiddenBelow = lastExtent > 1e-6
      ? ((last.itemTrailingEdge - 1.0) / lastExtent).clamp(0.0, 1.0)
      : (last.itemTrailingEdge > 1.0 ? 1.0 : 0.0);

  final above = first.index + firstHiddenAbove;
  final below = (n - 1 - last.index) + lastHiddenBelow;
  final span = above + below;
  final progress = (!canScroll || span <= 1e-6)
      ? 0.0
      : (above / span).clamp(0.0, 1.0);
  final visibleItems = (n - above - below).clamp(1.0, n.toDouble());
  final clampedLastExtent = lastExtent.isFinite && lastExtent > 0
      ? lastExtent.clamp(0.05, 0.95)
      : 0.2;

  return PositionedListScrollMetrics(
    canScroll: canScroll,
    progress: progress,
    visibleItems: visibleItems,
    lastItemExtent: clampedLastExtent,
  );
}

/// Maps normalized drag [progress] to an anchor-safe `(index, alignment)` pair
/// for [ItemScrollController.jumpTo], keeping `0.0 <= alignment <= 1.0`.
({int index, double alignment}) computePositionedListDragTarget({
  required double progress,
  required int itemCount,
  required double visibleItems,
  required double lastItemExtent,
}) {
  if (itemCount <= 1) return (index: 0, alignment: 0.0);

  final p = progress.clamp(0.0, 1.0);
  final estVisible = visibleItems.clamp(1.0, itemCount.toDouble());
  final estItemExtent = (1.0 / estVisible).clamp(0.02, 0.95);
  final scrollableItems = math.max(0.0, itemCount - estVisible);

  if (p <= 0.001 || scrollableItems <= 0.01) {
    return (index: 0, alignment: 0.0);
  }
  if (p >= 0.999) {
    return (
      index: itemCount - 1,
      alignment: (1.0 - lastItemExtent.clamp(0.05, 0.95)).clamp(0.0, 1.0),
    );
  }

  final topFloat = p * scrollableItems;
  final targetIndex = topFloat.ceil().clamp(0, itemCount - 1);
  final targetAlignment = ((targetIndex - topFloat) * estItemExtent).clamp(
    0.0,
    1.0,
  );
  return (index: targetIndex, alignment: targetAlignment);
}

/// Returns a stable thumb height for [trackHeight] and [itemCount].
/// Short tracks let the floor win so `clamp` never throws (CHESSEVER-1Q9).
double computePositionedListThumbHeight(double trackHeight, int itemCount) {
  if (trackHeight <= 0) return 0.0;
  final minThumb = math.min(40.0, trackHeight);
  final maxThumb = math.max(trackHeight * 0.30, minThumb);
  final targetFraction = (6.0 / math.max(6, itemCount)).clamp(0.08, 0.30);
  return (trackHeight * targetFraction).clamp(minThumb, maxThumb).toDouble();
}

/// A custom scrollbar widget that works with ScrollablePositionedList
/// by tracking item positions continuously with zero setState on scroll.
class PositionedListScrollbar extends StatefulWidget {
  final Widget child;
  final ItemPositionsListener itemPositionsListener;
  final ItemScrollController itemScrollController;
  final int itemCount;
  final double thumbWidth;
  final Color? thumbColor;
  final Color? trackColor;
  final double? trackBorderRadius;
  final Duration fadeDuration;
  final EdgeInsets? padding;

  const PositionedListScrollbar({
    super.key,
    required this.child,
    required this.itemPositionsListener,
    required this.itemScrollController,
    required this.itemCount,
    this.thumbWidth = 4.0,
    this.thumbColor,
    this.trackColor,
    this.trackBorderRadius,
    this.fadeDuration = const Duration(milliseconds: 200),
    this.padding,
  });

  @override
  State<PositionedListScrollbar> createState() =>
      _PositionedListScrollbarState();
}

class _PositionedListScrollbarState extends State<PositionedListScrollbar> {
  double _scrollProgress = 0.0;
  PositionedListScrollMetrics _lastMetrics = PositionedListScrollMetrics.empty;

  final ValueNotifier<double> _thumb = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> _visible = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _dragging = ValueNotifier<bool>(false);

  double _dragGrabOffset = 0.0;
  double _dragVisibleItems = 1.0;
  double _dragLastItemExtent = 0.2;
  int? _lastJumpIndex;
  double? _lastJumpAlignment;

  @override
  void initState() {
    super.initState();
    widget.itemPositionsListener.itemPositions.addListener(_updateScrollbar);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollbar());
  }

  @override
  void didUpdateWidget(PositionedListScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final was = oldWidget.itemPositionsListener.itemPositions;
    final now = widget.itemPositionsListener.itemPositions;
    if (!identical(was, now)) {
      was.removeListener(_updateScrollbar);
      now.addListener(_updateScrollbar);
    }
    if (!identical(was, now) || oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollbar());
    }
  }

  @override
  void dispose() {
    widget.itemPositionsListener.itemPositions.removeListener(_updateScrollbar);
    _thumb.dispose();
    _visible.dispose();
    _dragging.dispose();
    super.dispose();
  }

  void _updateScrollbar() {
    if (!mounted) return;
    final metrics = computePositionedListScrollMetrics(
      widget.itemPositionsListener.itemPositions.value,
      widget.itemCount,
    );
    _lastMetrics = metrics;
    _scrollProgress = metrics.progress;
    if (_visible.value != metrics.canScroll) {
      _visible.value = metrics.canScroll;
    }
    if (!_dragging.value && (_thumb.value - _scrollProgress).abs() > 1e-6) {
      _thumb.value = _scrollProgress;
    }
  }

  void _handleDragStart(
    DragStartDetails details,
    double trackHeight,
    double thumbHeight,
  ) {
    final maxThumbOffset = math.max(0.0, trackHeight - thumbHeight);
    if (widget.itemCount <= 1 || !_visible.value || maxThumbOffset <= 1e-6) {
      return;
    }

    HapticFeedback.mediumImpact();

    final localY = details.localPosition.dy;
    final thumbTop = _thumb.value * maxThumbOffset;
    final touchedThumb = localY >= thumbTop && localY <= thumbTop + thumbHeight;
    _dragGrabOffset = touchedThumb ? (localY - thumbTop) : (thumbHeight / 2.0);
    _dragVisibleItems = _lastMetrics.visibleItems;
    _dragLastItemExtent = _lastMetrics.lastItemExtent;
    _lastJumpIndex = null;
    _lastJumpAlignment = null;
    _dragging.value = true;

    if (!touchedThumb) {
      _handleDragUpdate(localY, trackHeight, thumbHeight);
    }
  }

  void _handleDragUpdate(
    double localY,
    double trackHeight,
    double thumbHeight,
  ) {
    final maxThumbOffset = math.max(0.0, trackHeight - thumbHeight);
    if (!_dragging.value || widget.itemCount <= 1 || maxThumbOffset <= 1e-6) {
      return;
    }

    final progress = ((localY - _dragGrabOffset) / maxThumbOffset).clamp(
      0.0,
      1.0,
    );
    _thumb.value = progress;

    if (!widget.itemScrollController.isAttached) return;
    final target = computePositionedListDragTarget(
      progress: progress,
      itemCount: widget.itemCount,
      visibleItems: _dragVisibleItems,
      lastItemExtent: _dragLastItemExtent,
    );
    if (target.index == _lastJumpIndex &&
        _lastJumpAlignment != null &&
        (target.alignment - _lastJumpAlignment!).abs() < 0.005) {
      return;
    }
    _lastJumpIndex = target.index;
    _lastJumpAlignment = target.alignment;
    widget.itemScrollController.jumpTo(
      index: target.index,
      alignment: target.alignment,
    );
  }

  void _handleDragEnd() {
    if (!_dragging.value) return;
    HapticFeedback.lightImpact();
    _dragging.value = false;
    _lastJumpIndex = null;
    _lastJumpAlignment = null;
    _updateScrollbar();
  }

  @override
  Widget build(BuildContext context) {
    const double tapAreaWidth = 28.0;

    return Stack(
      children: [
        widget.child,
        Positioned(
          right: 0,
          top: widget.padding?.top ?? 0,
          bottom: widget.padding?.bottom ?? 0,
          width: tapAreaWidth,
          child: RepaintBoundary(
            child: ValueListenableBuilder<bool>(
              valueListenable: _visible,
              builder: (context, visible, child) => IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1.0 : 0.0,
                  duration: widget.fadeDuration,
                  curve: Curves.easeOut,
                  child: child,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final trackHeight = constraints.maxHeight;
                  final thumbHeight = computePositionedListThumbHeight(
                    trackHeight,
                    widget.itemCount,
                  );
                  final maxThumbOffset = math.max(
                    0.0,
                    trackHeight - thumbHeight,
                  );
                  return GestureDetector(
                    onVerticalDragStart: (details) =>
                        _handleDragStart(details, trackHeight, thumbHeight),
                    onVerticalDragUpdate: (details) => _handleDragUpdate(
                      details.localPosition.dy,
                      trackHeight,
                      thumbHeight,
                    ),
                    onVerticalDragEnd: (_) => _handleDragEnd(),
                    onVerticalDragCancel: _handleDragEnd,
                    behavior: HitTestBehavior.opaque,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: (widget.padding?.right ?? 0) + 2,
                        ),
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _dragging,
                          builder: (context, isDragging, _) => _ScrollbarThumb(
                            progress: _thumb,
                            trackHeight: trackHeight,
                            thumbHeight: thumbHeight,
                            maxThumbOffset: maxThumbOffset,
                            thumbWidth: widget.thumbWidth,
                            // A draggable thumb: cyan is ~1.7:1 on paper, so
                            // light draws it in accent-text teal.
                            thumbColor:
                                widget.thumbColor ??
                                (!isDragging
                                    ? context.colors.textPrimary.withValues(
                                        alpha: 0.3,
                                      )
                                    : context.isLightTheme
                                    ? context.colors.accentText
                                    : kPrimaryColor),
                            trackColor:
                                widget.trackColor ??
                                context.colors.surfaceRecessed.withValues(
                                  alpha: isDragging ? 0.3 : 0,
                                ),
                            trackBorderRadius: widget.trackBorderRadius ?? 8.0,
                            isDragging: isDragging,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ScrollbarThumb extends StatelessWidget {
  final ValueListenable<double> progress;
  final double trackHeight;
  final double thumbHeight;
  final double maxThumbOffset;
  final double thumbWidth;
  final Color thumbColor;
  final Color trackColor;
  final double trackBorderRadius;
  final bool isDragging;

  const _ScrollbarThumb({
    required this.progress,
    required this.trackHeight,
    required this.thumbHeight,
    required this.maxThumbOffset,
    required this.thumbWidth,
    required this.thumbColor,
    required this.trackColor,
    required this.trackBorderRadius,
    required this.isDragging,
  });

  static final Curve _dynamicCurve = Sprung.custom(
    damping: 20,
    stiffness: 180,
  );

  @override
  Widget build(BuildContext context) {
    final activeThumbWidth = isDragging ? thumbWidth * 2.5 : thumbWidth;
    final activeThumbColor = isDragging
        ? thumbColor.withValues(alpha: 1.0)
        : thumbColor;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: _dynamicCurve,
      width: activeThumbWidth,
      height: trackHeight,
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(trackBorderRadius),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (context, p, thumb) => Transform.translate(
                offset: Offset(0, maxThumbOffset * p),
                child: thumb,
              ),
              child: RepaintBoundary(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: _dynamicCurve,
                  width: activeThumbWidth,
                  height: thumbHeight,
                  decoration: BoxDecoration(
                    color: activeThumbColor,
                    borderRadius: BorderRadius.circular(trackBorderRadius),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
