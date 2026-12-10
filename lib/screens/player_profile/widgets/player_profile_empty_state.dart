import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// A player profile tab with nothing to list: one block centred in the
/// space the tab has (a phone, a tablet column, the iPhone Duo's narrow
/// pane alike). An optional bare mark, the title, a quiet line, and at
/// most one full-width action under it. No tile behind the mark, no card
/// around the block.
///
/// It scrolls when the space is shorter than the block (a landscape phone,
/// large text), so nothing is ever cut off. Inside a sliver that already
/// fills the rest of a scroll view, pass `scrolls: false`: the block then
/// only centres itself.
class PlayerProfileEmptyState extends StatelessWidget {
  const PlayerProfileEmptyState({
    super.key,
    required this.title,
    this.mark,
    this.detail,
    this.action,
    this.controller,
    this.scrolls = true,
  });

  final String title;

  /// A source's own mark, drawn bare above the title.
  final Widget? mark;

  /// The line under the title: a [Text], or a live progress block.
  final Widget? detail;

  /// The one action, stretched to the block's width.
  final Widget? action;

  /// The tab's scroll controller, so scroll-to-top and the folding header
  /// keep their hold on the tab while it is empty.
  final ScrollController? controller;

  /// False inside a `SliverFillRemaining`, which measures the block itself.
  final bool scrolls;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final block = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 340.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mark case final mark?) ...[
            Center(child: mark),
            SizedBox(height: 16.h),
          ],
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.textMdBold.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          if (detail case final detail?) ...[SizedBox(height: 8.h), detail],
          if (action case final action?) ...[SizedBox(height: 24.h), action],
        ],
      ),
    );
    final padding = EdgeInsets.symmetric(horizontal: 24.w, vertical: 24.h);
    if (!scrolls) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 16.h),
        child: Center(child: block),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        controller: controller,
        primary: false,
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.hasBoundedHeight
                ? (constraints.maxHeight - 48.h).clamp(0.0, double.infinity)
                : 0,
          ),
          child: Center(child: block),
        ),
      ),
    );
  }
}

/// The quiet line under a [PlayerProfileEmptyState] title.
class PlayerProfileEmptyDetail extends StatelessWidget {
  const PlayerProfileEmptyDetail(this.text, {super.key, this.danger = false});

  final String text;

  /// A failure the reader has to act on, in the app's danger ink.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Text(
      text,
      textAlign: TextAlign.center,
      style: AppTypography.textSmRegular.copyWith(
        color: danger ? colors.danger : colors.textSecondary,
      ),
    );
  }
}
