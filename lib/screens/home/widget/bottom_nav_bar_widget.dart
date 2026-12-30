import 'package:chessever2/services/discovery_dots/discovery_dots_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/discovery_dot.dart';
import 'package:chessever2/widgets/press_spring.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A phone navigation target: the section's mark alone, large, in a slot
/// that answers anywhere in its column.
///
/// The whole slot is the target, from the dock's top edge down through the
/// strip under it to the screen's edge ([bottomInset]). A press anywhere in
/// it takes the mark down under the finger ([PressSpring]); letting go
/// springs it back with a little overshoot, and a tab change ticks the
/// selection haptic. The name is announced, never drawn: the marks carry
/// the dock, and Profile is the reader's own avatar.
///
/// The mark keeps one size where the dock leaves whole as the reader reads
/// on. On Feed the dock draws in instead: the mark is drawn at its full
/// [iconSide] and scaled by [markScale] where it is composited, so nothing
/// inside it (a photo's cache, the dot on its shoulder) changes size under
/// it, and nothing here is built again as the dock moves.
class BottomNavBarWidget extends StatefulWidget {
  const BottomNavBarWidget({
    required this.isSelected,
    required this.onTap,
    required this.glyph,
    required this.title,
    required this.width,
    this.bottomInset = 0,
    this.markScale,
    this.semanticsValue,
    this.onLongPress,
    this.dotId,
    this.demoPressed,
    super.key,
  });

  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// The slot's mark, drawn in the ink it is handed at the size it is
  /// handed.
  final Widget Function(Color ink, double side) glyph;

  /// The section's name, for assistive technology.
  final String title;

  /// The slot's width, where the dock does not lay the slot out itself.
  final double width;

  /// The strip under the dock, to the screen's edge, which the slot takes
  /// into its own hit area instead of leaving it dead under the marks.
  final double bottomInset;

  /// How large the mark is drawn, of [iconSide]: 1 on the full dock, less
  /// as Feed's dock draws in. Null keeps it at 1.
  final ValueListenable<double>? markScale;

  /// Extra state read after the name ("Unread Inbox messages" on Profile).
  final String? semanticsValue;

  /// Discovery-dot anchor id, so the admin console can point at this tab.
  final String? dotId;

  /// Presses the slot with no finger ([PressSpring.pressed]), so the mark
  /// dips about its own centre exactly as under a touch. Only the Learn
  /// page's live demos pass it.
  final ValueListenable<bool>? demoPressed;

  /// The mark's side: square on every phone (`20.h` by `20.w` went 15 by 18
  /// on short ones).
  static double get iconSide => 28.ic.clamp(26.0, 30.0);

  /// How far a press takes the mark down.
  static const pressedScale = 0.86;

  /// The full dock's height above the strip under it.
  static const barHeight = 56.0;

  @override
  State<BottomNavBarWidget> createState() => _BottomNavBarWidgetState();
}

class _BottomNavBarWidgetState extends State<BottomNavBarWidget> {
  void _tap() {
    HapticFeedbackService.selection();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selected = widget.isSelected;
    final ink = selected ? colors.textPrimary : colors.textSecondary;
    final iconSide = BottomNavBarWidget.iconSide;
    final inset = widget.bottomInset;
    final markScale = widget.markScale;
    final Widget mark = Center(child: widget.glyph(ink, iconSide));

    return Semantics(
      button: true,
      selected: selected,
      label: widget.title,
      value: widget.semanticsValue,
      onLongPress: widget.onLongPress,
      onLongPressHint: widget.onLongPress == null
          ? null
          : 'Make ${widget.title} the start screen',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        onLongPress: widget.onLongPress,
        child: SizedBox(
          width: widget.width,
          // The press covers the whole slot, inset strip included; only the
          // mark scales, about its own centre.
          child: PressSpring(
            pressedScale: BottomNavBarWidget.pressedScale,
            pressed: widget.demoPressed,
            builder: (context, press, child) {
              final scale = 1 - (1 - BottomNavBarWidget.pressedScale) * press;
              return Padding(
                padding: EdgeInsets.only(bottom: inset),
                child: Transform.scale(
                  scale: (scale - 1).abs() < 0.001 ? 1.0 : scale,
                  child: child,
                ),
              );
            },
            child: Center(
              child: _MarkDot(
                id: widget.dotId,
                selected: selected,
                iconSide: iconSide,
                markScale: markScale,
                child: SizedBox.square(
                  dimension: iconSide + 6,
                  child: markScale == null
                      ? mark
                      : _ScaledMark(scale: markScale, child: mark),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The slot's discovery dot, off the mark's top-right shoulder and clear of
/// it at the size the mark is drawn. Only a slot with a dot follows
/// [markScale]; the others have nothing to move.
class _MarkDot extends ConsumerWidget {
  const _MarkDot({
    required this.id,
    required this.selected,
    required this.iconSide,
    required this.markScale,
    required this.child,
  });

  final String? id;
  final bool selected;
  final double iconSide;
  final ValueListenable<double>? markScale;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = this.id;
    final scale = markScale;
    final lit =
        id != null &&
        scale != null &&
        ref.watch(discoveryDotsProvider.select((s) => s.lit.contains(id)));
    return ValueListenableBuilder<double>(
      valueListenable: lit ? scale : const AlwaysStoppedAnimation<double>(1),
      child: child,
      builder: (context, drawn, child) => DiscoveryDotAnchor(
        id: id,
        selected: selected,
        alignment: Alignment.center,
        offset: navMarkShoulder(iconSide * drawn),
        child: child!,
      ),
    );
  }
}

/// Draws [child] at [scale] about its centre by moving its layer alone: a
/// step of [scale] builds, lays out and paints nothing.
class _ScaledMark extends SingleChildRenderObjectWidget {
  const _ScaledMark({required this.scale, required Widget super.child});

  final ValueListenable<double> scale;

  @override
  _RenderScaledMark createRenderObject(BuildContext context) =>
      _RenderScaledMark(scale);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderScaledMark renderObject,
  ) {
    renderObject.scale = scale;
  }
}

class _RenderScaledMark extends RenderProxyBox {
  _RenderScaledMark(this._scale);

  ValueListenable<double> _scale;
  set scale(ValueListenable<double> value) {
    if (value == _scale) return;
    if (attached) {
      _scale.removeListener(markNeedsCompositedLayerUpdate);
      value.addListener(markNeedsCompositedLayerUpdate);
    }
    _scale = value;
    markNeedsCompositedLayerUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scale.addListener(markNeedsCompositedLayerUpdate);
    markNeedsCompositedLayerUpdate();
  }

  @override
  void detach() {
    _scale.removeListener(markNeedsCompositedLayerUpdate);
    super.detach();
  }

  Matrix4 get _transform {
    final scale = _scale.value;
    if ((scale - 1).abs() < 0.001) return Matrix4.identity();
    final centre = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-centre.dx, -centre.dy, 0, 1);
  }

  @override
  bool get isRepaintBoundary => child != null;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) => (oldLayer ?? TransformLayer())..transform = _transform;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _transform,
        position: position,
        hitTest: (result, transformed) =>
            super.hitTestChildren(result, position: transformed),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_transform);
  }
}

/// Where a slot's dot sits from its mark's centre: the top-right shoulder.
/// The discovery dot and Profile's unread-Inbox dot share it, so the two
/// never sit side by side.
Offset navMarkShoulder(double iconSide) =>
    Offset(iconSide / 2 + 4, -(iconSide / 2 + 2));
