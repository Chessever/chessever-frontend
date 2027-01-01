import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_context.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
import 'package:chessever2/repository/engine_settings/models/engine_settings_model.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever2/utils/unsaved_columns.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Enum to identify which engine component is making the analysis request
enum EngineComponent {
  evaluationGauge,
  principalVariation,
  moveImpact,
  cascadeEval,
}

/// Track the progress of an engine search
class EngineSearchProgress {
  // Stockfish depth overlay should never appear lower than D:08, even when the
  // engine is just starting a fresh search on a new position.
  static const int minReportDepth = 8;

  EngineSearchProgress({
    required this.depth,
    required this.kiloNodes,
    this.fenFragment = '',
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  final int depth;
  final int kiloNodes;
  final String fenFragment;
  final DateTime timestamp;

  EngineSearchProgress copyWith({
    int? depth,
    int? kiloNodes,
    String? fenFragment,
    DateTime? timestamp,
  }) {
    return EngineSearchProgress(
      depth: depth ?? this.depth,
      kiloNodes: kiloNodes ?? this.kiloNodes,
      fenFragment: fenFragment ?? this.fenFragment,
      timestamp: timestamp ?? this.timestamp,
    );
  }
}

String _componentLabel(EngineComponent component) {
  switch (component) {
    case EngineComponent.evaluationGauge:
      return 'EvaluationGauge';
    case EngineComponent.principalVariation:
      return 'PrincipalVariation';
    case EngineComponent.moveImpact:
      return 'MoveImpact';
    case EngineComponent.cascadeEval:
      return 'CascadeEval';
  }
}

/// Provider to track engine depth for each component
class EngineDepthTrackerNotifier
    extends StateNotifier<Map<EngineComponent, EngineSearchProgress>> {
  EngineDepthTrackerNotifier() : super(const {});

  void update({
    required EngineComponent component,
    required EngineSearchProgress progress,
    String? context,
    bool allowDecrease = true,
  }) {
    final existing = state[component];
    if (!allowDecrease &&
        existing != null &&
        progress.depth <= existing.depth) {
      state = {
        ...state,
        component: existing.copyWith(timestamp: progress.timestamp),
      };
      return;
    }
    // final label = _componentLabel(component);
    // final fragment = progress.fenFragment;
    // final fragmentLength = fragment.length < 20 ? fragment.length : 20;
    // final fragmentPreview = fragment.substring(0, fragmentLength);
    // final fragmentSuffix = fragment.length > fragmentLength ? '...' : '';
    // final fenInfo =
    //     fragment.isEmpty ? '' : ' ($fragmentPreview$fragmentSuffix)';
    // final ctx = (context == null || context.isEmpty) ? '' : ' [$context]';
    state = {...state, component: progress};
  }

  void clear(EngineComponent component, {String? reason}) {
    if (!state.containsKey(component)) return;
    final label = _componentLabel(component);
    final ctx = (reason == null || reason.isEmpty) ? '' : ' ($reason)';
    debugPrint('🧠 DepthTracker: cleared $label$ctx');
    state = Map.from(state)..remove(component);
  }

  void clearAll({String? reason}) {
    if (state.isEmpty) return;
    final ctx = (reason == null || reason.isEmpty) ? '' : ' ($reason)';
    debugPrint('🧠 DepthTracker: cleared all$ctx');
    state = const {};
  }
}

final engineDepthTrackerProvider =
    StateNotifierProvider<
      EngineDepthTrackerNotifier,
      Map<EngineComponent, EngineSearchProgress>
    >((ref) => EngineDepthTrackerNotifier());

/// Represents the most relevant engine depth snapshot at a moment in time.
class EngineDepthSnapshot {
  final EngineComponent component;
  final EngineSearchProgress progress;

  const EngineDepthSnapshot({required this.component, required this.progress});
}

/// Priority order for selecting the most relevant engine component.
const List<EngineComponent> _engineDepthPriority = <EngineComponent>[
  EngineComponent.evaluationGauge,
  EngineComponent.principalVariation,
  EngineComponent.cascadeEval,
  EngineComponent.moveImpact,
];

/// Central provider exposing the latest engine depth snapshot regardless of source.
final engineDepthStatusProvider = Provider<EngineDepthSnapshot?>((ref) {
  final depthMap = ref.watch(engineDepthTrackerProvider);
  if (depthMap.isEmpty) {
    return null;
  }

  for (final component in _engineDepthPriority) {
    final progress = depthMap[component];
    if (progress != null) {
      return EngineDepthSnapshot(component: component, progress: progress);
    }
  }

  // Fallback: return the most recent entry by timestamp when priority components are absent
  EngineComponent? latestComponent;
  EngineSearchProgress? latestProgress;
  for (final entry in depthMap.entries) {
    if (latestProgress == null ||
        entry.value.timestamp.isAfter(latestProgress.timestamp)) {
      latestComponent = entry.key;
      latestProgress = entry.value;
    }
  }

  if (latestComponent == null || latestProgress == null) {
    return null;
  }

  return EngineDepthSnapshot(
    component: latestComponent,
    progress: latestProgress,
  );
});

/// How engine principal-variation lines are laid out everywhere in the app
/// (board screen + Library opening explorer). Index order must match the
/// `engine_lines_view_index` column: 0 = cards, 1 = list.
enum EngineLinesView {
  /// ChessEver style — horizontally swipeable PV cards.
  cards,

  /// Traditional style — vertical, one line per row (default).
  list,
}

/// Map a persisted integer index to [EngineLinesView], defaulting to list.
EngineLinesView engineLinesViewFromIndex(int? index) {
  if (index == null || index < 0 || index >= EngineLinesView.values.length) {
    return EngineLinesView.list;
  }
  return EngineLinesView.values[index];
}

/// Which engine fills the board's evaluation bar, engine lines and arrows.
/// On the account (`user_engine_settings.engine_source`, null read as
/// Stockfish), cached on the device. Phone only: desktop and the site show
/// both side by side.
enum EngineSource {
  /// The strongest moves (local Stockfish and cached evaluations).
  stockfish,

  /// The moves a player of the game's level is likely to choose, with their
  /// chances (Toby, through Gamebase).
  toby,
}

/// Map a cached name to [EngineSource], defaulting to Stockfish.
EngineSource engineSourceFromName(Object? name) {
  for (final source in EngineSource.values) {
    if (source.name == name) return source;
  }
  return EngineSource.stockfish;
}

/// Automatic arrow source when the broadcast board runs both engines.
enum BothEngineArrows { stockfish, toby, off }

/// Engine settings configuration class
class EngineSettings {
  const EngineSettings({
    this.showEngineGauge = true,
    this.independentGaugeControls = false,
    this.showEngineGaugeOnBoard = true,
    this.showEngineGaugeInGrid = true,
    this.showDepthOverlay = true,
    this.showPvArrows = true,
    this.showEngineAnalysis = true,
    this.searchTimeIndex = 0,
    this.engineLinesView = EngineLinesView.list,
    this.engineSource = EngineSource.stockfish,
    this.showBothEngines = false,
    this.showTobyGaugeInBoth = false,
    this.showTobyLines = true,
    this.tobyLineCountOverride,
    this.bothEngineArrowsOverride,
    this.boardEngineSetupCustomized = false,
    this.pinnedDefaultStockfishCount = false,
    this.tobyEnabled = true,
    int principalVariationIndex = defaultLineCountIndex,
    int maxArrowsOnBoard = 2, // Default to 3 arrows (index 2)
  }) : principalVariationIndex = principalVariationIndex < 0
           ? 0
           : (principalVariationIndex >
                     4 // Max index is 4 (we have 5 labels: 0-4)
                 ? 4
                 : principalVariationIndex),
       maxArrowsOnBoard = maxArrowsOnBoard < 0
           ? 0
           : (maxArrowsOnBoard > 4 ? 4 : maxArrowsOnBoard);

  final bool showEngineGauge;
  final bool independentGaugeControls;
  final bool showEngineGaugeOnBoard;
  final bool showEngineGaugeInGrid;

  bool get shouldShowEngineGaugeOnBoard =>
      (showEngineGauge || independentGaugeControls) && showEngineGaugeOnBoard;

  bool get shouldShowEngineGaugeInGrid =>
      (showEngineGauge || independentGaugeControls) && showEngineGaugeInGrid;

  /// Adopt independent device controls without modifying the legacy synced
  /// master. The untouched surface retains its effective visibility.
  EngineSettings withGaugeVisibility({bool? board, bool? grid}) => copyWith(
      independentGaugeControls: true,
      showEngineGaugeOnBoard: board ?? shouldShowEngineGaugeOnBoard,
      showEngineGaugeInGrid: grid ?? shouldShowEngineGaugeInGrid,
    );

  final bool showDepthOverlay;
  final bool showPvArrows;
  final bool
  showEngineAnalysis; // Controls visibility of PV cards & arrows (computer icon)
  final int searchTimeIndex;
  final int principalVariationIndex;
  final int
  maxArrowsOnBoard; // Index for max arrows on board (0-4 = 1-5 arrows)
  final EngineLinesView
  engineLinesView; // Layout for engine PV lines (cards vs list)

  /// Which engine fills the board's bar, lines and arrows. Device-local.
  final EngineSource engineSource;
  final bool showBothEngines;

  /// Optional right-side evaluation bar when both engines are selected.
  final bool showTobyGaugeInBoth;

  final bool showTobyLines;
  final int? tobyLineCountOverride;
  final BothEngineArrows? bothEngineArrowsOverride;

  /// Explicit choices are device-local, including a re-selection of what
  /// happened to be the default. Older records only stored the values.
  final bool boardEngineSetupCustomized;
  /// A local-only edit can pin the projected two-line default while the
  /// account still contains the old three-line value.
  final bool pinnedDefaultStockfishCount;

  bool get matchesLegacyBoardDefaults =>
      !boardEngineSetupCustomized &&
      engineSource == EngineSource.stockfish &&
      tobyEnabled &&
      !showBothEngines &&
      !showTobyGaugeInBoth &&
      showTobyLines &&
      tobyLineCount == 3 &&
      bothEngineArrowsOverride == null &&
      principalVariationIndex == defaultLineCountIndex &&
      shouldShowEngineGaugeOnBoard &&
      showEngineAnalysis &&
      showDepthOverlay &&
      showPvArrows &&
      searchTimeIndex == 0 &&
      maxArrowsOnBoard == 2 &&
      engineLinesView == EngineLinesView.list;

  // Before the split, the one saved line count applied to both engines.
  int get tobyLineCount =>
      (tobyLineCountOverride ?? principalVariationIndex + 1).clamp(1, 5);

  BothEngineArrows get bothEngineArrows => bothEngineArrowsOverride ??
      (showPvArrows ? BothEngineArrows.stockfish : BothEngineArrows.off);

  /// Whether Toby replaces Stockfish on the board: chosen, and Toby on.
  bool get usesToby => tobyEnabled && engineSource == EngineSource.toby;
  bool get wantsBothEngines => tobyEnabled && showBothEngines;

  /// Only an explicit, entitled Toby selection may undo an older opt-out.
  /// Reading settings, or selecting Stockfish, leaves that opt-out intact.
  EngineSettings withSelectedSource(EngineSource source) {
    if (engineSource == source && (source != EngineSource.toby || tobyEnabled)) {
      return this;
    }
    return copyWith(
      engineSource: source,
      tobyEnabled: source == EngineSource.toby ? true : null,
    );
  }

  /// The account's legacy Toby opt-out (`user_engine_settings.toby_enabled`,
  /// null read as on). Kept for other clients and existing saved choices.
  final bool tobyEnabled;

  // Retained for the persisted account and non-Board callers. The Board
  // profile only substitutes two lines for untouched legacy settings.
  static const defaultLineCountIndex = 2;
  static const boardDefaultLineCountIndex = 1;

  int get syncedPrincipalVariationIndex => pinnedDefaultStockfishCount
      ? defaultLineCountIndex
      : principalVariationIndex;

  // Principal variation options: 1, 2, 3, 4, 5 (max 5)
  static const List<int?> _principalVariationOptions = <int?>[1, 2, 3, 4, 5];

  static const List<String> principalVariationLabels = <String>[
    '1',
    '2',
    '3',
    '4',
    '5',
  ];

  static const List<int?> _searchTimeSecondsOptions = <int?>[
    5,
    10,
    20,
    30,
    60,
    null, // null represents "unlimited" (infinite search)
  ];

  static const List<String> searchTimeLabels = <String>[
    '5s',
    '10s',
    '20s',
    '30s',
    '60s',
    '∞',
  ];

  // Max arrows on board options: 1, 2, 3, 4, 5
  static const List<int> _maxArrowsOptions = <int>[1, 2, 3, 4, 5];

  static const List<String> maxArrowsLabels = <String>['1', '2', '3', '4', '5'];

  /// Get the multiPV count for Lichess API requests
  /// Lichess only supports up to 5 variations, max is 5
  int multiPvForLichess() {
    final safeIndex = principalVariationIndex.clamp(
      0,
      _principalVariationOptions.length - 1,
    );
    final value = _principalVariationOptions[safeIndex];
    // Cap at 5 for Lichess (their API maximum)
    return (value ?? 5).clamp(1, 5);
  }

  /// Get the multiPV count for Stockfish evaluation
  /// Returns requested count (1-5)
  int multiPvForStockfish() {
    final safeIndex = principalVariationIndex.clamp(
      0,
      _principalVariationOptions.length - 1,
    );
    final value = _principalVariationOptions[safeIndex];
    // Max is 5 since we removed the "All" option
    return (value ?? 5).clamp(1, 5);
  }

  /// Check if user selected "All" variations (always false now, kept for compatibility)
  bool isShowingAllPvs() {
    return false; // "All" option removed, max is 5
  }

  /// Get display label for current PV setting
  String principalVariationLabel() {
    final safeIndex = principalVariationIndex.clamp(
      0,
      principalVariationLabels.length - 1,
    );
    return principalVariationLabels[safeIndex];
  }

  /// Get the max number of arrows to show on the board
  int getMaxArrowsOnBoard() {
    final safeIndex = maxArrowsOnBoard.clamp(0, _maxArrowsOptions.length - 1);
    return _maxArrowsOptions[safeIndex];
  }

  /// Get display label for current max arrows setting
  String maxArrowsLabel() {
    final safeIndex = maxArrowsOnBoard.clamp(0, maxArrowsLabels.length - 1);
    return maxArrowsLabels[safeIndex];
  }

  static const Map<EngineComponent, double> _componentTimeMultipliers = {
    EngineComponent.evaluationGauge: 1.0,
    EngineComponent.principalVariation: 1.0,
    EngineComponent.cascadeEval: 0.6,
    EngineComponent.moveImpact: 0.4,
  };

  static const Map<EngineComponent, int?> _componentUnlimitedCaps = {
    EngineComponent.evaluationGauge: null, // Allow true infinite search
    EngineComponent.principalVariation: null, // Allow true infinite search
    EngineComponent.cascadeEval: 45, // Cap at 45s for cascade
    EngineComponent.moveImpact: 30, // Cap at 30s for move impact
  };

  /// Maximum depth limits for each component
  static const Map<EngineComponent, int> _componentMaxDepth = {
    EngineComponent.evaluationGauge: 99, // Eval bar can go deep
    EngineComponent.principalVariation:
        50, // PV analysis capped at 50 (100 half-moves) - shows ~10-20 full moves
    EngineComponent.cascadeEval: 99, // Fallback eval can go deep
    EngineComponent.moveImpact: 20, // Move impact doesn't need deep analysis
  };

  int maxDepthFor(EngineComponent component) {
    return _componentMaxDepth[component] ?? 99;
  }

  EngineSettings copyWith({
    bool? showEngineGauge,
    bool? independentGaugeControls,
    bool? showEngineGaugeOnBoard,
    bool? showEngineGaugeInGrid,
    bool? showDepthOverlay,
    bool? showPvArrows,
    bool? showEngineAnalysis,
    int? searchTimeIndex,
    EngineLinesView? engineLinesView,
    EngineSource? engineSource,
    bool? showBothEngines,
    bool? showTobyGaugeInBoth,
    bool? showTobyLines,
    int? tobyLineCountOverride,
    BothEngineArrows? bothEngineArrowsOverride,
    bool? boardEngineSetupCustomized,
    bool? pinnedDefaultStockfishCount,
    bool? tobyEnabled,
    int? principalVariationIndex,
    int? maxArrowsOnBoard,
  }) {
    return EngineSettings(
      showEngineGauge: showEngineGauge ?? this.showEngineGauge,
      independentGaugeControls: independentGaugeControls ?? this.independentGaugeControls,
      showEngineGaugeOnBoard:
          showEngineGaugeOnBoard ?? this.showEngineGaugeOnBoard,
      showEngineGaugeInGrid:
          showEngineGaugeInGrid ?? this.showEngineGaugeInGrid,
      showDepthOverlay: showDepthOverlay ?? this.showDepthOverlay,
      showPvArrows: showPvArrows ?? this.showPvArrows,
      showEngineAnalysis: showEngineAnalysis ?? this.showEngineAnalysis,
      searchTimeIndex: searchTimeIndex ?? this.searchTimeIndex,
      engineLinesView: engineLinesView ?? this.engineLinesView,
      engineSource: engineSource ?? this.engineSource,
      showBothEngines: showBothEngines ?? this.showBothEngines,
      showTobyGaugeInBoth: showTobyGaugeInBoth ?? this.showTobyGaugeInBoth,
      showTobyLines: showTobyLines ?? this.showTobyLines,
      // Freeze the old shared count when Stockfish gets its first new value.
      tobyLineCountOverride: tobyLineCountOverride ?? this.tobyLineCountOverride ??
          (principalVariationIndex == null || principalVariationIndex == this.principalVariationIndex
              ? null : tobyLineCount),
      bothEngineArrowsOverride: bothEngineArrowsOverride ?? this.bothEngineArrowsOverride,
      boardEngineSetupCustomized:
          boardEngineSetupCustomized ?? this.boardEngineSetupCustomized,
      pinnedDefaultStockfishCount:
          pinnedDefaultStockfishCount ?? this.pinnedDefaultStockfishCount,
      tobyEnabled: tobyEnabled ?? this.tobyEnabled,
      principalVariationIndex:
          (principalVariationIndex ?? this.principalVariationIndex).clamp(
            0,
            principalVariationLabels.length - 1,
          ),
      maxArrowsOnBoard: (maxArrowsOnBoard ?? this.maxArrowsOnBoard).clamp(
        0,
        maxArrowsLabels.length - 1,
      ),
    );
  }

  int? baseSearchTimeSeconds() {
    final safeIndex = searchTimeIndex.clamp(
      0,
      _searchTimeSecondsOptions.length - 1,
    );
    return _searchTimeSecondsOptions[safeIndex];
  }

  Duration? searchDurationFor(EngineComponent component) {
    final baseSeconds = baseSearchTimeSeconds();
    final multiplier = _componentTimeMultipliers[component] ?? 1.0;

    if (baseSeconds == null) {
      // Infinite search selected
      final cappedSeconds = _componentUnlimitedCaps[component];
      if (cappedSeconds == null) {
        return null; // True infinite search
      }
      final cappedDuration = Duration(seconds: cappedSeconds);
      return cappedDuration;
    }

    // Apply multiplier and clamp to reasonable range
    final scaledMs = (baseSeconds * 1000 * multiplier).round().clamp(
      2000,
      180000,
    );
    return Duration(milliseconds: scaledMs);
  }

  String searchTimeLabel() {
    final safeIndex = searchTimeIndex.clamp(0, searchTimeLabels.length - 1);
    return searchTimeLabels[safeIndex];
  }

  /// Single source of truth for the main board analysis Stockfish job.
  ///
  /// Board eval, progressive MultiPV, and depth display must all use this
  /// profile so user engine-settings (search time, line count, depth caps)
  /// are applied exactly — never re-derived with ad-hoc caps on the call site.
  BoardEngineSearchProfile resolveBoardSearchProfile() {
    final multiPv = multiPvForStockfish();

    final gaugeDuration = searchDurationFor(EngineComponent.evaluationGauge);
    final pvDuration = searchDurationFor(EngineComponent.principalVariation);
    // Null duration on either component means the user chose ∞ (unlimited).
    final Duration? searchDuration;
    if (gaugeDuration == null || pvDuration == null) {
      searchDuration = null;
    } else {
      searchDuration = gaugeDuration >= pvDuration ? gaugeDuration : pvDuration;
    }

    final gaugeMax = maxDepthFor(EngineComponent.evaluationGauge);
    final pvMax = maxDepthFor(EngineComponent.principalVariation);
    // Board needs both eval bar and PV lines from one search: use the tighter
    // of the two component caps (PV is 50, gauge is 99 → 50).
    var maxDepth = gaugeMax <= pvMax ? gaugeMax : pvMax;
    if (maxDepth < 1) maxDepth = 1;
    if (maxDepth > 99) maxDepth = 99;

    return BoardEngineSearchProfile(
      multiPv: multiPv,
      searchDuration: searchDuration,
      maxDepth: maxDepth,
    );
  }
}

EngineSettings applyCachedEngineGaugeSurfaceSettings(
  EngineSettings settings,
  Map<String, dynamic> cache,
) {
  return settings.copyWith(
    showEngineGaugeOnBoard:
        cache['showEngineGaugeOnBoard'] as bool? ??
        settings.showEngineGaugeOnBoard,
    showEngineGaugeInGrid:
        cache['showEngineGaugeInGrid'] as bool? ??
        settings.showEngineGaugeInGrid,
  );
}

/// Picks the thinking time this device uses when the cloud row and the local
/// cache disagree.
///
/// The cloud value cannot be trusted for this field: the
/// `force_engine_thinking_time_5s` trigger rewrites `search_time_index` to 0
/// on every write, so the row always reads "5s" no matter what was chosen.
/// [cached] is null on a fresh install or a cache written before the field
/// existed.
int resolveSearchTimeIndex({required int cloud, required int? cached}) {
  if (cached == null) return cloud;
  return cached.clamp(0, EngineSettings.searchTimeLabels.length - 1);
}

BothEngineArrows? _cachedBothEngineArrows(Object? value) {
  for (final source in BothEngineArrows.values) {
    if (source.name == value) return source;
  }
  return null;
}

/// Overlays every device-local choice (evaluation bar surfaces, thinking
/// time and the engine source) on settings loaded from the cloud.
EngineSettings applyDeviceLocalEngineSettings(
  EngineSettings settings,
  Map<String, dynamic> cache,
) {
  // Engine source and Toby are on the account; the device copy only fills
  // in where the account has nothing (signed out, no row, never chosen).
  final cachedSearchTime = cache['searchTimeIndex'];
  final keepPinnedCount = cache['pinnedDefaultStockfishCount'] == true &&
      settings.principalVariationIndex == EngineSettings.defaultLineCountIndex;
  return applyCachedEngineGaugeSurfaceSettings(settings, cache).copyWith(
    independentGaugeControls: cache['independentGaugeControls'] == true,
    searchTimeIndex: resolveSearchTimeIndex(
      cloud: settings.searchTimeIndex,
      cached: cachedSearchTime is int ? cachedSearchTime : null,
    ),
    engineSource: cache.containsKey('engineSource')
        ? engineSourceFromName(cache['engineSource'])
        : settings.engineSource,
    showBothEngines: cache['showBothEngines'] == true,
    showTobyGaugeInBoth: cache['showTobyGaugeInBoth'] == true,
    showTobyLines: cache['showTobyLines'] as bool? ?? true,
    tobyLineCountOverride: cache['tobyLineCountOverride'] as int? ??
        (cache['principalVariationIndex'] is int ? (cache['principalVariationIndex'] as int) + 1 : null),
    bothEngineArrowsOverride: _cachedBothEngineArrows(cache['bothEngineArrows']),
    boardEngineSetupCustomized: cache['boardEngineSetupCustomized'] == true,
    pinnedDefaultStockfishCount: keepPinnedCount,
    principalVariationIndex: keepPinnedCount
        ? EngineSettings.boardDefaultLineCountIndex
        : null,
    tobyEnabled: cache['tobyEnabled'] is bool
        ? cache['tobyEnabled'] as bool
        : settings.tobyEnabled,
  );
}

/// Resolved Stockfish parameters for on-board analysis (eval bar + engine lines).
///
/// Built only from [EngineSettings] so tests and the board provider share one
/// mapping: search-time index → movetime, PV index → MultiPV, component maps →
/// max depth. `searchDuration == null` means no wall-clock limit (∞); Stockfish
/// then searches to [maxDepth] only.
class BoardEngineSearchProfile {
  const BoardEngineSearchProfile({
    required this.multiPv,
    required this.searchDuration,
    required this.maxDepth,
  });

  /// Principal variations requested (1–5), from [EngineSettings.multiPvForStockfish].
  final int multiPv;

  /// Wall-clock search budget, or null when the user selected unlimited (∞).
  final Duration? searchDuration;

  /// Hard depth ceiling for this board job (from component max-depth maps).
  final int maxDepth;

  /// True when the user selected unlimited search time.
  bool get isUnlimitedSearch => searchDuration == null;
}

final engineSettingsClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);
final engineSettingsCacheProvider = Provider<AppDatabase>(
  (ref) => AppDatabase.instance,
);

/// Provider for managing engine settings with Supabase + SharedPreferences sync
final engineSettingsProviderNew =
    AsyncNotifierProvider<EngineSettingsNotifierNew, EngineSettings>(
      EngineSettingsNotifierNew.new,
    );

/// Board-specific defaults are derived, never written just because a profile
/// opens or Premium changes. The analysis worker and sheet use the same value.
final boardEngineSettingsProvider = Provider<AsyncValue<EngineSettings>>((ref) {
  return ref.watch(engineSettingsProviderNew).whenData((saved) {
    if (!saved.matchesLegacyBoardDefaults) return saved;
    final lines = ref.watch(boardEngineLinesVisibleProvider);
    if (!lines.hasValue || !lines.requireValue ||
        ref.read(boardEngineLinesVisibleProvider.notifier).hasSavedChoice) {
      return saved;
    }
    // Only an actual subscription changes the default. An ad unlock still
    // lets the reader choose Toby, but does not auto-select it.
    final paid = ref.watch(subscriptionProvider.select((s) => s.isSubscribed));
    return saved.copyWith(
      principalVariationIndex: EngineSettings.boardDefaultLineCountIndex,
      tobyLineCountOverride: 3,
      showBothEngines: paid,
      showTobyGaugeInBoth: paid,
    );
  });
});

class EngineSettingsNotifierNew extends AsyncNotifier<EngineSettings> {
  static const String _cacheKey = 'cached_engine_settings';
  late final _unsaved = UnsavedColumns(
    'engine',
    () => ref.read(engineSettingsCacheProvider),
  );

