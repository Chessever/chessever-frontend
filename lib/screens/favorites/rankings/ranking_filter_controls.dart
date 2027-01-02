import 'dart:ui' show lerpDouble;

import 'package:chessever2/screens/favorites/rankings/ranking_filters.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

/// Horizontal inset for the scrolling strips. The padding lives *inside* the
/// scroll view (as it does on the Games tab) so the edge fade falls on empty
/// gutter at rest and only ever eats into a chip once the strip is actually
/// scrolled.
/// A getter, not a `final`: a top-level final is computed once and cached, so
/// it would freeze the first scale it ever saw and go stale when the responsive
/// metrics change.
double get _stripInset => 16.w;

/// Vertical padding wrapped *outside* the chip's painted box. It widens the
/// touch area to a comfortable target without making the chip look bigger —
/// the whole point of a filter chip is that it reads small.
double get _chipTouchPadding => 9.h;

/// Same chip-to-chip spacing as the Favorites Games filter strip.
double get _chipGap => 6.w;

/// Single gap between the time-control group and the category group (replaces
/// the old accidental 6 + 8 + 6 double spacing from an extra spacer child).
double get _groupGap => 10.w;

/// Spring used when a time-control chip expands to show its label.
const _labelMotion = CupertinoMotion.smooth();

/// One ranking filter chip, built to the Games tab's filter-chip spec: a
/// compact bordered pill, not a tappable slab.
///
/// Painted geometry matches the Games-tab filter chips / original Rankings
/// chips: 8×8 pad, 14.ic icons, textXs, 16.br. Touch size comes from outer
/// padding only — do not densify the painted box.
///
/// [showLabel] always paints the text. [expandLabelWhenSelected] is for the
/// icon time-control group: unselected chips stay icon-only (with the original
/// icon-only outer pad); the selected one springs the label in with Motor.
class _RankingChip extends StatelessWidget {
  const _RankingChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.iconAsset,
    this.showLabel = true,
    this.expandLabelWhenSelected = false,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final String? iconAsset;
  final bool showLabel;
  final bool expandLabelWhenSelected;

  @override
  Widget build(BuildContext context) {
    Widget chipBody({Widget? expandingLabel}) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: isSelected ? kPrimaryColor : context.colors.surfaceRecessed,
        borderRadius: BorderRadius.circular(16.br),
        border: Border.all(
          color: isSelected ? kPrimaryColor : context.colors.divider,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconAsset != null) ...[
            TimeControlGlyph(iconAsset!, size: 14.ic),
            if (showLabel) SizedBox(width: 4.w),
          ],
          if (expandingLabel != null)
            expandingLabel
          else if (showLabel)
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textXsMedium.copyWith(
                color: isSelected ? kBlackColor : context.colors.textPrimary,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
        ],
      ),
    );

    return Semantics(
      label: label,
      excludeSemantics: true,
      selected: isSelected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: expandLabelWhenSelected
            ? SingleMotionBuilder(
                motion: _labelMotion,
                value: isSelected ? 1.0 : 0.0,
                builder: (context, t, child) {
                  final clamped = t.clamp(0.0, 1.0);
                  return Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: lerpDouble(8.w, 0, clamped)!,
                      vertical: _chipTouchPadding,
                    ),
                    child: chipBody(
                      expandingLabel: t <= 0.001
                          ? const SizedBox.shrink()
                          : ClipRect(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: clamped,
                                child: Opacity(opacity: clamped, child: child),
                              ),
                            ),
                    ),
                  );
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Icon already painted; only the icon->label gap animates in.
                    if (iconAsset != null) SizedBox(width: 4.w),
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.textXsMedium.copyWith(
                        color: isSelected
                            ? kBlackColor
                            : context.colors.textPrimary,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              )
            : Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: showLabel ? 0 : 8.w,
                  vertical: _chipTouchPadding,
                ),
                child: chipBody(),
              ),
      ),
    );
  }
}

/// Row of chips in one filter group (time controls, or categories).
class _ChipGroup extends StatelessWidget {
  const _ChipGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: _chipGap),
          children[i],
        ],
      ],
    );
  }
}

/// A swipeable strip of chip groups that fades at both edges instead of
/// guillotining whichever chip happens to land on the boundary.
class _ChipStrip extends StatelessWidget {
  const _ChipStrip({required this.children, required this.inset});

