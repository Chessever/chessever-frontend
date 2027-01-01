import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/widgets/smooth_sheet_config.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:smooth_sheets/smooth_sheets.dart';

/// One row of the board's move menu (a long press on a notation move or an
/// engine line move).
class NotationActionItem {
  const NotationActionItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onSelected,
    this.triggersCommentEditor = false,
    this.children = const [],
    this.enabled = true,
    this.showTrailing = true,
  });

  final IconData icon;
  final String label;
  final Color color;
  final FutureOr<void> Function(BuildContext hostContext) onSelected;
  final bool triggersCommentEditor;
  final List<NotationActionItem> children;
  final bool enabled;
  final bool showTrailing;
}

/// The move menu's page: the move as title, an optional subtitle and "Time
/// spent", then one [NotationActionTile] per action.
///
/// It owns no navigation: the board passes [onActionTap] (its haptic, the
/// comment editor, closing the sheet and running the action). With none, a
/// tap does nothing, which is what a demo wants. [pressedIndex] shows that
/// tile pressed; [tileKeys] puts a key on each tile so a demo can find one.
class NotationActionListPage extends StatelessWidget {
  const NotationActionListPage({
    super.key,
    required this.title,
    required this.actions,
    this.subtitle,
    this.timeSpentLabel,
    this.onActionTap,
    this.pressedIndex,
    this.tileKeys,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final List<NotationActionItem> actions;
  final String? timeSpentLabel;
  final void Function(BuildContext context, NotationActionItem action)?
  onActionTap;
  final int? pressedIndex;
  final List<Key?>? tileKeys;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    // When keyboard is visible, add its height to bottom padding so sheet
    // rides with keyboard.
    final bottomPadding = viewInsets.bottom > 0
        ? viewInsets.bottom + 12.sp
        : math.max(20.sp, safeBottom + 8.sp);

    return Padding(
      padding: EdgeInsets.fromLTRB(20.sp, 12.sp, 20.sp, bottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 4.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (onBack != null)
                IconButton(
                  tooltip: 'Back',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.textLgBold.copyWith(
                        color: context.colors.textPrimary,
                        letterSpacing: 0.25,
                      ),
                    ),
                    if (subtitle != null) ...[
                      SizedBox(height: 4.h),
                      Text(
                        subtitle!,
                        style: AppTypography.textSmRegular.copyWith(
                          color: context.colors.textPrimaryMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (timeSpentLabel != null) ...[
                SizedBox(width: 12.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Time spent',
                      style: AppTypography.textXsMedium.copyWith(
                        color: context.colors.textPrimaryMuted,
                        letterSpacing: 0.2,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      timeSpentLabel!,
                      style: AppTypography.textSmMedium.copyWith(
                        color: context.colors.textPrimary,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (actions.isNotEmpty) ...[
            SizedBox(height: 12.h),
            for (var i = 0; i < actions.length; i++) ...[
              NotationActionTile(
                key: (tileKeys != null && i < tileKeys!.length)
                    ? tileKeys![i]
                    : null,
                action: actions[i],
                pressed: pressedIndex == i,
                onTap: () => onActionTap?.call(context, actions[i]),
              ),
              if (i != actions.length - 1) SizedBox(height: 8.h),
            ],
          ],
        ],
      ),
    );
  }
}

/// The move menu as a sheet: its [actions], a page further in for an action
/// with [NotationActionItem.children], and [onComment] for the one that opens
/// the comment editor. Any other action closes the sheet first and then runs
/// on [hostContext].
///
/// Provider-free: the regular board and the Repertoire's notation both show
/// it, in [ChessSheetRoutes.actionMenu].
class NotationActionSheet extends StatelessWidget {
  const NotationActionSheet({
    super.key,
    required this.title,
    required this.actions,
    required this.hostContext,
    this.subtitle,
    this.timeSpentLabel,
    this.onComment,
  });

  final String title;
  final String? subtitle;
  final List<NotationActionItem> actions;
  final BuildContext hostContext;
  final String? timeSpentLabel;
  final Future<void> Function(BuildContext sheetContext)? onComment;

  static const _offset = RelativeSheetOffset(1.0);

  Future<void> _handleActionTap(
    BuildContext context,
    NotationActionItem action,
  ) async {
    if (!action.enabled) return;
    HapticFeedback.selectionClick();

    if (action.children.isNotEmpty) {
      await Navigator.of(context).push(
        _page(
          (pageContext) => NotationActionListPage(
            title: 'Delete moves',
            actions: action.children,
            onBack: () => Navigator.of(pageContext).pop(),
            onActionTap: _handleActionTap,
          ),
        ),
      );
      return;
    }

    final comment = onComment;
    if (action.triggersCommentEditor && comment != null) {
      await comment(context);
      return;
    }

    popOwnRoute(context);
    if (!hostContext.mounted) return;
    await Future.sync(() => action.onSelected(hostContext));
  }

  // One snap, at the menu's own height: it rests at the bottom of the screen
  // and cannot be dragged taller. A share of the viewport put its top edge
  // above the board's lower player row on tall phones, hiding the name and
  // clock; a long action list may still reach past the row.
  SpringPagedSheetRoute _page(WidgetBuilder builder) => SpringPagedSheetRoute(
    dragConfiguration: ChessSheetConfigs.actionMenu,
    initialOffset: _offset,
    snapGrid: const SheetSnapGrid.single(snap: _offset),
    builder: builder,
  );

  @override
  Widget build(BuildContext context) => SheetKeyboardDismissible(
    dismissBehavior: const DragDownSheetKeyboardDismissBehavior(
      isContentScrollAware: true,
    ),
    child: PagedSheet(
      decoration: ChessSheetDecoration.dark(
        context,
        alpha: 0.97,
        borderRadius: 28.sp,
        lip: false,
      ),
      shrinkChildToAvoidDynamicOverlap: true,
      navigator: Navigator(
        onGenerateInitialRoutes: (_, __) => [
          _page(
            (_) => NotationActionListPage(
              title: title,
              subtitle: subtitle,
              actions: actions,
              timeSpentLabel: timeSpentLabel,
              onActionTap: _handleActionTap,
            ),
          ),
        ],
      ),
    ),
  );
}

/// One action of the move menu. It presses in (scale and tint) on a touch;
/// [pressed] holds it pressed without one, for a demo.
class NotationActionTile extends StatefulWidget {
  const NotationActionTile({
    super.key,
    required this.action,
    required this.onTap,
    this.pressed = false,
  });

  final NotationActionItem action;
  final VoidCallback onTap;
  final bool pressed;

  @override
  State<NotationActionTile> createState() => _NotationActionTileState();
}

class _NotationActionTileState extends State<NotationActionTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
      value: widget.pressed ? 1.0 : 0.0,
    );

    // Use spring curve for natural bouncy feel
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.96).animate(
      CurvedAnimation(parent: _controller, curve: ChessSheetCurves.bouncy),
    );

    _glowAnimation = Tween<double>(
      begin: 0.02,
      end: 0.08,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
  }

  @override
  void didUpdateWidget(NotationActionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressed != widget.pressed) {
      if (widget.pressed) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails details) {
    _controller.forward();
  }

  void _onTapUp(TapUpDetails details) {
    _controller.reverse();
  }

  void _onTapCancel() {
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.action.enabled;
    final iconColor = enabled
        ? widget.action.color
        : context.colors.textPrimaryMuted;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14.sp),
              onTapDown: enabled ? _onTapDown : null,
              onTapUp: enabled ? _onTapUp : null,
              onTapCancel: enabled ? _onTapCancel : null,
              onTap: enabled ? widget.onTap : null,
              splashColor: widget.action.color.withValues(alpha: 0.1),
              highlightColor: widget.action.color.withValues(alpha: 0.05),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 12.sp,
                  vertical: 14.sp,
                ),
                decoration: BoxDecoration(
                  color: context.colors.textPrimary.withValues(
                    alpha: _glowAnimation.value,
                  ),
                  borderRadius: BorderRadius.circular(14.sp),
                  border: Border.all(
                    color: context.colors.textPrimary.withValues(
                      alpha: 0.05 + (_controller.value * 0.05),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: iconColor.withValues(
                          alpha: enabled ? 0.15 + (_controller.value * 0.05) : 0.08,
                        ),
                        borderRadius: BorderRadius.circular(10.sp),
                      ),
                      padding: EdgeInsets.all(8.sp),
                      child: Icon(
                        widget.action.icon,
                        color: iconColor,
                        size: 18.ic,
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Text(
                        widget.action.label,
                        style: AppTypography.textMdMedium.copyWith(
                          color: enabled
                              ? context.colors.textPrimary
                              : context.colors.textPrimaryMuted,
                        ),
                      ),
                    ),
                    if (widget.action.showTrailing)
                      Icon(
                        widget.action.triggersCommentEditor
                            ? Icons.drive_file_rename_outline
                            : Icons.arrow_forward_ios_rounded,
                        color: context.textInk(0.35),
                        size: 14.ic,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