  SupabaseClient get _supabase => ref.read(engineSettingsClientProvider);

  @override
  Future<EngineSettings> build() async {
    // Back in the app is when a change made offline can usually be sent.
    ref.listen(appResumedSignalProvider, (_, _) => _sendUnsaved());
    // What this phone kept stands until the account answers: without it the
    // app opened with bars the reader has turned off.
    var disposed = false;
    ref.onDispose(() => disposed = true);
    final kept = await _getCachedSettingsMap();
    if (kept.containsKey('maxArrowsOnBoard') && !disposed) {
      await _showCached();
    }
    return await _loadSettings();
  }

  Future<EngineSettings> _loadSettings() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        debugPrint(
          '[EngineSettings] No user logged in, returning local settings',
        );
        // No account to ask, so the device cache is the only record of what
        // was chosen.
        return await _getCachedSettings();
      }

      // Fetch from Supabase (source of truth)
      var row = await _read(userId);

      if (row == null) {
        debugPrint(
          '[EngineSettings] No settings found in Supabase, creating defaults',
        );
        final settings = applyDeviceLocalEngineSettings(
          const EngineSettings(),
          await _getCachedSettingsMap(),
        );
        // Save defaults to Supabase (upsert handles race conditions). Surface
        // choices stay device-local and are written only to the local cache.
        try {
          await _upsert(userId, _columns(settings));
        } catch (e) {
          // Ignore duplicate errors - another process may have created it
          debugPrint(
            '[EngineSettings] Info: ${e.toString().contains('duplicate') ? 'Settings already exist' : 'Error creating defaults: $e'}',
          );
        }
        final now = DateTime.now().toUtc().toIso8601String();
        row = {
          'id': '',
          'user_id': userId,
          'created_at': now,
          'updated_at': now,
          ..._columns(settings),
        };
      }

