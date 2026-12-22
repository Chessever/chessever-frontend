import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/reports_pickers.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/eco_openings.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart';
import 'package:chessever2/widgets/game_filter/filter_popup_components.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/game_filter/wheel_range_filter.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/material.dart';

/// Shows the Reports filter dialog, the same glass panel and sections as the
/// tournament/Library game filter dialog, with every dimension of
/// `docs/reports_search_contract.md` §3.2. Returns the applied filters (types
/// and search stay on the page), or null when dismissed.
Future<ReportsQuery?> showReportsFilterDialog({
  required BuildContext context,
  required ReportsQuery currentQuery,
}) {
  return showAlertModal<ReportsQuery>(
    context: context,
    horizontalPadding: 0,
    child: ReportsFilterDialog(initialQuery: currentQuery.filtersOnly),
  );
}

class ReportsFilterDialog extends StatefulWidget {
  const ReportsFilterDialog({super.key, required this.initialQuery});

  final ReportsQuery initialQuery;

  @override
  State<ReportsFilterDialog> createState() => _ReportsFilterDialogState();
}

class _ReportsFilterDialogState extends State<ReportsFilterDialog> {
  late int? _fideId;
  late String? _playerName;
  late String? _color;
  late Set<String> _results;
  late Set<String> _playerResults;
  late Set<String> _timeControls;
  late Set<String> _titles;
  late Set<String> _tourIds;
  late String? _eventName;
  late int? _ratingMin;
  late int? _ratingMax;
  late String _ratingBasis;
  late DateTime? _dateFrom;
  late DateTime? _dateTo;
  late final TextEditingController _ecoText;
  late final TextEditingController _fedsText;
  String? _ecoError;

  static const _resultValues = ['white', 'black', 'draw'];
  static const _playerResultValues = ['win', 'draw', 'loss'];

