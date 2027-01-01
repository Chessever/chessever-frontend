import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:flutter/material.dart';

/// One content-sized row, using the same rounded marks as the Reports header.
/// The marks are bare, with no secondary tile or independent accent palette.
class ReportTypeChips extends StatefulWidget {
  const ReportTypeChips({
    super.key,
    required this.selected,
    required this.onSelected,
    this.onLongPress,
  });

  /// Selected report types (multi-select, OR). Empty means All.
  final Set<ReportGameType> selected;
  final ValueChanged<Set<ReportGameType>> onSelected;
  final void Function(BuildContext context, ReportGameType? type)? onLongPress;

  /// All leads the row, then Missed Chance and Brilliant, then the rest.
  static final List<ReportGameType?> order = [
    null,
    ReportGameType.missedChance,
    ReportGameType.brilliant,
    for (final type in ReportGameType.values)
      if (type != ReportGameType.missedChance &&
          type != ReportGameType.brilliant)
        type,
  ];

  static IconData iconFor(ReportGameType? type) => switch (type) {
    null => Icons.assessment_rounded,
    // The heartbreak My Likes and the board play for an unlike.
    ReportGameType.missedChance => Icons.heart_broken_rounded,
    ReportGameType.brilliant => Icons.diamond_rounded,
    ReportGameType.upsideDown => Icons.swap_vert_rounded,
    ReportGameType.comeback => Icons.u_turn_right_rounded,
    ReportGameType.oneBlunder => Icons.priority_high_rounded,
    ReportGameType.greatEscape => Icons.directions_run_rounded,
    ReportGameType.domination => Icons.castle_rounded,
    ReportGameType.squeeze => Icons.compress_rounded,
    ReportGameType.miniature => Icons.bolt_rounded,
    ReportGameType.marathon => Icons.route_rounded,
  };

  @override
  State<ReportTypeChips> createState() => _ReportTypeChipsState();
}

class _ReportTypeChipsState extends State<ReportTypeChips> {
  final _openedOnKey = GlobalKey();

  /// The type the page opened with, when it did not open on All.
  ReportGameType? _openedOn;

  Set<ReportGameType> get selected => widget.selected;
  ValueChanged<Set<ReportGameType>> get onSelected => widget.onSelected;
  void Function(BuildContext context, ReportGameType? type)? get onLongPress =>
      widget.onLongPress;

  @override
  void initState() {
    super.initState();
    // Opened from a link on a type past the edge: the row starts on it, or
    // the games below look filtered by nothing.
    for (final type in ReportTypeChips.order) {
      if (selected.contains(type)) _openedOn ??= type;
    }
    if (_openedOn == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _openedOnKey.currentContext;
      if (!mounted || chip == null) return;
      Scrollable.of(
        chip,
      ).position.ensureVisible(chip.findRenderObject()!, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    primary: false,
    padding: EdgeInsets.symmetric(
      horizontal: HomeTopBarMetrics.horizontalPadding,
    ),
    child: Row(
      children: [
        for (final (index, type) in ReportTypeChips.order.indexed) ...[
          if (index > 0) SizedBox(width: 8.w),
          Tooltip(
            key: type != null && type == _openedOn ? _openedOnKey : null,
            triggerMode: onLongPress == null
                ? TooltipTriggerMode.longPress
                : TooltipTriggerMode.manual,
            message:
                type?.description ??
                'Every saved report, including unclassified games.',
            child: Builder(
              builder: (chipContext) {
                final isSelected = type == null
                    ? selected.isEmpty
                    : selected.contains(type);
                return GestureDetector(
                  onLongPress: onLongPress == null
                      ? null
                      : () => onLongPress!(chipContext, type),
                  child: ChoiceChip(
                    key: ValueKey('report_type_${type?.key ?? 'all'}'),
                    selected: isSelected,
                    // All clears every type; a type toggles in the set (OR).
                    onSelected: (_) {
                      if (type == null) {
                        onSelected(const <ReportGameType>{});
                        return;
                      }
                      final next = Set<ReportGameType>.of(selected);
                      if (!next.add(type)) next.remove(type);
                      onSelected(Set.unmodifiable(next));
                    },
                    showCheckmark: false,
                    avatar: Icon(
                      ReportTypeChips.iconFor(type),
                      size: 20.ic,
                      color: isSelected
                          ? context.colors.background
                          : context.colors.textPrimary,
                    ),
                    label: Text(type?.label ?? 'All', softWrap: false),
                    labelStyle: AppTypography.textSmMedium.copyWith(
                      color: isSelected
                          ? context.colors.background
                          : context.colors.textPrimary,
                    ),
                    selectedColor: context.colors.textPrimary,
                    backgroundColor: context.colors.surfaceRecessed,
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,
                    pressElevation: 0,
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8.br),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: 8.w,
                      vertical: 8.h,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    visualDensity: VisualDensity.standard,
                  ),
                );
              },
            ),
          ),
        ],
      ],
    ),
  );
}
