import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The directory's scope picker: Major Events, All Events, Chess.com.
class EventScopeSelectorButton extends StatelessWidget {
  const EventScopeSelectorButton({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final EventDirectoryFilter filter;
  final ValueChanged<EventDirectoryFilter> onChanged;

  Future<void> _choose(BuildContext anchorContext) async {
    final colors = anchorContext.colors;
    final box = anchorContext.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(anchorContext).overlay?.context.findRenderObject()
            as RenderBox?;
    if (box == null || !box.hasSize || overlay == null) return;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    HapticFeedbackService.buttonPress();
    // A three-way choice belongs under the button, not in a full-height
    // sheet: the shared glass popup menu, anchored at the control.
    final chosen = await showTabletSafeMenu<EventDirectoryFilter>(
      context: anchorContext,
      position: RelativeRect.fromRect(origin, Offset.zero & overlay.size),
      initialValue: filter,
      constraints: const BoxConstraints(minWidth: 196, maxWidth: 260),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.br)),
      items: [
        for (final item in EventDirectoryFilter.values)
          PopupMenuItem<EventDirectoryFilter>(
            value: item,
            height: 46,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  child: item == filter
                      ? Icon(
                          Icons.check_rounded,
                          size: 18.sp,
                          color: colors.accentText,
                        )
                      : null,
                ),
                SizedBox(width: 6.w),
                Text(
                  item.label,
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textPrimary,
                    fontWeight: item == filter
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (anchorContext.mounted && chosen != null && chosen != filter) {
      onChanged(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: 'Events: ${filter.label}. Change events category',
      excludeSemantics: true,
      child: Builder(
        builder: (anchorContext) => InkWell(
          borderRadius: BorderRadius.circular(10.br),
          onTap: () => _choose(anchorContext),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.sp, vertical: 8.sp),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      filter.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.textSmMedium.copyWith(
                        color: colors.textPrimary,
                        fontSize: 15.f,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18.sp,
                    color: colors.accentText,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Past and Upcoming month filter, in a bottom sheet on a phone.
class EventMonthFilterButton extends StatelessWidget {
  const EventMonthFilterButton({
    super.key,
    required this.month,
    required this.today,
    required this.past,
    required this.onChanged,
  });

  /// Selected UTC month as `YYYY-MM`, or null for all months.
  final String? month;
  final String today;
  final bool past;
  final ValueChanged<String?> onChanged;

  Future<void> _choose(BuildContext context) async {
    final selected = await showModalBottomSheet<String?>(
      context: context,
      backgroundColor: context.colors.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MonthPickerSheet(month: month, today: today, past: past),
    );
    if (context.mounted && selected != null) {
      onChanged(selected.isEmpty ? null : selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selected = month == null ? null : DateTime.parse('$month-01');
    final label = selected == null
        ? 'Month'
        : DateFormat.yMMM('en_US').format(selected);
    final active = selected != null;
    return Semantics(
      button: true,
      label: active
          ? 'Filter events by month, $label'
          : 'Filter events by month',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10.br),
        onTap: () => _choose(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 6.sp, vertical: 8.sp),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: active ? colors.accentText : colors.textSecondary,
                    fontSize: 13.f,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(width: 3.w),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 17.sp,
                  color: active ? colors.accentText : colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthPickerSheet extends StatefulWidget {
  const _MonthPickerSheet({
    required this.month,
    required this.today,
    required this.past,
  });

  final String? month;
  final String today;
  final bool past;

  @override
  State<_MonthPickerSheet> createState() => _MonthPickerSheetState();
}

class _MonthPickerSheetState extends State<_MonthPickerSheet> {
  late int _year;

  DateTime get _today => DateTime.parse(widget.today);
  DateTime? get _selected =>
      widget.month == null ? null : DateTime.parse('${widget.month}-01');
  int get _firstYear => widget.past ? 2000 : _today.year;
  int get _lastYear => widget.past ? _today.year : _today.year + 10;

  @override
  void initState() {
    super.initState();
    _year = (_selected?.year ?? _today.year).clamp(_firstYear, _lastYear);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final short = DateFormat.MMM('en_US');
    final full = DateFormat.yMMMM('en_US');
    final selected = _selected;

    Widget monthButton(int number) {
      final date = DateTime.utc(_year, number);
      final selectedMonth =
          selected?.year == date.year && selected?.month == number;
      final enabled =
          date.year != _today.year ||
          (widget.past ? number <= _today.month : number >= _today.month);
      final value = date.toIso8601String().substring(0, 7);
      return Expanded(
        child: Semantics(
          button: true,
          selected: selectedMonth,
          enabled: enabled,
          label: full.format(date),
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(10.br),
            onTap: enabled ? () => Navigator.of(context).pop(value) : null,
            child: Container(
              height: 44.sp,
              margin: EdgeInsets.all(3.sp),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selectedMonth
                    ? colors.accentText.withValues(alpha: 0.16)
                    : null,
                borderRadius: BorderRadius.circular(10.br),
              ),
              child: Text(
                short.format(date),
                style: AppTypography.textSmMedium.copyWith(
                  color: !enabled
                      ? colors.textPrimary.withValues(alpha: 0.32)
                      : selectedMonth
                      ? colors.accentText
                      : colors.textPrimary,
                  fontSize: 14.f,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.sp, 0, 16.sp, 16.sp),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous year',
                  icon: Icon(
                    Icons.chevron_left_rounded,
                    color: colors.textPrimary,
                  ),
                  onPressed: _year > _firstYear
                      ? () => setState(() => _year--)
                      : null,
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '$_year',
                      style: AppTypography.textMdMedium.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next year',
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textPrimary,
                  ),
                  onPressed: _year < _lastYear
                      ? () => setState(() => _year++)
                      : null,
                ),
              ],
            ),
            SizedBox(height: 4.h),
            for (var first = 1; first <= 12; first += 4)
              Row(
                children: [
                  for (var n = first; n < first + 4; n++) monthButton(n),
                ],
              ),
            SizedBox(height: 10.h),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(''),
                child: Text(
                  'All months',
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