  /// `unknown` (an event with no time control) only comes from a link. It is
  /// offered while the window shows such a link's filters, so it can be seen
  /// and switched off.
  late final List<String> _timeControlValues = [
    'standard',
    'rapid',
    'blitz',
    if (widget.initialQuery.timeControls.contains('unknown')) 'unknown',
  ];
  static const _titleValues = ['GM', 'IM', 'WGM', 'FM', 'WFM', 'CM', 'WCM', 'NM'];

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    _fideId = q.fideId;
    _playerName = q.playerName;
    _color = q.color;
    _results = Set.of(q.results);
    _playerResults = Set.of(q.playerResults);
    _timeControls = Set.of(q.timeControls);
    _titles = Set.of(q.titles);
    _tourIds = Set.of(q.tourIds);
    _eventName = q.eventName;
    _ratingMin = q.ratingMin;
    _ratingMax = q.ratingMax;
    _ratingBasis = q.ratingBasis;
    _dateFrom = q.dateFrom;
    _dateTo = q.dateTo;
    _ecoText = TextEditingController(text: q.eco.join(', '));
    _fedsText = TextEditingController(text: q.feds.join(', '));
  }

  @override
  void dispose() {
    _ecoText.dispose();
    _fedsText.dispose();
    super.dispose();
  }

  void _toggleIn(Set<String> values, String value) {
    HapticFeedbackService.selection();
    setState(() {
      if (!values.add(value)) values.remove(value);
    });
  }

  void _addEcoToken(String token) {
    if (token.isEmpty) return;
    final current = parseReportsEcoTokens(_ecoText.text).tokens;
    if (!current.contains(token)) current.add(token);
    _ecoText.text = current.join(', ');
    setState(() => _ecoError = null);
  }

  String? _ecoTokenFor(GameEcoFilter filter) {
    if (filter.isAll) return null;
    if (filter.isUnknownEco) return '?';
    final code = filter.code;
    if (code == null) return null;
    final family = EcoOpenings.getFamily(code);
    if (family != null) return '${family.rangeStart}-${family.rangeEnd}';
    return code;
  }

  void _clearPlayer() {
    HapticFeedbackService.selection();
    setState(() {
      _fideId = null;
      _playerName = null;
      _color = null;
      _playerResults = {};
    });
  }

  Future<void> _pickPlayer() async {
    HapticFeedbackService.buttonPress();
    final player = await showReportsPlayerPicker(context);
    if (player == null || !mounted) return;
    setState(() {
      _fideId = player.fideid;
      _playerName = player.name;
    });
  }

  Future<void> _pickEvent() async {
    HapticFeedbackService.buttonPress();
    final event = await showReportsEventPicker(context);
    if (event == null || !mounted) return;
    setState(() {
      _tourIds = Set.of(event.tourIds);
      _eventName = event.name;
    });
  }

  void _clearEvent() {
    HapticFeedbackService.selection();
    setState(() {
      _tourIds = {};
      _eventName = null;
    });
  }

  Future<void> _pickDate({required bool from}) async {
    HapticFeedbackService.buttonPress();
    final current = from ? _dateFrom : _dateTo;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year, now.month, now.day),
      firstDate: DateTime.utc(1970, 1, 1),
      lastDate: DateTime.utc(2100, 12, 31),
    );
    if (picked == null || !mounted) return;
    final day = DateTime.utc(picked.year, picked.month, picked.day);
    setState(() {
      if (from) {
        _dateFrom = day;
        if (_dateTo != null && day.isAfter(_dateTo!)) _dateTo = day;
      } else {
        _dateTo = day;
        if (_dateFrom != null && day.isBefore(_dateFrom!)) _dateFrom = day;
      }
    });
  }

  ReportsQuery _currentQuery() {
    final eco = parseReportsEcoTokens(_ecoText.text);
    final min = _ratingMin == null || _ratingMin! <= kReportsMinRating
        ? null
        : _ratingMin;
    final max = _ratingMax == null || _ratingMax! >= kReportsMaxRating
        ? null
        : _ratingMax;
    return ReportsQuery(
      fideId: _fideId,
      playerName: _fideId == null ? null : _playerName,
      color: _fideId == null ? null : _color,
      results: Set.unmodifiable(_results),
      playerResults: _fideId == null
          ? const <String>{}
          : Set.unmodifiable(_playerResults),
      timeControls: Set.unmodifiable(_timeControls),
      eco: eco.tokens,
      ratingMin: min,
      ratingMax: max,
      ratingBasis: _ratingBasis,
      feds: parseReportsFeds(_fedsText.text).toSet(),
      titles: Set.unmodifiable(_titles),
      tourIds: Set.unmodifiable(_tourIds),
      eventName: _tourIds.isEmpty ? null : _eventName,
      dateFrom: _dateFrom,
      dateTo: _dateTo,
    );
  }

  void _apply() {
    final eco = parseReportsEcoTokens(_ecoText.text);
    if (eco.error != null) {
      setState(() => _ecoError = eco.error);
      return;
    }
    HapticFeedbackService.buttonPress();
    Navigator.of(context).pop(_currentQuery());
  }

  void _reset() {
    HapticFeedbackService.buttonPress();
    Navigator.of(context).pop(const ReportsQuery());
  }

  @override
  Widget build(BuildContext context) {
    return PopupGlass(
      width: 320.w,
      constraints: BoxConstraints(maxHeight: 580.h),
      borderRadius: BorderRadius.circular(16.br),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(context),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FilterSectionLabel('Player'),
                  SizedBox(height: 8.h),
                  _playerRow(context),
                  SizedBox(height: 20.h),
                  _disabledSection(
                    context,
                    title: 'Colour',
                    enabled: _fideId != null,
                    child: FilterChoiceGrid<String>(
                      values: const ['white', 'black'],
                      label: (v) => v == 'white' ? 'White' : 'Black',
                      isSelected: (v) => _color == v,
                      onTap: (v) {
                        HapticFeedbackService.selection();
                        setState(() => _color = _color == v ? null : v);
                      },
                    ),
                  ),
                  SizedBox(height: 20.h),
                  _disabledSection(
                    context,
                    title: 'Player result',
                    enabled: _fideId != null,
                    child: FilterChoiceGrid<String>(
                      values: _playerResultValues,
                      label: (v) => switch (v) {
                        'win' => 'Win',
                        'draw' => 'Draw',
                        _ => 'Loss',
                      },
                      isSelected: _playerResults.contains,
                      onTap: (v) => _toggleIn(_playerResults, v),
                    ),
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Result'),
                  SizedBox(height: 8.h),
                  FilterChoiceGrid<String>(
                    values: _resultValues,
                    label: (v) => switch (v) {
                      'white' => 'White wins',
                      'black' => 'Black wins',
                      _ => 'Draw',
                    },
                    isSelected: _results.contains,
                    onTap: (v) => _toggleIn(_results, v),
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Time control'),
                  SizedBox(height: 8.h),
                  FilterChoiceGrid<String>(
                    values: _timeControlValues,
                    label: (v) => switch (v) {
                      'standard' => 'Classical',
                      'rapid' => 'Rapid',
                      'blitz' => 'Blitz',
                      _ => 'Unknown',
                    },
                    isSelected: _timeControls.contains,
                    onTap: (v) => _toggleIn(_timeControls, v),
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Opening (ECO)'),
                  SizedBox(height: 8.h),
                  EcoFilterDropdown(
                    value: GameEcoFilter.all,
                    onChanged: (filter) {
                      final token = _ecoTokenFor(filter);
                      if (token != null) _addEcoToken(token);
                    },
                  ),
                  SizedBox(height: 8.h),
                  TextField(
                    key: const ValueKey('reports_filter_eco'),
                    controller: _ecoText,
                    onChanged: (_) {
                      if (_ecoError != null) setState(() => _ecoError = null);
                    },
                    style: AppTypography.textSmRegular.copyWith(
                      color: context.colors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'B90, B20-B99 or ? for no ECO',
                      hintStyle: AppTypography.textXsRegular.copyWith(
                        color: context.colors.textTertiary,
                      ),
                      errorText: _ecoError,
                      filled: true,
                      fillColor: context.colors.surfaceRecessed,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10.br),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _smallToggle(
                      context,
                      label: 'No ECO',
                      selected: parseReportsEcoTokens(
                        _ecoText.text,
                      ).tokens.contains('?'),
                      onTap: () {
                        HapticFeedbackService.selection();
                        final tokens = parseReportsEcoTokens(
                          _ecoText.text,
                        ).tokens;
                        if (tokens.contains('?')) {
                          tokens.remove('?');
                        } else {
                          tokens.add('?');
                        }
                        _ecoText.text = tokens.join(', ');
                        setState(() => _ecoError = null);
                      },
                    ),
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Rating'),
                  SizedBox(height: 8.h),
                  FilterChoiceGrid<String>(
                    values: const ['average', 'max'],
                    label: (v) => v == 'average' ? 'Average' : 'Higher rated',
                    isSelected: (v) => _ratingBasis == v,
                    onTap: (v) {
                      HapticFeedbackService.selection();
                      setState(() => _ratingBasis = v);
                    },
                  ),
                  SizedBox(height: 8.h),
                  WheelRangeFilter(
                    minValue: kReportsMinRating.toDouble(),
                    maxValue: kReportsMaxRating.toDouble(),
                    currentStart: (_ratingMin ?? kReportsMinRating).toDouble(),
                    currentEnd: (_ratingMax ?? kReportsMaxRating).toDouble(),
                    divisions: 70,
                    onChanged: (value) {
                      setState(() {
                        _ratingMin = value.start.round();
                        _ratingMax = value.end.round();
                      });
                    },
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Federation'),
                  SizedBox(height: 8.h),
                  TextField(
                    key: const ValueKey('reports_filter_feds'),
                    controller: _fedsText,
                    textCapitalization: TextCapitalization.characters,
                    style: AppTypography.textSmRegular.copyWith(
                      color: context.colors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'IND, USA, GER',
                      hintStyle: AppTypography.textXsRegular.copyWith(
                        color: context.colors.textTertiary,
                      ),
                      filled: true,
                      fillColor: context.colors.surfaceRecessed,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10.br),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Title'),
                  SizedBox(height: 8.h),
                  FilterChoiceGrid<String>(
                    values: _titleValues,
                    label: (v) => v,
                    isSelected: _titles.contains,
                    onTap: (v) => _toggleIn(_titles, v),
                  ),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Event'),
                  SizedBox(height: 8.h),
                  _eventRow(context),
                  SizedBox(height: 20.h),
                  const FilterSectionLabel('Date (UTC)'),
                  SizedBox(height: 8.h),
                  _dateRow(context),
                  SizedBox(height: 16.h),
                ],
              ),
            ),
          ),
          _buttons(context),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20.w, 18.h, 12.w, 6.h),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          'Filters',
          style: AppTypography.textMdBold.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        IconButton(
          key: const ValueKey('reports_filter_close'),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(
            Icons.close_rounded,
            color: context.colors.textPrimary.withValues(alpha: 0.6),
            size: 20.ic,
          ),
        ),
      ],
    ),
  );

  Widget _playerRow(BuildContext context) {
    if (_fideId == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: _outlineButton(
          context,
          key: const ValueKey('reports_filter_player'),
          label: 'Choose player',
          icon: Icons.person_search_rounded,
          onTap: _pickPlayer,
        ),
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: context.colors.surfaceRecessed,
        borderRadius: BorderRadius.circular(10.br),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${_playerName ?? 'Player'} · $_fideId',
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            key: const ValueKey('reports_filter_player_clear'),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(minWidth: 32.w, minHeight: 32.h),
            onPressed: _clearPlayer,
            icon: Icon(
              Icons.close_rounded,
              size: 18.ic,
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _eventRow(BuildContext context) {
    if (_tourIds.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: _outlineButton(
          context,
          key: const ValueKey('reports_filter_event'),
          label: 'Choose event',
          icon: Icons.emoji_events_rounded,
          onTap: _pickEvent,
        ),
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: context.colors.surfaceRecessed,
        borderRadius: BorderRadius.circular(10.br),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _eventName ?? '${_tourIds.length} tours',
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            key: const ValueKey('reports_filter_event_clear'),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(minWidth: 32.w, minHeight: 32.h),
            onPressed: _clearEvent,
            icon: Icon(
              Icons.close_rounded,
              size: 18.ic,
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateRow(BuildContext context) => Row(
    children: [
      Expanded(
        child: _dateButton(
          context,
          key: const ValueKey('reports_filter_date_from'),
          label: _dateFrom == null ? 'From' : formatReportDay(_dateFrom!),
          onTap: () => _pickDate(from: true),
          onClear: _dateFrom == null
              ? null
              : () => setState(() => _dateFrom = null),
        ),
      ),
      SizedBox(width: 8.w),
      Expanded(
        child: _dateButton(
          context,
          key: const ValueKey('reports_filter_date_to'),
          label: _dateTo == null ? 'To' : formatReportDay(_dateTo!),
          onTap: () => _pickDate(from: false),
          onClear: _dateTo == null
              ? null
              : () => setState(() => _dateTo = null),
        ),
      ),
    ],
  );

  Widget _dateButton(
    BuildContext context, {
    required Key key,
    required String label,
    required VoidCallback onTap,
    required VoidCallback? onClear,
  }) => Material(
    color: context.colors.surfaceRecessed,
    borderRadius: BorderRadius.circular(10.br),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(10.br),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 12.h),
        child: Row(
          children: [
            Icon(
              Icons.calendar_today_rounded,
              size: 16.ic,
              color: context.colors.textSecondary,
            ),
            SizedBox(width: 6.w),
            Expanded(
              child: Text(
                label,
                style: AppTypography.textXsMedium.copyWith(
                  color: context.colors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onClear != null)
              GestureDetector(
                onTap: onClear,
                child: Icon(
                  Icons.close_rounded,
                  size: 16.ic,
                  color: context.colors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _outlineButton(
    BuildContext context, {
    required Key key,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) => OutlinedButton.icon(
    key: key,
    onPressed: onTap,
    icon: Icon(icon, size: 18.ic),
    label: Text(label),
    style: OutlinedButton.styleFrom(
      foregroundColor: context.colors.textPrimary,
      backgroundColor: context.colors.surfaceRecessed,
      side: BorderSide.none,
      minimumSize: Size(0, 44.h),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.br)),
      textStyle: AppTypography.textXsMedium,
    ),
  );

  Widget _smallToggle(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      constraints: const BoxConstraints(minHeight: 36),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: selected ? kPrimaryColor : context.colors.surfaceRecessed,
        borderRadius: BorderRadius.circular(8.br),
      ),
      child: Text(
        label,
        style: AppTypography.textXsMedium.copyWith(
          color: selected ? kBlackColor : context.colors.textPrimary,
        ),
      ),
    ),
  );

  Widget _disabledSection(
    BuildContext context, {
    required String title,
    required bool enabled,
    required Widget child,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FilterSectionLabel(title),
      if (!enabled) ...[
        SizedBox(height: 4.h),
        Text(
          'Pick a player first',
          style: AppTypography.textXsRegular.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ],
      SizedBox(height: 8.h),
      Opacity(
        opacity: enabled ? 1 : 0.45,
        child: IgnorePointer(ignoring: !enabled, child: child),
      ),
    ],
  );

  Widget _buttons(BuildContext context) => Padding(
    padding: EdgeInsets.all(20.sp),
    child: Row(
      children: [
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: OutlinedButton(
              key: const ValueKey('reports_filter_reset'),
              onPressed: _reset,
              style: OutlinedButton.styleFrom(
                foregroundColor: context.colors.textPrimary,
                backgroundColor: Colors.transparent,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.br),
                ),
              ),
              child: Text(
                'Reset',
                style: AppTypography.textSmBold.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: ElevatedButton(
              key: const ValueKey('reports_filter_apply'),
              onPressed: _apply,
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimaryColor,
                foregroundColor: context.colors.inkOnAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.br),
                ),
              ),
              child: Text(
                'Apply Filters',
                style: AppTypography.textSmBold.copyWith(
                  color: context.colors.inkOnAccent,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
