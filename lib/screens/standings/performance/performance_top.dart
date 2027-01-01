import 'dart:io' show File;

import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The color of the result behind the top of the card. It scrolls away with
/// the page.
class PerformanceGlow extends StatelessWidget {
  const PerformanceGlow({
    super.key,
    required this.tone,
    required this.controller,
  });

  final PerformanceTone tone;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    if (tone == PerformanceTone.none) return const SizedBox.shrink();
    final height = 380.sp;
    return RepaintBoundary(
      child: IgnorePointer(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Flow(
            delegate: _PerformanceGlowFlowDelegate(
              controller: controller,
              height: height,
            ),
            children: [
              SizedBox(
                height: height,
                width: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        tone.ink(context).withValues(alpha: .14),
                        tone.ink(context).withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PerformanceGlowFlowDelegate extends FlowDelegate {
  _PerformanceGlowFlowDelegate({required this.controller, required this.height})
    : super(repaint: controller);

  final ScrollController controller;
  final double height;

  @override
  void paintChildren(FlowPaintingContext context) {
    final offset = controller.hasClients && controller.positions.isNotEmpty
        ? controller.positions.last.pixels
        : 0.0;
    if (offset > height) return;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(0, offset < 0 ? 0 : -offset, 0),
    );
  }

  @override
  bool shouldRepaint(_PerformanceGlowFlowDelegate old) =>
      old.controller != controller || old.height != height;
}

/// The face in its ring, and the two lines beside it.
class PerformanceHero extends StatelessWidget {
  const PerformanceHero({
    super.key,
    required this.story,
    required this.initials,
    required this.loading,
    this.headline,
    this.pair,
    this.photoFile,
    this.onTap,
  });

  final PerformanceStory story;

  /// Said instead of the story's own headline.
  final PerformanceHeadline? headline;
  final String initials;
  final ConsultationPair? pair;
  final File? photoFile;

  /// The event is still being read: no headline yet, and none invented.
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tone = story.tone;
    final size = 70.sp;
    // The ring keeps its room when there is none, so that nothing jumps on
    // the way to the next player.
    final ring = 3.sp;
    final headline = this.headline ?? story.headline;
    final face = pair != null
        ? ConsultationPairAvatar(
            pair: pair!,
            size: size,
            borderRadius: size / 2,
            ringColor: context.colors.background,
          )
        : PerformanceFace(
            fideId: story.fideId,
            initials: initials,
            size: size,
            photoFile: photoFile,
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        performanceGutter + ring,
        7.sp + ring,
        performanceGutter,
        14.sp + ring,
      ),
      child: Row(
        children: [
          Semantics(
            button: onTap != null,
            label: onTap == null ? null : 'Full profile of ${story.fullName}',
            child: GestureDetector(
              onTap: onTap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    if (tone != PerformanceTone.none)
                      BoxShadow(
                        color: performanceQuiet(context),
                        spreadRadius: ring,
                      ),
                  ],
                ),
                child: face,
              ),
            ),
          ),
          SizedBox(width: 15.sp),
          Expanded(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: switcherLayers(current, previous),
              ),
              child: loading || headline == null
                  ? SizedBox(
                      key: ValueKey(loading),
                      width: double.infinity,
                      child: loading
                          ? null
                          // Nothing is known about the event: the name is
                          // still worth saying large.
                          : PerformanceHeadlineText(
                              headline: PerformanceHeadline(
                                [story.fullName],
                                [
                                  story.rating > 0
                                      ? 'rated ${story.rating}'
                                      : 'no result yet',
                                ],
                              ),
                              tone: context.colors.textPrimary,
                            ),
                    )
                  : PerformanceHeadlineText(
                      key: ValueKey(
                        '${headline.first.first}${headline.second.first}',
                      ),
                      headline: headline,
                      tone: tone.ink(context),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The name over its event, on two lines that never wrap.
class PerformanceBarTitle extends StatelessWidget {
  const PerformanceBarTitle({
    super.key,
    required this.federation,
    required this.title,
    required this.name,
    required this.event,
    this.pair,
    this.reserveEventLine = false,
  });

  final String federation;
  final String? title;
  final String name;
  final String event;

  /// Instead of the name, when two play as one side.
  final Widget? pair;

  /// Keeps the event subtitle line height reserved while the event name is
  /// still loading so the player name does not shift vertically after frame 1.
  final bool reserveEventLine;

  @override
  Widget build(BuildContext context) {
    final eventStyle = AppTypography.textXsMedium.copyWith(
      fontSize: 13.f,
      height: 1.25,
      color: context.colors.textSecondary,
    );
    return Row(
      children: [
        if (pair == null) ...[
          PerformanceFlag(federation, height: 15.sp),
          SizedBox(width: 9.sp),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              pair ??
                  PerformanceName(
                    title: title,
                    name: name,
                    minScale: .75,
                    style: AppTypography.textMdBold.copyWith(
                      fontSize: 16.f,
                      height: 1.25,
                      color: context.colors.textPrimary,
                    ),
                  ),
              if (event.isNotEmpty)
                PerformanceEventLine(event, style: eventStyle)
              else if (reserveEventLine)
                ExcludeSemantics(
                  child: Text(
                    ' ',
                    maxLines: 1,
                    style: eventStyle.copyWith(color: Colors.transparent),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The tabs, each with its own number. They stay under the bar while the
/// page scrolls.
class PerformanceTabsHeader extends SliverPersistentHeaderDelegate {
  const PerformanceTabsHeader({
    required this.tabs,
    required this.tone,
    required this.of,
    required this.tab,
    required this.onSelect,
    required this.extent,
    required this.under,
    this.estimate = false,
  });

  final List<PerformanceTab> tabs;
  final PerformanceTone tone;

  /// Whose number a tab shows.
  final PerformanceStory Function(PerformanceTab tab) of;
  final PerformanceTab tab;
  final ValueChanged<PerformanceTab> onSelect;
  final double extent;

  /// Several time controls added up: the numbers are only about right.
  final bool estimate;

  /// The ground once the page has scrolled under the tabs, the same as the
  /// bar's.
  final Color under;

  static double extentFor(BuildContext context) =>
      55.sp * (context.textGrowth.clamp(1.0, 1.15)) + 8.sp;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  static String label(PerformanceTab tab) => switch (tab) {
    PerformanceTab.rating => 'Rating',
    PerformanceTab.place => 'Place',
    PerformanceTab.stage => 'Stage',
    PerformanceTab.games => 'Games',
    PerformanceTab.performance => 'Performance',
  };

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final colors = context.colors;
    final at = tabs.indexOf(tab);
    final still = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: CappedTextScale(
        maxScale: 1.15,
        child: ColoredBox(
          color: overlaps ? under : under.withValues(alpha: 0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: performanceColumn),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  performanceGutter,
                  0,
                  performanceGutter,
                  8.sp,
                ),
                child: Container(
                  padding: EdgeInsets.all(3.sp),
                  decoration: BoxDecoration(
                    color: tone.tint(context, colors.surface, .08),
                    borderRadius: BorderRadius.circular(14.br),
                  ),
                  child: Stack(
                    children: [
                      if (tabs.length > 1)
                        AnimatedAlign(
                          duration: still
                              ? Duration.zero
                              : const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment(
                            at / (tabs.length - 1) * 2 - 1,
                            0,
                          ),
                          child: FractionallySizedBox(
                            widthFactor: 1 / tabs.length,
                            heightFactor: 1,
                            child: _pill(context),
                          ),
                        )
                      else
                        Positioned.fill(child: _pill(context)),
                      Row(
                        children: [
                          for (final item in tabs)
                            Expanded(child: _tab(context, item)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: performanceQuiet(context),
      borderRadius: BorderRadius.circular(11.br),
    ),
  );

  Widget _tab(BuildContext context, PerformanceTab item) {
    final colors = context.colors;
    final on = item == tab;
    final story = of(item);
    final diff = story.ratingDiff ?? 0;
    final value = story.tabValue(
      item,
      estimate:
          estimate &&
          (item == PerformanceTab.rating || item == PerformanceTab.performance),
    );
    final ink = item == PerformanceTab.rating && diff != 0
        ? (diff > 0 ? colors.success : colors.danger)
        : colors.textPrimary.withValues(alpha: on ? 1 : .82);
    return Semantics(
      button: true,
      selected: on,
      label: '${label(item)}, $value',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (on) return;
          HapticFeedbackService.selection();
          onSelect(item);
        },
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 6.sp),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: AppTypography.textMdBold.copyWith(
                    fontSize: 17.f,
                    height: 1.25,
                    color: ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label(item),
                  maxLines: 1,
                  style: AppTypography.textXsMedium.copyWith(
                    fontSize: 13.f,
                    height: 1.3,
                    color: on ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _displayValue(PerformanceTab item) => of(item).tabValue(
    item,
    estimate:
        estimate &&
        (item == PerformanceTab.rating || item == PerformanceTab.performance),
  );

  @override
  bool shouldRebuild(PerformanceTabsHeader old) {
    if (old.tab != tab ||
        old.tone != tone ||
        old.extent != extent ||
        old.estimate != estimate ||
        old.under != under ||
        !listEquals(old.tabs, tabs)) {
      return true;
    }
    for (final item in tabs) {
      if (old._displayValue(item) != _displayValue(item)) return true;
      if (item == PerformanceTab.rating &&
          (old.of(item).ratingDiff ?? 0) != (of(item).ratingDiff ?? 0)) {
        return true;
      }
    }
    return false;
  }
}

/// Reserves the exact height of [PerformanceTabsHeader] while the event is
/// still loading so revealing the tabs does not push the card body downward.
class PerformanceTabsPlaceholderHeader extends SliverPersistentHeaderDelegate {
  const PerformanceTabsPlaceholderHeader({
    required this.extent,
    required this.under,
  });

  final double extent;
  final Color under;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      RepaintBoundary(
        child: ColoredBox(
          color: overlaps ? under : under.withValues(alpha: 0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: performanceColumn),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  performanceGutter,
                  0,
                  performanceGutter,
                  8.sp,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(14.br),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  bool shouldRebuild(PerformanceTabsPlaceholderHeader old) =>
      old.extent != extent || old.under != under;
}
