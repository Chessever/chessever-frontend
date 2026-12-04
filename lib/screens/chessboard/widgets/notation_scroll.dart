import 'package:chessever2/widgets/scroll_drag_handoff.dart';
import 'package:flutter/material.dart';

/// Follow a move within its notation viewport without scrolling the board,
/// video column, or enclosing game PageView.
void scrollNotationToMove(
  ScrollController controller,
  BuildContext targetContext, {
  double alignment = 0.5,
  bool animate = true,
  ScrollPositionAlignmentPolicy alignmentPolicy =
      ScrollPositionAlignmentPolicy.explicit,
}) {
  if (!controller.hasClients || !targetContext.mounted) return;
  final target = targetContext.findRenderObject();
  if (target == null || !target.attached) return;
  // Unlike Scrollable.ensureVisible, this only moves the owned position.
  controller.position.ensureVisible(
    target,
    alignment: alignment,
    alignmentPolicy: alignmentPolicy,
    duration: animate ? const Duration(milliseconds: 250) : Duration.zero,
    curve: Curves.easeInOut,
  );
}

/// Passes a drag at the top of the notation to the enclosing board page.
class NotationScrollView extends StatelessWidget {
  const NotationScrollView({
    required this.controller,
    required this.padding,
    required this.child,
    super.key,
  });

  final ScrollController controller;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hasOuterScroll =
        Scrollable.maybeOf(context, axis: Axis.vertical) != null;
    final scrollView = SingleChildScrollView(
      controller: controller,
      padding: padding,
      physics: hasOuterScroll ? const ClampingScrollPhysics() : null,
      child: child,
    );
    return hasOuterScroll
        ? ScrollDragHandoff(leadingEdgeOnly: true, child: scrollView)
        : scrollView;
  }
}
