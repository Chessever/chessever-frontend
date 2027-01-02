import 'package:chessever2/screens/collections/event_view_shell.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:flutter/material.dart';

/// A row of a Rankings list: set apart from the next by its fill.
class RankingCard extends StatelessWidget {
  const RankingCard({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: child,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: 8.sp),
      child: onTap == null
          ? card
          : Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: card,
              ),
            ),
    );
  }
}

/// A Rankings page: what narrows the list on top, then its [slivers], in the
/// scroll view the header folds with.
class RankingListView extends StatefulWidget {
  const RankingListView({
    super.key,
    required this.listKey,
    required this.onRefresh,
    required this.slivers,
    this.filters,
    this.onNearEnd,
  });

  /// Names the list shown: another one starts at its top.
  final Object listKey;
  final Future<void> Function() onRefresh;
  final Widget? filters;
  final List<Widget> slivers;

  /// The reader nears the end of what is listed.
  final VoidCallback? onNearEnd;

  @override
  State<RankingListView> createState() => _RankingListViewState();
}

class _RankingListViewState extends State<RankingListView> {
  @override
  void didUpdateWidget(RankingListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listKey == widget.listKey) return;
    final scroll = PrimaryScrollController.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll != null && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  bool _onMetrics(ScrollMetrics metrics, int depth) {
    if (depth == 0 &&
        metrics.axis == Axis.vertical &&
        metrics.hasContentDimensions &&
        metrics.extentAfter < 800) {
      widget.onNearEnd?.call();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: context.colors.textPrimary,
    backgroundColor: context.colors.surface,
    onRefresh: () {
      HapticFeedbackService.medium();
      return widget.onRefresh();
    },
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (scroll) => _onMetrics(scroll.metrics, scroll.depth),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (change) => _onMetrics(change.metrics, change.depth),
        child: CustomScrollView(
          primary: true,
          scrollCacheExtent: kListScrollCacheExtent,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            if (widget.filters != null)
              SliverToBoxAdapter(child: widget.filters),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 0),
              sliver: SliverMainAxisGroup(slivers: widget.slivers),
            ),
            const SliverToBoxAdapter(child: EventViewSearchButtonGap()),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 16.sp + MediaQuery.viewPaddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A line under the filters or at the list's end, and its one way on.
class RankingNote extends StatelessWidget {
  const RankingNote(this.text, {super.key, this.action, this.onAction});

  /// What a failed read says, with Retry.
  RankingNote.error(Object error, {super.key, required VoidCallback onRetry})
    : text = userFacingError(
        error,
        fallback: 'Could not load rankings. Please try again.',
      ),
      action = 'Retry',
      onAction = onRetry;

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 24.h),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: AppTypography.textSmRegular.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
        if (action case final action?) ...[
          SizedBox(height: 12.h),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              backgroundColor: context.colors.surface,
              minimumSize: const Size(88, 44),
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12.br),
              ),
            ),
            child: Text(
              action,
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class RankingSpinner extends StatelessWidget {
  const RankingSpinner({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 32.h),
    child: Center(
      child: SizedBox.square(
        dimension: 24.sp,
        child: CircularProgressIndicator(
          color: context.colors.textPrimary,
          strokeWidth: 2,
        ),
      ),
    ),
  );
}