      final response = await _unsaved.over(userId, row);
      // Read the cache after the round trip, so a choice made while the request
      // was in flight is not overlaid with its older value.
      final cachedSettings = await _getCachedSettingsMap();
      final model = EngineSettingsModel.fromSupabase(response);
      final serverSource = response['engine_source'];
      final serverToby = response['toby_enabled'];
      // engine_lines_view_index is not part of the dart_mappable model; read it
      // directly to avoid regenerating the mapper for a single field.
      final settings =
          applyDeviceLocalEngineSettings(
            EngineSettings(
              showEngineGauge: model.showEngineGauge,
              showDepthOverlay: model.showDepthOverlay,
              showPvArrows: model.showPvArrows,
              showEngineAnalysis: model.showEngineAnalysis,
              searchTimeIndex: model.searchTimeIndex,
              engineLinesView: engineLinesViewFromIndex(
                response['engine_lines_view_index'] as int?,
              ),
              principalVariationIndex: model.principalVariationIndex,
              maxArrowsOnBoard: model.maxArrowsOnBoard,
            ),
            cachedSettings,
          ).copyWith(
            // The account's Toby choices win over the device's copy.
            engineSource: serverSource is String
                ? engineSourceFromName(serverSource)
                : null,
            tobyEnabled: serverToby is bool ? serverToby : null,
          );