  final List<Widget> children;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final bg = context.colors.background;
    final bgTransparent = bg.withValues(alpha: 0);
    return Stack(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(width: _groupGap),
                children[i],
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 14.w,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [bg, bgTransparent],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: 14.w,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [bg, bgTransparent],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Active / All scope: two compact chips, leading the filter rail or on a
/// line of their own above it.
class RankingActivityControl extends StatelessWidget {
  const RankingActivityControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final RankingActivity value;
  final ValueChanged<RankingActivity> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final activity in RankingActivity.values) ...[
          if (activity != RankingActivity.values.first)
            SizedBox(width: _chipGap),
          _RankingChip(
            key: ValueKey('ranking-activity-${activity.name}'),
            label: activity == RankingActivity.active ? 'Active' : 'All',
            isSelected: activity == value,
            onTap: () => onChanged(activity),
          ),
        ],
      ],
    );
  }
}

/// One more choice on a ranking rail, worded by its page.
typedef RankingChoice = ({String label, bool selected, VoidCallback onTap});

/// A rail of a page's own choices, in the ranking filters' chips.
class RankingChoiceRail extends StatelessWidget {
  const RankingChoiceRail({super.key, required this.choices});

  final List<RankingChoice> choices;

  @override
  Widget build(BuildContext context) =>
      _ChipStrip(inset: _stripInset, children: [_choiceGroup(choices)]);
}

Widget _choiceGroup(List<RankingChoice> choices) => _ChipGroup(
  children: [
    for (final choice in choices)
      _RankingChip(
        key: ValueKey('ranking-choice-${choice.label.toLowerCase()}'),
        label: choice.label,
        isSelected: choice.selected,
        onTap: choice.onTap,
      ),
  ],
);

class RankingFilterControls extends StatelessWidget {
  const RankingFilterControls({
    super.key,
    required this.filters,
    required this.onChanged,
    this.showActivity = true,
    this.activityInRail = false,
    this.showCategories = true,
    this.choices = const [],
    this.horizontalInset,
  });

  final RankingFilters filters;
  final ValueChanged<RankingFilters> onChanged;
  final bool showActivity;

  /// Active / All lead the one scrolling rail, before the time controls,
  /// instead of standing on a line of their own above it: every ranking
  /// filter on one line, with the list right under it.
  final bool activityInRail;

  /// Women, Juniors and the rest, for a list that can be split by them.
  final bool showCategories;

  /// Further lists after the categories. One of them selected stands in for
  /// the category.
  final List<RankingChoice> choices;

  /// Gutter the chips rest against, so a host with a wider content margin
  /// (tablet) keeps the strip on the same edge as its cards instead of
  /// hanging 8dp inside them. Defaults to the phone gutter.
  final double? horizontalInset;

  @override
  Widget build(BuildContext context) {
    final inset = horizontalInset ?? _stripInset;
    final activity = RankingActivityControl(
      value: filters.activity,
      onChanged: (value) => onChanged(filters.copyWith(activity: value)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showActivity && !activityInRail)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: activity,
          ),
        _ChipStrip(
          inset: inset,
          children: [
            if (showActivity && activityInRail) activity,
            _ChipGroup(
              children: [
                for (final timeControl in RankingTimeControl.values)
                  _RankingChip(
                    key: ValueKey(
                      'ranking-time-control-${timeControl.label.toLowerCase()}',
                    ),
                    label: timeControl.label,
                    iconAsset: timeControl.iconAsset,
                    showLabel: false,
                    expandLabelWhenSelected: true,
                    isSelected: timeControl == filters.timeControl,
                    onTap: () =>
                        onChanged(filters.copyWith(timeControl: timeControl)),
                  ),
              ],
            ),
            if (showCategories)
              _ChipGroup(
                children: [
                  for (final category in RankingCategory.values)
                    _RankingChip(
                      key: ValueKey(
                        'ranking-category-${category.label.toLowerCase()}',
                      ),
                      label: category.label,
                      isSelected:
                          category == filters.category &&
                          !choices.any((choice) => choice.selected),
                      onTap: () =>
                          onChanged(filters.copyWith(category: category)),
                    ),
                ],
              ),
            if (choices.isNotEmpty) _choiceGroup(choices),
          ],
        ),
      ],
    );
  }
}

extension _RankingTimeControlIcon on RankingTimeControl {
  String get iconAsset => switch (this) {
    RankingTimeControl.classical => PngAsset.classicalIcon,
    RankingTimeControl.rapid => PngAsset.rapidIcon,
    RankingTimeControl.blitz => PngAsset.blitzIcon,
  };
}
