import 'package:chessever2/widgets/game_filter/game_filter_choice_chips.dart';
import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart';
import 'package:chessever2/widgets/game_filter/rating_tier_filter.dart';
import 'package:chessever2/widgets/game_filter/wheel_range_filter.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/material.dart';

/// Shows the game filter dialog and returns the selected filter or null if cancelled

Future<GameFilter?> showGameFilterDialog({
  required BuildContext context,
  required GameFilter currentFilter,
  bool showFormatFilter = true,
  bool showLiveFilter = true,
  bool showResultFilter = true,
  bool showTimeControlFilter = true,
  bool showSortSection = false,
  bool showColorFilter = true,
  bool showSortDirection = true,
  bool showLevelFilter = true,
  bool showYearFilter = true,
  bool showOpeningFilter = false,
  bool showFinishFilter = false,
  bool showRatingRange = false,
  bool showChess960Filter = false,
  bool allowMultiSort = false,
  List<RatingTier>? levelTiers,
}) {
  return showAlertModal<GameFilter>(
    context: context,
    horizontalPadding: 0,
    child: GameFilterDialog(
      initialFilter: currentFilter,
      showFormatFilter: showFormatFilter,
      showLiveFilter: showLiveFilter,
      showResultFilter: showResultFilter,
      showTimeControlFilter: showTimeControlFilter,
      showSortSection: showSortSection,
      showColorFilter: showColorFilter,
      showSortDirection: showSortDirection,
      showLevelFilter: showLevelFilter,
      showYearFilter: showYearFilter,
      showOpeningFilter: showOpeningFilter,
      showFinishFilter: showFinishFilter,
      showRatingRange: showRatingRange,
      showChess960Filter: showChess960Filter,
      allowMultiSort: allowMultiSort,
      levelTiers: levelTiers,
    ),
  );
}

class GameFilterDialog extends StatefulWidget {
  const GameFilterDialog({
    super.key,
    required this.initialFilter,
    this.showFormatFilter = true,
    this.showLiveFilter = true,
    this.showResultFilter = true,
    this.showTimeControlFilter = true,
    this.showSortSection = false,
    this.showColorFilter = true,
    this.showSortDirection = true,
    this.showLevelFilter = true,
    this.showYearFilter = true,
    this.showOpeningFilter = false,
    this.showFinishFilter = false,
    this.showRatingRange = false,
    this.showChess960Filter = false,
    this.allowMultiSort = false,
    this.levelTiers,
  });

  final GameFilter initialFilter;
  final bool showFormatFilter;
  final bool showLiveFilter;
  final bool showResultFilter;

  /// Hidden when the surrounding context already pins a time control (e.g. a
  /// smart event generated from a Blitz/Rapid/Classical filter).
  final bool showTimeControlFilter;
  final bool showSortSection;
  // Database/My-Likes contexts hide the Color filter and the asc/desc sort
  // direction toggle (sort stays Date-style descending). Other screens keep
  // both (defaults true).
  final bool showColorFilter;
  final bool showSortDirection;
  final bool showLevelFilter;
  final bool showYearFilter;
  final bool showOpeningFilter;
  final bool showFinishFilter;
  final bool showRatingRange;

  /// For a screen that leaves Chess960 out until the reader adds it.
  final bool showChess960Filter;
  final bool allowMultiSort;

  /// The Level chips offered, strongest first; the app-wide
  /// [RatingTierFilter.tiers] when null. A smart event passes its own
  /// tiers, so a Super GM floor (2700) comes back as 2700.
  final List<RatingTier>? levelTiers;

  @override
  State<GameFilterDialog> createState() => _GameFilterDialogState();
}

