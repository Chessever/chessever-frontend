import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/count_label.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// Where the accent bar at the left of a section heading stands: the switch
/// for the three versions the owner chooses from. Only the chosen one stays.
enum SectionTick {
  /// As it was: beside every heading.
  everywhere,

  /// Beside none.
  nowhere,

  /// Not under a heading that already leads them (Major and Other Events).
  notUnderAGroup;

  static SectionTick chosen = SectionTick.everywhere;
}

/// The one heading over a run of games: a round, a day, an event, a chapter.
///
/// It stands straight on the page: an accent bar, the title, quieter words
/// after it, then the chevron that folds the run. Every list of games uses
/// it, so a heading looks and reads the same wherever it stands. Only what
/// is about the heading itself goes in [trailing]: a LIVE tag, a score.
class GamesSectionHeader extends StatelessWidget {
  const GamesSectionHeader({
    super.key,
    required this.title,
    this.detail,
    this.gameCount,
    this.countNoun = 'game',
    this.subtitle,
    this.titleMaxLines = 1,
    this.trailing = const [],
    this.isExpanded = true,
    this.onToggle,
    this.onTap,
    this.onLongPress,
    this.toggleLabel = 'games',
    this.underGroup = false,
  });

  final String title;

  /// Quieter words after the title on its line ("Dec 4, 16:00"). On a narrow
  /// screen they are cut before the title.
  final String? detail;

  /// "12 games" at the end of the title's line; never cut, the title gives
  /// way to it.
  final int? gameCount;

  /// The noun [gameCount] counts ("game", "event").
  final String countNoun;

  /// A second, quieter line.
  final String? subtitle;
  final int titleMaxLines;

  /// Before the chevron.
  final List<Widget> trailing;
  final bool isExpanded;

  /// Folds and unfolds the run; null for a heading that does not fold, which
  /// then has no chevron.
  final VoidCallback? onToggle;

  /// What a tap on the words does when that is not folding (a player's event
  /// opens). The chevron then folds, on a target of its own.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// What the chevron folds, for a screen reader, when it is its own target.
  final String toggleLabel;

  /// A larger heading stands over this one and leads it.
  final bool underGroup;

  /// The room a list leaves under a heading.
  static double get gap => 16.sp;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final titleStyle = TextStyle(
      color: colors.textPrimary,
      fontSize: 16.sp,
      fontWeight: FontWeight.w600,
    );
    final detailStyle = TextStyle(
      color: colors.textSecondary,
      fontSize: 13.sp,
      fontWeight: FontWeight.w500,
    );
    final detail = this.detail ?? '';
    final subtitle = this.subtitle ?? '';
    final ownToggle = onTap != null && onToggle != null;

    final line = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text.rich(
            TextSpan(
              text: title,
              children: [
                if (detail.isNotEmpty)
                  TextSpan(text: '  $detail', style: detailStyle),
              ],
            ),
            style: titleStyle,
            maxLines: titleMaxLines,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (gameCount case final count?)
          Text(
            '  ${countLabel(count, countNoun)}',
            style: detailStyle,
            maxLines: 1,
            softWrap: false,
          ),
      ],
    );

    final chevron = Icon(
      isExpanded
          ? Icons.keyboard_arrow_up_rounded
          : Icons.keyboard_arrow_down_rounded,
      color: context.textInk(0.5),
      size: 20.sp,
    );

    return Semantics(
      header: true,
      expanded: onToggle == null || ownToggle ? null : isExpanded,
      child: InkWell(
        onTap: onTap ?? onToggle,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12.br),
        child: Padding(
          // A chevron with its own target brings its height along.
          padding: EdgeInsets.symmetric(
            horizontal: 2.sp,
            vertical: ownToggle ? 0 : 8.sp,
          ),
          child: Row(
            children: [
              if (switch (SectionTick.chosen) {
                SectionTick.everywhere => true,
                SectionTick.nowhere => false,
                SectionTick.notUnderAGroup => !underGroup,
              }) ...[
                Container(
                  width: 4.w,
                  height: 20.h,
                  decoration: BoxDecoration(
                    color: colors.accentText,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                SizedBox(width: 12.w),
              ],
              Expanded(
                child: subtitle.isEmpty
                    ? line
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          line,
                          SizedBox(height: 2.sp),
                          Text(
                            subtitle,
                            style: detailStyle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
              ),
              for (final widget in trailing) ...[SizedBox(width: 8.w), widget],
              if (ownToggle)
                Semantics(
                  button: true,
                  label: '${isExpanded ? 'Collapse' : 'Expand'} $toggleLabel',
                  child: InkResponse(
                    onTap: onToggle,
                    radius: 22.sp,
                    child: SizedBox(
                      width: 44.sp,
                      height: 44.sp,
                      // In the same column as every other heading's chevron.
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: chevron,
                      ),
                    ),
                  ),
                )
              else if (onToggle != null) ...[
                SizedBox(width: 12.w),
                chevron,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