      // Never chosen on the account yet: carry the device's choice up once
      // (the engine choice was device-only before 39.7.0).
      if ((serverSource == null &&
              settings.engineSource != EngineSource.stockfish) ||
          (serverToby == null && !settings.tobyEnabled)) {
        unawaited(
          _save(userId, settings, const [
            'engine_source',
            'toby_enabled',
          ]).catchError((Object e) {
            debugPrint('[EngineSettings] Toby choices upload failed: $e');
          }),
        );
      }

      _sendUnsaved();

      // Cache locally
      await _cacheSettings(settings);

      debugPrint('[EngineSettings] Fetched settings from Supabase');
      return settings;
    } catch (e, st) {
      debugPrint('[EngineSettings] Error fetching from Supabase: $e');
      debugPrint('[EngineSettings] Stack: $st');

      // Fallback to local cache
      return await _getCachedSettings();
    }
  }

  /// Commit a user action against the profile displayed by the Board sheet.
  /// The projection is supplied by the caller, so this notifier never reads
  /// a provider that depends on its own state.
  Future<void> applyBoardEngineChoice(
    EngineSettings? displayed,
    Future<void> Function() change,
  ) async {
    final current = state.valueOrNull;
    if (displayed == null || current == null ||
        current.boardEngineSetupCustomized) {
      await change();
      return;
    }
    final pinned = displayed.copyWith(
      boardEngineSetupCustomized: true,
      pinnedDefaultStockfishCount:
          displayed.principalVariationIndex != current.principalVariationIndex,
    );
    state = AsyncData(pinned);
    await change();
    // Visibility has its own store, and a mode tap can be a no-op. If the
    // callback did not already persist a different snapshot, persist this one.
    if (identical(state.valueOrNull, pinned)) await _cacheSettings(pinned);
  }

  /// Records the reader's engine mode (Clarity tag, user property) when a
  /// choice moved it. The `Engine Source Changed` event itself is logged by
  /// the settings UI (EngineSettingsBody).
  static void _noteMode(EngineSettings before, EngineSettings after) {
    final to = engineModeFor(after);
    if (engineModeFor(before) != to) noteEngineMode(to);
  }

  /// Toggle evaluation bar visibility across all surfaces without changing the
  /// saved per-surface choices.
  Future<void> toggleEngineGauge(bool value) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.copyWith(showEngineGauge: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['show_engine_gauge']);
  }

  /// Toggle evaluation bar visibility on opened boards.
  Future<void> toggleEngineGaugeOnBoard(bool value) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.withGaugeVisibility(board: value);
    state = AsyncValue.data(newSettings);
    // Surface preferences are intentionally device-local. Sending the full
    // settings object to Supabase here would update unrelated synced fields
    // with a potentially stale snapshot.
    await _cacheSettings(newSettings);
  }

  Future<void> toggleTobyGaugeInBoth(bool value) async {
    if (!state.hasValue) await _showCached();
    final current = state.requireValue;
    if (current.showTobyGaugeInBoth == value) return;
    final next = current.copyWith(showTobyGaugeInBoth: value);
    state = AsyncData(next);
    await _cacheSettings(next);
  }

  Future<void> setTobyLineCount(int count) async {
    if (!state.hasValue) await _showCached();
    final current = state.requireValue;
    final next = current.copyWith(
      showTobyLines: count > 0,
      tobyLineCountOverride: count > 0 ? count.clamp(1, 5) : current.tobyLineCount,
    );
    state = AsyncData(next);
    await _cacheSettings(next);
  }

  Future<void> setBothEngineArrows(BothEngineArrows source) async {
    if (!state.hasValue) await _showCached();
    final current = state.requireValue;
    final next = current.copyWith(bothEngineArrowsOverride: source);
    state = AsyncData(next);
    await _cacheSettings(next);
  }

  /// Toggle evaluation bar visibility in game grids.
  Future<void> toggleEngineGaugeInGrid(bool value) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.withGaugeVisibility(grid: value);
    state = AsyncValue.data(newSettings);
    // Keep this local for the same reason as the board-surface preference.
    await _cacheSettings(newSettings);
  }

  /// Toggle depth overlay visibility
  Future<void> toggleDepthOverlay(bool value) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.copyWith(showDepthOverlay: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['show_depth_overlay']);
  }

  /// Toggle PV arrows visibility
  Future<void> togglePvArrows(bool value) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.copyWith(showPvArrows: value);
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['show_pv_arrows']);
  }

  /// Toggle engine analysis visibility (PV cards & arrows from computer icon)
  /// When turned off, also stops the Stockfish engine to save resources
  Future<void> toggleEngineAnalysis(bool value) async {
    if (!state.hasValue) await _showCached();
    // Optimistic local update so UI reacts instantly
    final optimistic = state.requireValue.copyWith(showEngineAnalysis: value);
    debugPrint('🎯 EngineSettings: Engine analysis visibility set to $value');
    Telemetry.log(TelemetryEvents.engineToggled, {
      'is_enabled': value,
      'method': 'explorer',
    });
    state = AsyncValue.data(optimistic);

    // Fire-and-forget persistence to avoid blocking UI or navigation. Before
    // the engine is stopped: settings that load meanwhile keep this change.
    unawaited(_persist(optimistic, const ['show_engine_analysis']));

    // When turning off, stop the Stockfish engine to save resources
    if (!value) {
      debugPrint(
        '🛑 EngineSettings: Stopping Stockfish engine (analysis disabled)',
      );
      await StockfishSingleton().cancelAllEvaluations();
      // Clear depth tracker since engine is stopped
      ref
          .read(engineDepthTrackerProvider.notifier)
          .clearAll(reason: 'engine analysis disabled');
    }
  }

  /// Set search time index
  Future<void> setSearchTimeIndex(int index) async {
    final clamped = index.clamp(0, EngineSettings.searchTimeLabels.length - 1);
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.copyWith(searchTimeIndex: clamped);
    debugPrint(
      '🔧 EngineSettings: Search time changed to ${newSettings.searchTimeLabel()}',
    );
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['search_time_index']);

    // Clear depth tracker when settings change to force fresh evaluation
    ref
        .read(engineDepthTrackerProvider.notifier)
        .clearAll(reason: 'settings changed');
  }

  /// Set principal variation index
  Future<void> setPrincipalVariationIndex(int index) async {
    final clamped = index.clamp(
      0,
      EngineSettings.principalVariationLabels.length - 1,
    );
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.copyWith(
      principalVariationIndex: clamped,
      pinnedDefaultStockfishCount: false,
    );
    final label = newSettings.principalVariationLabel();
    debugPrint('🔧 EngineSettings: PV setting changed to $label');
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['principal_variation_index']);

    // Clear depth tracker when settings change to force fresh evaluation
    ref
        .read(engineDepthTrackerProvider.notifier)
        .clearAll(reason: 'PV setting changed');
  }

  /// Set engine lines view layout (cards vs list). Applies everywhere.
  Future<void> setEngineLinesView(EngineLinesView view) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    if (currentState.engineLinesView == view) return;
    final newSettings = currentState.copyWith(engineLinesView: view);
    debugPrint('🔧 EngineSettings: Engine lines view changed to ${view.name}');
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['engine_lines_view_index']);
  }

  /// Choose which engine fills the board's bar, lines and arrows. Saved on
  /// the account (`engine_source`) and cached on the device.
  Future<void> setEngineSource(EngineSource source) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final selected = currentState.withSelectedSource(source);
    final newSettings = selected.showBothEngines
        ? selected.copyWith(showBothEngines: false)
        : selected;
    if (identical(currentState, newSettings)) return;
    _noteMode(currentState, newSettings);
    // No global Stockfish cancel here: other owners (a local Game Review, the
    // explorer) keep their jobs. Each board cancels its own work when it
    // sees the switch.
    state = AsyncValue.data(newSettings);
    ref
        .read(engineDepthTrackerProvider.notifier)
        .clearAll(reason: 'engine source changed');
    await _persist(newSettings, [
      'engine_source',
      // Choosing Toby turns it on for the account.
      if (source == EngineSource.toby) 'toby_enabled',
    ]);
  }

  /// Both is a layout choice, not another value of the synced source enum.
  Future<void> selectBothEngines() async {
    if (!state.hasValue) await _showCached();
    final current = state.requireValue;
    if (current.showBothEngines && current.tobyEnabled) return;
    final next = current.copyWith(showBothEngines: true, tobyEnabled: true);
    _noteMode(current, next);
    state = AsyncData(next);
    if (!current.tobyEnabled) {
      await _persist(next, const ['toby_enabled']);
    } else {
      await _cacheSettings(next);
    }
  }

  /// Turn Toby on or off in every app: saved on the account
  /// (`toby_enabled`) and cached on the device.
  Future<void> setTobyEnabled(bool enabled) async {
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    if (currentState.tobyEnabled == enabled) return;
    final newSettings = currentState.copyWith(tobyEnabled: enabled);
    _noteMode(currentState, newSettings);
    state = AsyncValue.data(newSettings);
    ref
        .read(engineDepthTrackerProvider.notifier)
        .clearAll(reason: 'toby switched');
    await _persist(newSettings, const ['toby_enabled']);
  }

  /// Set max arrows on board index
  Future<void> setMaxArrowsOnBoard(int index) async {
    final clamped = index.clamp(0, EngineSettings.maxArrowsLabels.length - 1);
    if (!state.hasValue) await _showCached();
    final currentState = state.requireValue;
    final newSettings = currentState.copyWith(maxArrowsOnBoard: clamped);
    final label = newSettings.maxArrowsLabel();
    debugPrint('🔧 EngineSettings: Max arrows on board changed to $label');
    state = AsyncValue.data(newSettings);
    await _persist(newSettings, const ['max_arrows_on_board']);
  }

  /// Refresh settings from Supabase
  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _loadSettings());
  }

  /// Sync settings from Supabase to local cache
  Future<void> syncFromSupabase() async {
    debugPrint('[EngineSettings] Starting sync...');
    try {
      await refresh();
      debugPrint('[EngineSettings] Sync complete');
    } catch (e, st) {
      debugPrint('[EngineSettings] Error syncing: $e');
      debugPrint('[EngineSettings] Stack: $st');
    }
  }

  // Private methods

  /// A change made before the settings have loaded starts from what this phone
  /// has, never from defaults: the phone's own choices are saved as a whole,
  /// and the account has no copy of them.
  Future<void> _showCached() async {
    final cached = await _getCachedSettings();
    if (!state.hasValue) state = AsyncData(cached);
  }

  /// Saves the [columns] the reader changed: [settings] as a whole may be
  /// defaults the app fell back to ([UnsavedColumns]).
  Future<void> _persist(EngineSettings settings, List<String> columns) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        debugPrint(
          '[EngineSettings] No user logged in, skipping Supabase persist',
        );
      } else {
        // Save to Supabase in background, so the UI does not wait for it.
        // Recorded before the first await, so a load that finishes now
        // already shows it.
        unawaited(
          _save(userId, settings, columns).catchError((Object e) {
            debugPrint('[EngineSettings] ❌ Error saving to Supabase: $e');
          }),
        );
      }
      await _cacheSettings(settings);
    } catch (e, st) {
      debugPrint('[EngineSettings] Error persisting settings: $e');
      debugPrint('[EngineSettings] Stack: $st');
    }
  }

  Future<void> _save(
    String userId,
    EngineSettings settings,
    List<String> columns,
  ) {
    final all = _columns(settings);
    return _send(userId, {for (final column in columns) column: all[column]});
  }

  Future<void> _send(String userId, Map<String, Object?> changes) =>
      _unsaved.save(
        userId,
        changes,
        isCurrent: () => _supabase.auth.currentUser?.id == userId,
        read: () => _read(userId).retry(enabled: false),
        write: (columns) => _upsert(userId, columns),
        onReplaced: ref.invalidateSelf,
      );

  void _sendUnsaved() {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;
    unawaited(
      _send(userId, const {}).catchError((Object e) {
        debugPrint('[EngineSettings] Unsaved change not sent: $e');
      }),
    );
  }

  /// The engine's columns of the unified settings table.
  Map<String, Object?> _columns(EngineSettings settings) => {
    'show_engine_gauge': settings.showEngineGauge,
    'show_depth_overlay': settings.showDepthOverlay,
    'show_pv_arrows': settings.showPvArrows,
    'show_engine_analysis': settings.showEngineAnalysis,
    'search_time_index': settings.searchTimeIndex,
    'engine_lines_view_index': settings.engineLinesView.index,
    'principal_variation_index': settings.syncedPrincipalVariationIndex,
    'max_arrows_on_board': settings.maxArrowsOnBoard,
    'engine_source': settings.engineSource.name,
    'toby_enabled': settings.tobyEnabled,
  };

  PostgrestTransformBuilder<Map<String, dynamic>?> _read(String userId) =>
      _supabase
          .from('user_engine_settings')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

  Future<void> _upsert(String userId, Map<String, Object?> columns) =>
      _supabase.from('user_engine_settings').upsert({
        'user_id': userId,
        ...columns,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id');

  Future<void> _cacheSettings(EngineSettings settings) async {
    try {
      final db = ref.read(engineSettingsCacheProvider);
      final json = jsonEncode({
        'showEngineGauge': settings.showEngineGauge,
        'independentGaugeControls': settings.independentGaugeControls,
        'showEngineGaugeOnBoard': settings.showEngineGaugeOnBoard,
        'showEngineGaugeInGrid': settings.showEngineGaugeInGrid,
        'showDepthOverlay': settings.showDepthOverlay,
        'showPvArrows': settings.showPvArrows,
        'showEngineAnalysis': settings.showEngineAnalysis,
        'searchTimeIndex': settings.searchTimeIndex,
        'engineLinesView': settings.engineLinesView.index,
        'engineSource': settings.engineSource.name,
        'showBothEngines': settings.showBothEngines,
        'showTobyGaugeInBoth': settings.showTobyGaugeInBoth,
        'showTobyLines': settings.showTobyLines,
        'tobyLineCountOverride': settings.tobyLineCountOverride,
        'bothEngineArrows': settings.bothEngineArrowsOverride?.name,
        'boardEngineSetupCustomized': settings.boardEngineSetupCustomized,
        'pinnedDefaultStockfishCount': settings.pinnedDefaultStockfishCount,
        'tobyEnabled': settings.tobyEnabled,
        'principalVariationIndex': settings.principalVariationIndex,
        'maxArrowsOnBoard': settings.maxArrowsOnBoard,
      });
      await db.setString(_cacheKey, json);
      debugPrint('[EngineSettings] Cached settings locally');
    } catch (e) {
      debugPrint('[EngineSettings] Error caching settings: $e');
    }
  }

  Future<Map<String, dynamic>> _getCachedSettingsMap() async {
    try {
      final db = ref.read(engineSettingsCacheProvider);
      final json = await db.getString(_cacheKey);
      if (json == null) return const {};
      return jsonDecode(json) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[EngineSettings] Error reading cached settings map: $e');
      return const {};
    }
  }

  Future<EngineSettings> _getCachedSettings() async {
    try {
      final map = await _getCachedSettingsMap();
      if (map.isEmpty) {
        debugPrint('[EngineSettings] No cached settings, using defaults');
        return const EngineSettings();
      }

      // Check if cache has all required fields - if not, it's stale
      // and we should return defaults (which triggers fresh Supabase fetch)
      if (!map.containsKey('maxArrowsOnBoard')) {
        debugPrint(
          '[EngineSettings] Cache is stale (missing fields), clearing and using defaults',
        );
        await ref.read(engineSettingsCacheProvider).remove(_cacheKey);
        return const EngineSettings();
      }

      final settings = EngineSettings(
        showEngineGauge: map['showEngineGauge'] as bool? ?? true,
        independentGaugeControls: map['independentGaugeControls'] == true,
        showEngineGaugeOnBoard: map['showEngineGaugeOnBoard'] as bool? ?? true,
        showEngineGaugeInGrid: map['showEngineGaugeInGrid'] as bool? ?? true,
        showDepthOverlay: map['showDepthOverlay'] as bool? ?? true,
        showPvArrows: map['showPvArrows'] as bool? ?? true,
        showEngineAnalysis: map['showEngineAnalysis'] as bool? ?? true,
        searchTimeIndex: map['searchTimeIndex'] as int? ?? 0,
        engineLinesView: engineLinesViewFromIndex(
          map['engineLinesView'] as int?,
        ),
        engineSource: engineSourceFromName(map['engineSource']),
        showBothEngines: map['showBothEngines'] == true,
        showTobyGaugeInBoth: map['showTobyGaugeInBoth'] == true,
        showTobyLines: map['showTobyLines'] as bool? ?? true,
        tobyLineCountOverride: map['tobyLineCountOverride'] as int?,
        bothEngineArrowsOverride: _cachedBothEngineArrows(map['bothEngineArrows']),
        boardEngineSetupCustomized: map['boardEngineSetupCustomized'] == true,
        pinnedDefaultStockfishCount: map['pinnedDefaultStockfishCount'] == true,
        tobyEnabled: map['tobyEnabled'] as bool? ?? true,
        principalVariationIndex: map['principalVariationIndex'] as int? ??
            EngineSettings.defaultLineCountIndex,
        maxArrowsOnBoard: map['maxArrowsOnBoard'] as int? ?? 2,
      );
      debugPrint('[EngineSettings] Loaded settings from cache');
      return settings;
    } catch (e) {
      debugPrint('[EngineSettings] Error getting cached settings: $e');
      return const EngineSettings();
    }
  }

  /// Clear cache (useful on sign out)
  Future<void> clearCache() async {
    try {
      final db = ref.read(engineSettingsCacheProvider);
      await db.remove(_cacheKey);
      debugPrint('[EngineSettings] Cleared cache');
    } catch (e) {
      debugPrint('[EngineSettings] Error clearing cache: $e');
    }
  }
}

/// What a demo board (Learn) overrides so that it shows [create]'s settings,
/// never the reader's own. The board and its settings sheet read them through
/// [boardEngineSettingsProvider], so that one goes along.
List<Override> demoEngineSettings(EngineSettingsNotifierNew Function() create) =>
    [
      engineSettingsProviderNew.overrideWith(create),
      boardEngineSettingsProvider.overrideWith(
        (ref) => ref.watch(engineSettingsProviderNew),
      ),
    ];
