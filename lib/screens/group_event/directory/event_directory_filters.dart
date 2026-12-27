import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The scope cycle behind the Events page's floating tristate button:
/// Major Events -> All Events -> Chess.com -> Major Events.
EventDirectoryFilter nextEventDirectoryFilter(EventDirectoryFilter filter) =>
    switch (filter) {
      EventDirectoryFilter.all => EventDirectoryFilter.fide,
      EventDirectoryFilter.fide => EventDirectoryFilter.chesscom,
      EventDirectoryFilter.chesscom => EventDirectoryFilter.all,
    };

/// The icon the scope's floating button wears for each choice.
IconData eventDirectoryFilterIcon(EventDirectoryFilter filter) =>
    switch (filter) {
      EventDirectoryFilter.all => Icons.emoji_events_outlined,
      EventDirectoryFilter.fide => Icons.public,
      EventDirectoryFilter.chesscom => Icons.bolt,
    };

/// Opens the Past and Upcoming month picker. Resolves to `YYYY-MM`, an
/// empty string for "All months", or null when dismissed.
Future<String?> showEventMonthPicker(
  BuildContext context, {
  required String? month,
  required String today,
  required bool past,
}) {
  return showModalBottomSheet<String?>(
    context: context,
    backgroundColor: context.colors.surface,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _MonthPickerSheet(month: month, today: today, past: past),
  );
}

/// The short label the month floating button announces for a selected month.
String eventMonthLabel(String? month) {
  if (month == null) return 'Month';
  return DateFormat.yMMM('en_US').format(DateTime.parse('$month-01'));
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