class _GameFilterDialogState extends State<GameFilterDialog> {
  late GameResultFilter _result;
  late GameEcoFilter _eco;
  late GameFinishFilter _finish;
  late RangeValues _ratingRange;
  late GameColorFilter _color;
  late GameTimeControlFilter _timeControl;
  late bool _addChess960;
  late GameOnlineFilter _online;
  late GameLiveFilter _live;
  late RangeValues _yearRange;
  late int? _selectedMinRating;
  late List<GameSortCriterion> _sorts;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _result = widget.initialFilter.result;
    _addChess960 = widget.initialFilter.addChess960;
    _eco = widget.initialFilter.eco;
    _finish = widget.initialFilter.finish;
    _ratingRange = RangeValues(
      widget.initialFilter.minRating.toDouble(),
      widget.initialFilter.maxRating.toDouble(),
    );
    _color = widget.initialFilter.color;
    _timeControl = widget.initialFilter.timeControl;
    _online = widget.initialFilter.online;
    _live = widget.initialFilter.live;
    _yearRange = RangeValues(
      widget.initialFilter.minYear.toDouble(),
      widget.initialFilter.maxYear.toDouble(),
    );
    _selectedMinRating = RatingTierFilter.normalizeMinRating(
      widget.initialFilter.minRating,
      among: widget.levelTiers ?? RatingTierFilter.tiers,
    );
    _sorts = List<GameSortCriterion>.of(widget.initialFilter.sorts);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dialogWidth = 320.w;
    return _buildDialogCard(context, dialogWidth);
  }

  Widget _buildDialogCard(BuildContext context, double dialogWidth) {
    return PopupGlass(
      width: dialogWidth,
      constraints: BoxConstraints(maxHeight: 580.h),
      borderRadius: BorderRadius.circular(16.br),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildHeader(),
          Expanded(
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility: true,
              radius: Radius.circular(4.br),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(overscroll: false, scrollbars: false),
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Status (Live / Completed) — top priority when shown.
                    // In database/My-Likes contexts the caller drops this
                    // (saved games are always finished); Sort controls render
                    // independently via [showSortSection], so contexts that
                    // keep Status (e.g. smart events) can still offer Sort.
                    if (widget.showLiveFilter) ...[
                      _sectionLabel('Status'),
                      SizedBox(height: 8.h),
                      _chipGrid<GameLiveFilter>(
                        values: GameLiveFilter.values,
                        selected: _live,
                        label: (v) =>
                            v == GameLiveFilter.all ? 'All' : v.displayText,
                        onTap: (v) {
                          HapticFeedbackService.selection();
                          setState(() {
                            _live = v;
                            if (v == GameLiveFilter.live) {
                              _result = GameResultFilter.all;
                              _yearRange = RangeValues(
                                GameFilter.defaultMinYear.toDouble(),
                                DateTime.now().year.toDouble(),
                              );
                            }
                          });
                        },
                      ),
                      SizedBox(height: 20.h),
                    ],
                    if (widget.showSortSection) ...[
                      _buildSortSection(),
                      SizedBox(height: 20.h),
                    ],

                    // 2. Time Control
                    if (widget.showTimeControlFilter) ...[
                      _sectionLabel('Time Control'),
                      SizedBox(height: 8.h),
                      _chipGrid<GameTimeControlFilter>(
                        values: GameTimeControlFilter.values,
                        selected: _timeControl,
                        label: (v) => v == GameTimeControlFilter.all
                            ? 'All'
                            : v.displayText,
                        onTap: (v) {
                          HapticFeedbackService.selection();
                          setState(() => _timeControl = v);
                        },
                      ),
                      SizedBox(height: 20.h),
                    ],

                    if (widget.showChess960Filter) ...[
                      _sectionLabel('Chess960 (Freestyle)'),
                      SizedBox(height: 8.h),
                      _chipGrid<bool>(
                        values: const [false, true],
                        selected: _addChess960,
                        label: (add) => add ? 'Include' : 'Leave out',
                        onTap: (add) {
                          HapticFeedbackService.selection();
                          setState(() => _addChess960 = add);
                        },
                      ),
                      if (_addChess960 &&
                          _timeControl != GameTimeControlFilter.all) ...[
                        SizedBox(height: 8.h),
                        Text(
                          'Chess960 games show when Time Control is All.',
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                      SizedBox(height: 20.h),
                    ],

                    if (widget.showOpeningFilter) ...[
                      _sectionLabel('Opening'),
                      SizedBox(height: 8.h),
                      EcoFilterDropdown(
                        value: _eco,
                        onChanged: (value) => setState(() => _eco = value),
                      ),
                      SizedBox(height: 20.h),
                    ],
                    if (widget.showFinishFilter) ...[
                      _sectionLabel('Game length'),
                      SizedBox(height: 8.h),
                      _chipGrid<GameFinishFilter>(
                        values: GameFinishFilter.values,
                        selected: _finish,
                        label: (value) => value.displayText,
                        onTap: (value) => setState(() => _finish = value),
                      ),
                      SizedBox(height: 20.h),
                    ],
                    if (widget.showRatingRange) ...[
                      _sectionLabel('Average rating'),
                      SizedBox(height: 8.h),
                      _rangeSliderCard(
                        values: _ratingRange,
                        min: 0,
                        max: GameFilter.absoluteMaxRating.toDouble(),
                        divisions: 70,
                        onChanged: (value) =>
                            setState(() => _ratingRange = value),
                      ),
                      SizedBox(height: 20.h),
                    ],
                    // 3. Level
                    if (widget.showLevelFilter) ...[
                      _sectionLabel('Level'),
                      SizedBox(height: 8.h),
                      RatingTierFilter(
                        tierOptions: widget.levelTiers,
                        selectedMinRating: _selectedMinRating,
                        onChanged: (value) {
                          HapticFeedbackService.selection();
                          setState(() => _selectedMinRating = value);
                        },
                      ),
                      SizedBox(height: 20.h),
                    ],

                    // 4. Result (box grid)
                    if (widget.showResultFilter) ...[
                      _sectionLabel('Result'),
                      SizedBox(height: 8.h),
                      _chipGrid<GameResultFilter>(
                        values: GameResultFilter.values,
                        selected: _result,
                        label: (v) =>
                            v == GameResultFilter.all ? 'All' : v.displayText,
                        isEnabled: (v) =>
                            _live != GameLiveFilter.live ||
                            v == GameResultFilter.all,
                        onTap: (v) {
                          HapticFeedbackService.selection();
                          setState(() => _result = v);
                        },
                      ),
                      if (_live == GameLiveFilter.live) ...[
                        SizedBox(height: 8.h),
                        Text(
                          'Live games have no final result.',
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                      SizedBox(height: 20.h),
                    ],

                    // 5. Color (box grid) — hidden in database/My-Likes
                    // contexts via [showColorFilter].
                    if (widget.showColorFilter) ...[
                      _sectionLabel('Color'),
                      SizedBox(height: 8.h),
                      _chipGrid<GameColorFilter>(
                        values: GameColorFilter.values,
                        selected: _color,
                        label: (v) =>
                            v == GameColorFilter.all ? 'All' : v.displayText,
                        onTap: (v) {
                          HapticFeedbackService.selection();
                          setState(() => _color = v);
                        },
                      ),
                      SizedBox(height: 20.h),
                    ],

                    // 6. Format (online/OTB) — only when caller enables it
                    if (widget.showFormatFilter) ...[
                      _sectionLabel('Format'),
                      SizedBox(height: 8.h),
                      _chipGrid<GameOnlineFilter>(
                        values: GameOnlineFilter.values,
                        selected: _online,
                        label: (v) =>
                            v == GameOnlineFilter.all ? 'All' : v.displayText,
                        onTap: (v) {
                          HapticFeedbackService.selection();
                          setState(() => _online = v);
                        },
                      ),
                      SizedBox(height: 20.h),
                    ],

                    // 7. Year range
                    if (widget.showYearFilter) ...[
                      _sectionLabel('Year'),
                      SizedBox(height: 8.h),
                      KeyedSubtree(
                        key: const ValueKey('game-filter-year-control'),
                        child: IgnorePointer(
                          key: const ValueKey(
                            'game-filter-year-ignore-pointer',
                          ),
                          ignoring: _live == GameLiveFilter.live,
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 150),
                            opacity: _live == GameLiveFilter.live ? 0.55 : 1,
                            child: _rangeSliderCard(
                              values: _yearRange,
                              min: GameFilter.absoluteMinYear.toDouble(),
                              max: DateTime.now().year.toDouble(),
                              divisions:
                                  DateTime.now().year -
                                  GameFilter.absoluteMinYear,
                              onChanged: (v) => setState(() => _yearRange = v),
                            ),
                          ),
                        ),
                      ),
                      if (_live == GameLiveFilter.live) ...[
                        SizedBox(height: 8.h),
                        Text(
                          'Live games are always from today.',
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                      SizedBox(height: 12.h),
                    ],
                  ],
                ),
              ),
            ),
            ),
          ),
          _buildButtons(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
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
  }

  Widget _buildButtons() {
    return Padding(
      padding: EdgeInsets.all(20.sp),
      child: Row(
        children: [
          // Reset button
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: OutlinedButton(
                onPressed: _resetFilters,
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.colors.textPrimary,
                  // Text on the glass, as it was on the opaque panel.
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
          // Apply button
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FilledButton(
                onPressed: _applyFilters,
                style: mainButtonStyle(context),
                child: const MainButtonLabel('Apply Filters'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Builds a [GameFilter] from the dialog's current local field state.
  /// Single source of truth for both Apply (what we return) and the
  /// "is anything active?" check that gates the Clear affordance — so adding
  /// a new field can't leave the two out of sync.
  GameFilter _currentLocalFilter() {
    return GameFilter(
      result: _result,
      eco: widget.showOpeningFilter ? _eco : GameEcoFilter.all,
      finish: widget.showFinishFilter ? _finish : GameFinishFilter.all,
      // Color hidden → never carry a stale color filter (no UI to clear it).
      color: widget.showColorFilter ? _color : GameColorFilter.all,
      // Same rule for a hidden Time Control section.
      timeControl: widget.showTimeControlFilter
          ? _timeControl
          : GameTimeControlFilter.all,
      addChess960: widget.showChess960Filter && _addChess960,
      online: _online,
      live: _live,
      minYear: widget.showYearFilter
          ? _yearRange.start.round()
          : GameFilter.defaultMinYear,
      maxYear: widget.showYearFilter
          ? _yearRange.end.round()
          : DateTime.now().year,
      minRating: widget.showRatingRange
          ? _ratingRange.start.round()
          : widget.showLevelFilter
          ? _selectedMinRating ?? GameFilter.defaultMinRating
          : GameFilter.defaultMinRating,
      maxRating: widget.showRatingRange
          ? _ratingRange.end.round()
          : GameFilter.absoluteMaxRating,
      sorts: widget.showSortSection ? _sorts : const [],
    );
  }

  /// True when any filter or sort differs from the default — i.e. there is
  /// something for Clear to clear.
  bool get _hasAnythingToClear {
    final f = _currentLocalFilter();
    return f.hasActiveFilters || f.hasActiveSorts;
  }

  void _resetFilters() {
    HapticFeedbackService.buttonPress();
    // Return the default filter immediately (clears all filters) and close.
    Navigator.of(context).pop(GameFilter.defaultFilter());
  }

  /// Clear ALL filters and sorts in place, without closing the dialog — the
  /// in-dialog twin of Reset. Mirrors [GameFilter.defaultFilter] field-for-field
  /// so nothing is left behind (Reset previously cleared everything but Clear
  /// only cleared sorts).
  void _clearFilters() {
    FocusScope.of(context).unfocus();
    HapticFeedbackService.selection();
    setState(() {
      _result = GameResultFilter.all;
      _eco = GameEcoFilter.all;
      _finish = GameFinishFilter.all;
      _ratingRange = const RangeValues(0, GameFilter.absoluteMaxRating * 1.0);
      _color = GameColorFilter.all;
      _timeControl = GameTimeControlFilter.all;
      _online = GameOnlineFilter.all;
      _live = GameLiveFilter.all;
      _yearRange = RangeValues(
        GameFilter.defaultMinYear.toDouble(),
        DateTime.now().year.toDouble(),
      );
      _selectedMinRating = RatingTierFilter.normalizeMinRating(
        GameFilter.defaultMinRating,
        among: widget.levelTiers ?? RatingTierFilter.tiers,
      );
      _sorts = const [];
    });
  }

  void _applyFilters() {
    FocusScope.of(context).unfocus();
    HapticFeedbackService.buttonPress();
    Navigator.of(context).pop(_currentLocalFilter());
  }

  String _sortFieldLabel(GamebaseSortField f) {
    switch (f) {
      case GamebaseSortField.date:
        return 'Date';
      case GamebaseSortField.whiteElo:
        return 'White Elo';
      case GamebaseSortField.blackElo:
        return 'Black Elo';
      case GamebaseSortField.avgElo:
        return 'Avg Elo';
    }
  }

  /// Single-key sort picker. Only ONE field can be active at a time — tapping
  /// a different field replaces the current sort. Tapping the active field
  /// cycles its direction (descending → ascending → removed) when direction is
  /// enabled, otherwise just toggles it off. (Kept as a 0/1-length list so the
  /// filter model and its consumers stay unchanged.)
  void _cycleSort(GamebaseSortField field) {
    HapticFeedbackService.selection();
    setState(() {
      final index = _sorts.indexWhere((s) => s.field == field);
      if (index < 0) {
        // A new field replaces any existing sort — single-select.
        _sorts = [
          if (widget.allowMultiSort) ..._sorts,
          GameSortCriterion(field: field),
        ];
        return;
      }
      final current = _sorts[index];
      if (widget.showSortDirection &&
          current.direction == GamebaseSortDirection.desc) {
        _sorts = [
          for (final sort in _sorts)
            if (sort.field == field)
              current.copyWith(direction: GamebaseSortDirection.asc)
            else if (widget.allowMultiSort)
              sort,
        ];
        return;
      }
      _sorts = widget.allowMultiSort
          ? _sorts.where((sort) => sort.field != field).toList()
          : const [];
    });
  }

  Widget _buildSortSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _sectionLabel('Sort'),
            const Spacer(),
            // Dialog-level Clear (Sort is the top section in sort-enabled
            // dialogs, so this reads as a global clear). Wipes every filter
            // AND sort in place — the no-close twin of Reset — and shows
            // whenever anything is non-default, not only when a sort is set.
            if (_hasAnythingToClear)
              GestureDetector(
                onTap: _clearFilters,
                child: Text(
                  'Clear',
                  style: AppTypography.textXsBold.copyWith(
                    color: context.colors.accentText,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 8.h),
        _adaptiveChipLayout(
          measureLabels: GamebaseSortField.values.map(_sortFieldLabel).toList(),
          extraPerChip: widget.showSortDirection ? 4.w + 12.ic : 0,
          chipsBuilder: (expanded) => GamebaseSortField.values
              .map((f) => _buildSortChip(f, expanded: expanded))
              .toList(),
        ),
        if (widget.allowMultiSort) ...[
          const SizedBox(height: 8),
          Text(
            'Choose keys in priority order. Tap again to change direction.',
            style: AppTypography.textXsRegular.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSortChip(GamebaseSortField field, {required bool expanded}) {
    final index = _sorts.indexWhere((s) => s.field == field);
    final isSelected = index >= 0;
    final criterion = isSelected ? _sorts[index] : null;

    return GestureDetector(
      onTap: () => _cycleSort(field),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        constraints: const BoxConstraints(minHeight: 44),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        alignment: expanded ? Alignment.center : null,
        decoration: BoxDecoration(
          color: isSelected ? kPrimaryColor : context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(8.br),
        ),
        // The direction-arrow slot keeps a FIXED footprint whether or not the
        // chip is selected, so toggling only swaps slot CONTENT (and color),
        // never the chip's size — no Wrap reflow / sibling jump.
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                widget.allowMultiSort && isSelected
                    ? '${index + 1}. ${_sortFieldLabel(field)}'
                    : _sortFieldLabel(field),
                style: AppTypography.textXsMedium.copyWith(
                  color: isSelected ? kBlackColor : context.colors.textPrimary,
                ),
              ),
            ),
            if (widget.showSortDirection) ...[
              SizedBox(width: 4.w),
              // Direction arrow slot (reserved even when unselected).
              SizedBox(
                width: 12.ic,
                height: 12.ic,
                child: isSelected
                    ? Icon(
                        criterion!.direction == GamebaseSortDirection.asc
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        size: 12.ic,
                        color: kBlackColor,
                      )
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: AppTypography.textSmMedium.copyWith(
        color: context.colors.textPrimary,
        letterSpacing: 0.3,
      ),
    );
  }

  /// Lays a section's chips on one content-hugging row when they fit;
  /// otherwise switches to a tidy two-per-row grid of equal-width cells.
  /// A ragged Wrap (three chips plus one dangling onto the next line) reads
  /// as misalignment in a 320-wide dialog, so overflow always realigns to
  /// the grid. [extraPerChip] accounts for non-text chip content (e.g. the
  /// sort chips' reserved direction-arrow slot).
  Widget _adaptiveChipLayout({
    required List<String> measureLabels,
    required List<Widget> Function(bool expanded) chipsBuilder,
    double extraPerChip = 0,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScaler = MediaQuery.textScalerOf(context);
        var total = 8.w * (measureLabels.length - 1);
        double widest = 0;
        for (final label in measureLabels) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: AppTypography.textXsMedium),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
          )..layout();
          final width = painter.width + 28.w + extraPerChip;
          total += width;
          if (width > widest) widest = width;
        }

        if (total <= constraints.maxWidth) {
          return Wrap(
            spacing: 8.w,
            runSpacing: 8.h,
            children: chipsBuilder(false),
          );
        }

        final chips = chipsBuilder(true);
        if (widest > (constraints.maxWidth - 8.w) / 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < chips.length; i++) ...[
                if (i > 0) SizedBox(height: 8.h),
                chips[i],
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < chips.length; i += 2) ...[
              if (i > 0) SizedBox(height: 8.h),
              Row(
                children: [
                  Expanded(child: chips[i]),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: i + 1 < chips.length
                        ? chips[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _chipGrid<T>({
    required List<T> values,
    required T selected,
    required String Function(T) label,
    required ValueChanged<T> onTap,
    bool Function(T)? isEnabled,
  }) => GameFilterChoiceChips<T>(
    values: values,
    selected: selected,
    label: label,
    onTap: onTap,
    isEnabled: isEnabled,
  );

  Widget _rangeSliderCard({
    required RangeValues values,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<RangeValues> onChanged,
  }) {
    return WheelRangeFilter(
      minValue: min,
      maxValue: max,
      currentStart: values.start,
      currentEnd: values.end,
      divisions: divisions,
      onChanged: onChanged,
    );
  }
}
