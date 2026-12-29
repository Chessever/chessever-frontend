import 'dart:async';
import 'dart:math' as math;
import 'package:chessever2/screens/chessboard/utils/move_hold_repeater.dart';
import 'package:chessever2/screens/chessboard/provider/initial_fen_mainline.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/evals/persist_cloud_eval.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator_state_manager.dart';
import 'package:chessever2/screens/chessboard/classification_fx/classification_fx.dart';
import 'package:chessever2/screens/chessboard/provider/board_eval_restart_policy.dart';
import 'package:chessever2/screens/chessboard/provider/analysis_view_session.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/provider/eval_continuity.dart';
import 'package:chessever2/screens/chessboard/provider/engine_trace.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/provider/live_board_feed.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/services/live_stream/live_board_reducer.dart';
import 'package:chessever2/services/live_stream/live_ws_client.dart';
import 'package:chessever2/screens/chessboard/utils/moves_only_export.dart'
    show savedAnalysisWrite;
import 'package:chessever2/screens/chessboard/utils/server_verdict_game.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tour_game_snapshot_provider.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_fen_guard.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/services/toby/toby_board_request.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart'
    show gradeTobyMoves;
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:chessever2/screens/chessboard/notation/notation_pointer.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/utils/engine_pv_arrows.dart';
import 'package:chessever2/screens/chessboard/utils/engine_pv_palette.dart';
import 'package:chessever2/screens/chessboard/widgets/nag_display.dart';
import 'package:chessever2/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/chess_title_utils.dart';
import 'package:chessever2/utils/pgn_clock_utils.dart';
import 'package:chessever2/utils/pgn_time_control.dart';
import 'package:chessever2/utils/time_control_bonus.dart';
import 'package:chessground/chessground.dart';
import 'package:collection/collection.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int _minPersistDepth = 20;
const int _minPersistFullMoves = 8;
const Duration _evalWatchdogInterval = Duration(milliseconds: 1000);
const Duration _evalWatchdogMinActiveRuntime = Duration(seconds: 4);

bool _shouldPersistCloudEval(CloudEval eval) {
  return eval.meetsPersistenceThreshold(
    minDepth: _minPersistDepth,
    minFullMoves: _minPersistFullMoves,
  );
}

enum ChessboardView {
  favScorecard,
  tour,
  countryman,
  playerProfile,
  forYou,
  favorites,
  smartEvent,
  myRepertoire,
}

/// Whether board navigation may replace the caller's games with a larger
/// event list while the route is already open.
///
/// Most callers use [sourceDefault], which follows [ChessboardView]'s normal
/// contract. Event-scoped sublists (for example one player's tournament games
/// or one knockout match) use [preserve] without pretending they came from a
/// different screen.
enum BoardNavigationListPolicy { sourceDefault, preserve }

extension ChessboardViewNavigationContext on ChessboardView {
  /// Surfaces whose list is a deliberate collection the user assembled or
  /// filtered themselves. Board navigation — the switcher dropdown and
  /// previous/next — must keep exactly that list and order.
  ///
  /// The opposite case is a feed preview (For You) or a single-round entry
  /// point, whose list is *incomplete* rather than intentional; those still
  /// expand to the tapped game's full event so every round is reachable.
  ///
  /// Written as an exhaustive switch on purpose: a new [ChessboardView] must
  /// declare which side it is on instead of silently inheriting a default.
  bool get preservesNavigationCollection => switch (this) {
    ChessboardView.favorites ||
    ChessboardView.countryman ||
    ChessboardView.smartEvent ||
    ChessboardView.myRepertoire ||
    ChessboardView.favScorecard ||
    ChessboardView.playerProfile => true,
    ChessboardView.tour || ChessboardView.forYou => false,
  };

  /// Favorites used to travel as [ChessboardView.forYou]. The score card's
  /// event-scoped favourite toggle keys off that view, so both must answer
  /// true or splitting Favorites out would silently disable the toggle.
  bool get usesEventScopedScorecardContext => switch (this) {
    ChessboardView.forYou || ChessboardView.favorites => true,
    ChessboardView.favScorecard ||
    ChessboardView.tour ||
    ChessboardView.countryman ||
    ChessboardView.playerProfile ||
    ChessboardView.smartEvent ||
    ChessboardView.myRepertoire => false,
  };
}

final chessboardViewFromProviderNew = StateProvider<ChessboardView>((ref) {
  return ChessboardView.tour;
});

/// All games currently loaded in the board screen.
/// Used by the player name tap → score card flow to pass full event context
/// (especially for TWIC where no broadcast model is available).
final chessBoardAllGamesProvider = StateProvider<List<GamesTourModel>>(
  (ref) => const [],
);

// Global provider to track the currently visible page index
// This prevents off-screen games from playing audio or triggering unnecessary updates
final currentlyVisiblePageIndexProvider = StateProvider<int>((ref) {
  return 0;
});

/// Allows provider tests to disable best-effort SQLite persistence during
/// disposal. Production keeps this enabled; tests run without platform plugin
/// channels and should not start an unawaited database open after completion.
@visibleForTesting
final chessBoardPersistenceEnabledProvider = Provider<bool>((ref) => true);

/// Global provider to track if the board is flipped.
/// This ensures the board orientation stays consistent when swiping between games.
final activeBoardFlippedProvider = StateProvider<bool>((ref) {
  return false;
});

/// Global provider to track last seen move count per game
/// This is used to determine if there are unseen moves when new moves arrive
final lastSeenMoveCountProvider = StateProvider<Map<String, int>>((ref) {
  return {};
});

void _releaseLog(String message) {
  if (kReleaseMode) {
    // Shows up when running a release build from the IDE with
    // --dart-define=CHESSEVER_RELEASE_LOGS=true. Store builds keep these lines
    // in memory for error reports instead (see ReleaseConsole).
    // ignore: avoid_print
    print(message);
  } else {
    debugPrint(message);
  }
}

class _BranchHistory {
  final List<String> sanMoves;
  final List<Move?> moveObjects;
  final List<Position> positions;

  const _BranchHistory({
    required this.sanMoves,
    required this.moveObjects,
    required this.positions,
  });
}

class _NavigationRequest {
  final int delta;
  final Completer<void> completer;

  _NavigationRequest(this.delta) : completer = Completer<void>();
}

class ChessBoardScreenNotifierNew
    extends StateNotifier<AsyncValue<ChessBoardStateNew>> {
  /// How often a running search's newest lines reach the board (see
  /// `applyPv` in the evaluation): fast enough to feel live, slow enough that
  /// a burst of MultiPV reports is one rebuild.
  static const Duration _pvApplyInterval = Duration(milliseconds: 90);

  /// How long the board waits for the eval lookup (local cache, Gamebase)
  /// before starting the local engine anyway. A later answer still replaces
  /// the shown lines when it is deeper.
  static const Duration _boardCascadeEngineGrace = Duration(milliseconds: 150);

  ChessBoardScreenNotifierNew(
    this.ref, {
    required this.game,
    required this.index,
    this.savedAnalysisData,
    this.startAtLastMove = false,
    this.initialFen,
    this.initialFenCandidates = const [],
    this.initialMoveIndex,
  }) : super(const AsyncValue.loading()) {
    _stockfishOwnerId = StockfishSingleton.generateOwnerId(game.gameId, index);
    _persistenceEnabled = ref.read(chessBoardPersistenceEnabledProvider);
    _initializeState();
    _setupPgnStreamListener();
    _setupEngineReleasedListener();
  }

  /// Stockfish is one shared native engine. When a long-running borrower hands
  /// it back, deepen the position on screen again — the board's own search is
  /// allowed to settle at [StockfishSingleton.boardHandoffDepth] so that
  /// borrower can run, and this is what picks the search back up. Knows nothing
  /// about who the borrower was; it is an engine-availability signal, the same
  /// shape as [stockfishForegroundGenerationProvider].
  void _setupEngineReleasedListener() {
    final released = StockfishSingleton().engineReleasedGeneration;
    void onReleased() {
      if (!mounted) return;
      if (ref.read(currentlyVisiblePageIndexProvider) != index) return;
      _updateEvaluation(force: true, forceRestart: true);
    }

    _engineReleasedListener = onReleased;
    released.addListener(onReleased);
  }

  /// Keep visibility / Stockfish gating in sync when deferred expand remaps
  /// this game to a new PageView index without remounting the provider.
  void syncPageIndex(int newIndex) {
    if (index == newIndex) return;
    index = newIndex;
  }

  /// Apply a post-open navigation hydrate (fresher PGN/FEN/clocks) into the
  /// already-mounted board without tearing down analysis state.
  void applyNavigationGameSnapshot(GamesTourModel incoming) {
    if (incoming.gameId != game.gameId) return;

    // Always accept the navigation payload onto the model first so a remapped
    // expand never leaves the live board on the pre-hydrate card snapshot.
    game = incoming;

    // Still loading: parseMoves (in-flight or next) will read [game].
    if (state.valueOrNull == null) {
      return;
    }

    _handleGameStreamUpdate({
      'pgn': incoming.pgn,
      'fen': incoming.fen,
      'last_move': incoming.lastMove,
      'last_move_time': incoming.lastMoveTime?.toIso8601String(),
      'last_clock_white': incoming.whiteClockSeconds,
      'last_clock_black': incoming.blackClockSeconds,
      'status': incoming.gameStatus.displayText.isEmpty
              ? null
              : incoming.gameStatus.displayText,
    }, source: 'navigation');
  }

  final Ref ref;
  GamesTourModel game;

  /// Page index in the board session list. Mutable so deferred full-event
  /// expand can remap the same gameId to its Games-tab position without
  /// recreating this provider (identity is gameId-only).
  int index;

  /// Unique owner ID for Stockfish job isolation.
  /// Allows this provider to cancel only its own jobs without affecting others.
  late final String _stockfishOwnerId;

  /// Listener on [StockfishSingleton.engineReleasedGeneration]; detached in
  /// [dispose] so a torn-down board never re-triggers an evaluation.
  VoidCallback? _engineReleasedListener;
  late final bool _persistenceEnabled;

  /// Optional saved analysis data to restore full state.
  /// Mutable so it can be set after a first-time save from the save sheet.
  SavedAnalysisData? savedAnalysisData;
  final bool startAtLastMove;
  final String? initialFen;
  final List<String> initialFenCandidates;

  /// The move index the first load shows (-1 is the starting position),
  /// clamped to the game. Discovery's Missed Chance opens before the miss.
  final int? initialMoveIndex;
  late final _moveHold = MoveHoldRepeater(onEnd: stopLongPress);
  // Owned by this notifier, independent of its remappable PageView index.
  Timer? _evaluationTimer;
  bool _hasParsedMoves = false;
  bool _isProcessingMove = false;
  bool _isLongPressing = false;
  bool _cancelEvaluation = false;
  bool _isNavigationProcessing = false;
  final List<_NavigationRequest> _navigationQueue = <_NavigationRequest>[];
  String? _pendingEvalFen;
  Timer? _evalWatchdogTimer;
  bool _resumeVariantAutoPlay = false;
  bool _isPlayingVariant = false;
  final Map<String, DateTime> _failedEvalTimestamps = {};
  // Circuit-breaker for the eval retry paths (post-cancellation / post-Stockfish
  // -failure). Those retries call `_evaluatePosition(force: true)`, which
  // bypasses coalescing, so a position that keeps failing (e.g. Stockfish
  // disabled in debug) or whose cloud PVs keep getting rejected would re-fire
  // with no delay forever and freeze the UI isolate. Cap consecutive same-FEN
  // retries; reset on a new position, a user-driven (re)eval, or a resolved one.
  String? _evalRetryFen;
  int _evalRetryCount = 0;
  static const int _maxConsecutiveEvalRetries = 3;
  int _evalRequestCounter = 0;
  int? _activeEvalRequestId;
  String? _activeEvalKey;
  DateTime? _activeEvalStartTime; // Track when active eval started

  /// The deepest evaluation this board has shown, with the position it
  /// belongs to. Continuity seeding reads it when the next move lands: if
  /// the played move started one of its lines, the new position inherits
  /// that line's score at depth - 1 instead of restarting from depth 0
  /// (live-eval contract section 4.2; see `eval_continuity.dart`).
  CloudEval? _lastShownBoardEval;
  String? _lastShownBoardEvalFen;

  /// Live re-query ladder for the position being evaluated (contract rule
  /// 2): after the first server lookup, a live position re-asks at
  /// 1/2/4/8 s so a row the server publishes just after the move replaces
  /// the local result instead of the miss being final.
  final List<Timer> _liveEvalRequeryTimers = [];

  void _cancelLiveEvalRequeries() {
    for (final timer in _liveEvalRequeryTimers) {
      timer.cancel();
    }
    _liveEvalRequeryTimers.clear();
  }

  void _rememberShownBoardEval(String fen, CloudEval eval) {
    if (eval.pvs.isEmpty || eval.depth <= 0) return;
    _lastShownBoardEval = eval;
    _lastShownBoardEvalFen = fen;
  }

  int _consecutiveWatchdogTimeouts =
      0; // Track consecutive watchdog timeouts for force recovery
  ChessGame? _analysisGame;
  ChessGameNavigatorStateManager? _analysisStateManager;
  ProviderSubscription<ChessGameNavigatorState>? _navigatorSubscription;
  bool _isInitialLoad = true;
  bool _gameReviewVisible = false;

  bool get isGameReviewVisible => _gameReviewVisible;

  /// Tracks whether the user is auto-following the latest live move.
  /// Set to false when the user manually navigates backwards, true when they
  /// return to the last move. Prevents race conditions between parseMoves()
  /// and _syncAnalysisFromNavigator() that caused the board to jump to an
  /// early move during live games.
  bool _isFollowingLive = true;
  ChessBoardStateNew? _pvPreviewSnapshot;
  int _pvPreviewEvaluationGeneration = 0;
  Timer? _autoSaveTimer;

  /// Snapshot of the game tree at last auto-save for diff detection
  String? _lastAutoSavedGameJson;

  /// The attached row was saved at copy level `moves` (contract section
  /// 10): auto-save and Update keep writing it the moves-only copy, never
  /// the analysis the board shows ([attachSavedAnalysisId]).
  bool _savedRowMovesOnly = false;
  int _parseGeneration = 0;
  ({Map<String, dynamic> data, String source})? _notationCutSourceUpdate;

  /// The round's stream and `/api/live-round`, while the game is played.
  LiveBoardFeed? _liveFeed;
  final List<void Function()> _stopLiveFeed = [];

  /// A result is often corrected at once; after that nothing more comes.
  static const Duration _afterResult = Duration(seconds: 15);
  Timer? _liveFeedEnd;

  // Deep equality is required because nag values are List<int>; MapEquality
  // alone would fall back to reference comparison on the list values.
  static const _autoSaveEquality = DeepCollectionEquality();

  void _clearActiveEvalState() {
    _activeEvalKey = null;
    _activeEvalRequestId = null;
    _activeEvalStartTime = null;
    _cancelLiveEvalRequeries();
    _stopToby();
  }

  /// This board's Toby session: Gamebase drops the board's previous position
  /// as soon as it asks about a new one.
  final String _tobySession = newTobySession();

  /// This board's Toby session. Other Toby readers on the same board (the
  /// live prediction under the notation) ask with it, so a position the
  /// engine lines already read runs one shared loop ([tobyReadingProvider]).
  String get tobySession => _tobySession;

  /// The Toby reading loop for the position being evaluated, when Toby fills
  /// the engine lines. Closing it disposes the loop and cancels its request.
  ProviderSubscription<TobyReadingState>? _tobySubscription;
  ProviderSubscription<int>? _tobyVisibilitySubscription;

  /// Completes with the loop's terminal state, or null when it was stopped.
  Completer<TobyReadingState?>? _tobyDone;

  /// Bumped per Toby apply so a late network stage never lands after the
  /// final reading.
  int _tobyApplyGeneration = 0;

  /// The cache key whose final Toby reading is on the board. Toby sends as
  /// many lines as it has candidates, often fewer than the MultiPV setting,
  /// so its final reading counts as complete without the width check;
  /// otherwise every forced re-evaluation (page swipe, resume) would restart
  /// it and blank the lines meanwhile. Cleared when a new request starts.
  String? _tobyCompleteKey;

  /// How long an active request may run before a same-position request
  /// replaces it. A Toby reading has its own 20 s budget, so it gets longer
  /// than a Stockfish search.
  Duration _staleRequestAfter() => (_activeEvalKey?.endsWith('_toby') ?? false)
      ? tobyPositionBudget + const Duration(seconds: 5)
      : const Duration(seconds: 15);

  /// Stops the running Toby loop, if any. Called on a new evaluation request,
  /// engine toggle off, visibility changes and dispose.
  void _stopToby() {
    _tobyApplyGeneration++;
    _tobySubscription?.close();
    _tobySubscription = null;
    _tobyVisibilitySubscription?.close();
    _tobyVisibilitySubscription = null;
    final done = _tobyDone;
    _tobyDone = null;
    if (done != null && !done.isCompleted) done.complete(null);
  }

  void _initializeState() {
    // Start with an initial data state to ensure proper initialization
    // The loading flag is handled by isLoadingMoves
    // Check if we're restoring from saved analysis
    // Priority: Saved analysis preference > Global session preference
    final bool isBoardFlipped =
        savedAnalysisData?.isBoardFlipped ??
        ref.read(activeBoardFlippedProvider);
    final variationComments = savedAnalysisData?.variationComments ?? const {};
    final moveNags = savedAnalysisData?.moveNags ?? const <String, List<int>>{};

    // Listen for global orientation changes to keep all boards in sync
    ref.listen<bool>(activeBoardFlippedProvider, (previous, next) {
      final currentState = state.valueOrNull;
      if (currentState != null && currentState.isBoardFlipped != next) {
        state = AsyncValue.data(currentState.copyWith(isBoardFlipped: next));
      }
    });

    if (savedAnalysisData != null) {
      debugPrint(
        '🎯 ChessBoard[$index]: Restoring from saved analysis ${savedAnalysisData!.analysisId}',
      );
      debugPrint(
        '🎯 ChessBoard[$index]: Board flipped=$isBoardFlipped, comments=${variationComments.length}',
      );

      // If this is a saved analysis with a specific orientation, update the session global
      // so subsequent swiped games inherit this orientation.
      // Use microtask to avoid "modifying during initialization" error.
      Future.microtask(() {
        if (ref.read(activeBoardFlippedProvider) != isBoardFlipped) {
          ref.read(activeBoardFlippedProvider.notifier).state = isBoardFlipped;
        }
      });
    }

    // For live games, seed the board with the current live FEN so it renders
    // the actual position immediately instead of flashing Chess.initial.
    final liveFenPosition = _tryParseLiveFenPlaceholder();

    state = AsyncValue.data(
      ChessBoardStateNew(
        game: game,
        pgnData: null,
        isLoadingMoves: true,
        fenData: game.fen,
        evaluation: null,
        isEvaluating: false,
        isAnalysisMode: true,
        isBoardFlipped: isBoardFlipped, // Restore from saved analysis
        variationComments: Map<String, String>.from(
          variationComments,
        ), // Restore comments
        moveNags: {
          for (final entry in moveNags.entries)
            entry.key: List<int>.from(entry.value),
        }, // Restore user-applied NAGs
        position: liveFenPosition,
        analysisState: liveFenPosition != null
                ? AnalysisBoardState(position: liveFenPosition)
                : const AnalysisBoardState(),
      ),
    );
    Future.microtask(() {
      if (!mounted) return;
      unawaited(parseMoves());
    });

    ref.listen<bool>(tobyReaderHasPremiumProvider, (previous, next) {
      // The entitlement projection can be flushing while the Board renders.
      // Do not modify the Board provider during that provider's build.
      scheduleMicrotask(() {
        if (!mounted || ref.read(tobyReaderHasPremiumProvider) != next) return;
        final settings = ref.read(engineSettingsProviderNew).valueOrNull;
        if (_usesToby(settings, previous ?? false) !=
            _usesToby(settings, next)) {
          _onPrimaryEngineChanged();
        }
      });
    });

    // Listen for engine settings changes and clear cache to force re-evaluation
    ref.listen<AsyncValue<EngineSettings>>(boardEngineSettingsProvider, (
      previous,
      next,
    ) {
      // Skip the initial fire during provider initialization to avoid
      // "Providers are not allowed to modify other providers during their initialization"
      if (previous == null) return;

      final prevValue = previous.value;
      final nextValue = next.value;

      if (prevValue != nextValue && nextValue != null) {
        final entitled = ref.read(tobyReaderHasPremiumProvider);
        final engineChanged =
            _usesToby(prevValue, entitled) != _usesToby(nextValue, entitled);
        if (engineChanged) {
          _onPrimaryEngineChanged();
          return;
        }
        final searchChanged =
            prevValue == null ||
            prevValue.searchTimeIndex != nextValue.searchTimeIndex ||
            prevValue.principalVariationIndex !=
                nextValue.principalVariationIndex ||
            prevValue.maxArrowsOnBoard != nextValue.maxArrowsOnBoard;
        if (!searchChanged) return;
        _releaseLog('');
        _releaseLog('🔄 ═══ ENGINE SETTINGS CHANGED ═══');
        _releaseLog('   Previous:');
        _releaseLog(
          '     - Search Time: ${prevValue?.searchTimeLabel() ?? "null"}',
        );
        _releaseLog(
          '     - PV Setting: ${prevValue?.principalVariationLabel() ?? "null"}',
        );
        _releaseLog(
          '     - Engine Visibility: ${prevValue?.showEngineAnalysis ?? "null"}',
        );
        _releaseLog('   New:');
        _releaseLog('     - Search Time: ${nextValue.searchTimeLabel()}');
        _releaseLog(
          '     - PV Setting: ${nextValue.principalVariationLabel()}',
        );
        _releaseLog(
          '     - Engine Visibility: ${nextValue.showEngineAnalysis}',
        );
        _releaseLog(
          '     - Search Duration: ${nextValue.searchDurationFor(EngineComponent.evaluationGauge)?.inSeconds}s',
        );
        _releaseLog(
          '     - Max Depth: ${nextValue.maxDepthFor(EngineComponent.evaluationGauge)}',
        );
        _releaseLog('');

        final currentState = state.valueOrNull;
        if (currentState != null &&
            currentState.principalVariations.isNotEmpty) {
          state = AsyncData(
            currentState.copyWith(
            principalVariations: const [],
            principalVariationsBaseFen: null,
            selectedVariantIndex: null,
            variantBaseFen: null,
            variantMovePointer: const [],
            ),
          );
        }

        // Check if PV setting specifically changed (not just search time)
        final pvSettingChanged =
            prevValue?.principalVariationIndex !=
            nextValue.principalVariationIndex;

        if (pvSettingChanged) {
          // Always trigger re-evaluation when PV setting changes
          // This ensures new PVs are fetched even if user navigates away and back
          _releaseLog(
            '   → Forcing re-evaluation with new PV setting=${nextValue.principalVariationLabel()} (was ${prevValue?.principalVariationLabel() ?? "null"})...',
          );
          _evaluatePosition(force: true, forceRestart: true);
          _releaseLog('   ✅ Re-evaluation triggered for PV setting change');
        } else {
          // For other settings (like search time), only re-evaluate if currently visible
          final currentVisiblePage = ref.read(
            currentlyVisiblePageIndexProvider,
          );
          if (index == currentVisiblePage) {
            _releaseLog('   → Forcing re-evaluation with new settings...');
            _evaluatePosition(force: true, forceRestart: true);
            _releaseLog('   ✅ Re-evaluation triggered');
          } else {
            _releaseLog(
              '   🚫 Skipping re-evaluation for non-visible game (page $index, visible: $currentVisiblePage)',
            );
          }
        }
      }
    }, fireImmediately: true);
  }

  String? _currentPositionFen() {
    final currentState = state.value;
    if (currentState == null) {
      return null;
    }
    final position = currentState.isAnalysisMode
            ? currentState.analysisState.position
            : currentState.position;
    return position?.fen;
  }

  int _currentMultiPvSetting() {
    final engineSettingsAsync = ref.read(boardEngineSettingsProvider);
    final engineSettings = engineSettingsAsync.value ?? const EngineSettings();
    return engineSettings.resolveBoardSearchProfile().multiPv;
  }

  void _registerPendingEvaluation(String fen) {
    final normalizedFen = _normalizeFen(fen);
    _pendingEvalFen = normalizedFen;
    _scheduleEvalWatchdog(normalizedFen);
  }

  void _scheduleEvalWatchdog(String normalizedFen) {
    _evalWatchdogTimer?.cancel();
    _evalWatchdogTimer = Timer(
      _evalWatchdogInterval,
      () => _handleEvalWatchdogTimeout(normalizedFen),
    );
  }

  bool _hasRecentDepthProgressForFen(String targetFen) {
    final depthMap = ref.read(engineDepthTrackerProvider);
    final now = DateTime.now();
    final maxAge = Duration(
      milliseconds: _evalWatchdogInterval.inMilliseconds * 2,
    );

    for (final component in const <EngineComponent>[
      EngineComponent.evaluationGauge,
      EngineComponent.principalVariation,
    ]) {
      final progress = depthMap[component];
      if (progress == null) continue;
      if (_normalizeFen(progress.fenFragment) != targetFen) continue;
      if (now.difference(progress.timestamp) <= maxAge) {
        return true;
      }
    }

    return false;
  }

  void _handleEvalWatchdogTimeout(String targetFen) {
    if (!mounted || _pendingEvalFen != targetFen) {
      return;
    }
    // A Toby read keeps its own budget and never runs Stockfish: a held poll
    // is not a stalled engine, so the watchdog stands down for it.
    if (_tobyDone != null) return;

    final visibleIndex = ref.read(currentlyVisiblePageIndexProvider);
    if (visibleIndex != index || _cancelEvaluation || _isLongPressing) {
      _scheduleEvalWatchdog(targetFen);
      return;
    }

    final currentFen = _currentPositionFen();
    if (currentFen == null) {
      _pendingEvalFen = null;
      _cancelEvalWatchdog();
      return;
    }
    final normalizedCurrent = _normalizeFen(currentFen);
    if (normalizedCurrent != targetFen) {
      return;
    }

    final isEvaluating = state.value?.isEvaluating ?? false;
    if (!isEvaluating) {
      _pendingEvalFen = null;
      _cancelEvalWatchdog();
      return;
    }

    final int multiPv = _currentMultiPvSetting();
    final targetKey = _fenCacheKey(targetFen, multiPV: multiPv);
    final bool hasActiveEval =
        _activeEvalRequestId != null && _activeEvalKey == targetKey;

    // Check how long the evaluation has been running
    final evalDuration = _activeEvalStartTime != null
            ? DateTime.now().difference(_activeEvalStartTime!)
            : Duration.zero;

    final stateSnapshot = state.value;
    final hasTargetPvProgress =
        stateSnapshot != null &&
        stateSnapshot.principalVariationsBaseFen != null &&
        _normalizeFen(stateSnapshot.principalVariationsBaseFen!) == targetFen &&
        stateSnapshot.principalVariations.isNotEmpty;
    final hasRecentDepthProgress = _hasRecentDepthProgressForFen(targetFen);

    // If Stockfish is still producing data for this FEN, keep monitoring without forcing a restart.
    if (hasActiveEval && (hasTargetPvProgress || hasRecentDepthProgress)) {
      _scheduleEvalWatchdog(targetFen);
      return;
    }

    // Give deep searches time to breathe before declaring a stall.
    if (hasActiveEval && evalDuration < _evalWatchdogMinActiveRuntime) {
      _scheduleEvalWatchdog(targetFen);
      return;
    }

    _consecutiveWatchdogTimeouts++;
    _releaseLog(
      '⚠️ EVAL WATCHDOG: Stalled evaluation for $targetFen (duration: ${evalDuration.inSeconds}s, consecutive: $_consecutiveWatchdogTimeouts), forcing restart',
    );
    _pendingEvalFen = null;
    _cancelEvalWatchdog();
    _cancelEvaluation = false;
    _clearActiveEvalState();

    // Cancel this provider's stuck Stockfish evaluations
    unawaited(
      StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId),
    );

    // Clear the evaluating flag to prevent UI from being stuck
    if (stateSnapshot != null && stateSnapshot.isEvaluating) {
      state = AsyncValue.data(stateSnapshot.copyWith(isEvaluating: false));
    }

    // If we've had too many consecutive watchdog timeouts, give up to prevent infinite loop
    final stockfish = StockfishSingleton();

    if (_consecutiveWatchdogTimeouts >= 6) {
      _releaseLog(
        '🛑 EVAL WATCHDOG: Giving up after $_consecutiveWatchdogTimeouts timeouts, final recovery attempt',
      );
      _consecutiveWatchdogTimeouts = 0;
      stockfish.forceRecovery().then((_) {
        if (mounted) {
          Future.delayed(const Duration(milliseconds: 1000), () {
            // forceRestart: true — stall recovery must re-run even if partial PVs linger
            if (mounted) {
              _evaluatePosition(force: true, forceRestart: true);
            }
          });
        }
      });
      return;
    }

    // After 3+ timeouts, force recovery regardless of engine health state
    // (engine can appear "ready" while actually unresponsive)
    if (_consecutiveWatchdogTimeouts >= 3) {
      _releaseLog(
        '🔧 EVAL WATCHDOG: Forcing recovery after $_consecutiveWatchdogTimeouts timeouts (state: ${stockfish.engineStateDebug})',
      );
      stockfish.forceRecovery().then((_) {
        if (mounted) {
          _evaluatePosition(force: true, forceRestart: true);
        }
      });
      return;
    }

    // Simple delayed retry for early timeouts
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        _evaluatePosition(force: true, forceRestart: true);
      }
    });
  }

  void _resolvePendingEvaluation(String fen) {
    if (_pendingEvalFen == null) {
      return;
    }
    final normalizedFen = _normalizeFen(fen);
    if (_pendingEvalFen == normalizedFen) {
      _pendingEvalFen = null;
      _cancelEvalWatchdog();
      // Reset consecutive watchdog timeouts on successful evaluation
      _consecutiveWatchdogTimeouts = 0;
      // A genuinely resolved evaluation clears the retry circuit-breaker.
      _evalRetryCount = 0;
      _evalRetryFen = null;
    }
  }

  /// Stop watchdog tracking for an evaluation that ended without a usable
  /// result. Preserve the retry counter so repeated cancellations can reach
  /// the circuit breaker.
  void _abandonPendingEvaluation(String fen) {
    final normalizedFen = _normalizeFen(fen);
    if (_pendingEvalFen == normalizedFen) {
      _pendingEvalFen = null;
      _cancelEvalWatchdog();
    }
  }

  /// Re-run the evaluation for [fen] after a cancellation/failure, but cap the
  /// number of consecutive same-position retries. The retry sites use
  /// `_evaluatePosition(force: true)`, which previously bypassed coalescing;
  /// without a cap a position that keeps failing (e.g. Stockfish disabled in
  /// debug) or whose PVs keep getting rejected would re-fire with no delay
  /// forever and freeze the UI isolate. After the cap we stop and clear the
  /// loading flag instead. Same-FEN coalesce / complete short-circuit still
  /// apply unless a newer request already owns the position.
  void _retryEvaluationForFen(String fen, {required String reason}) {
    final normalizedFen = _normalizeFen(fen);
    if (_evalRetryFen == normalizedFen) {
      _evalRetryCount++;
    } else {
      _evalRetryFen = normalizedFen;
      _evalRetryCount = 1;
    }
    if (_evalRetryCount > _maxConsecutiveEvalRetries) {
      _releaseLog(
        '🛑 EVAL: Aborting retry loop for $normalizedFen after '
        '$_evalRetryCount attempts ($reason) to avoid freezing the UI',
      );
      final snapshot = state.value;
      if (snapshot != null && snapshot.isEvaluating) {
        state = AsyncValue.data(snapshot.copyWith(isEvaluating: false));
      }
      _abandonPendingEvaluation(fen);
      return;
    }
    // Do not forceRestart: if a newer same-FEN eval is already in flight or
    // cascade already applied a complete multiPV, the restart policy no-ops.
    _evaluatePosition(force: true);
  }

  void _cancelEvalWatchdog({bool resetPending = false}) {
    _evalWatchdogTimer?.cancel();
    _evalWatchdogTimer = null;
    if (resetPending) {
      _pendingEvalFen = null;
    }
  }

  /// Get evaluation with consistent perspective for evaluation bar display
  /// BULLETPROOF evaluation perspective handler
  /// This method GUARANTEES that ALL evaluations are in WHITE'S PERSPECTIVE
  ///
  /// The cascade provider (current_eval_provider.dart) already converts
  /// Stockfish evaluations to white's perspective before caching.
  /// Lichess API returns evaluations in white's perspective by default.
  ///
  /// Contract:
  /// - Input: evaluation from engines (Stockfish, Lichess, etc.)
  ///   Most engines report scores from the SIDE TO MOVE perspective.
  /// - Output: must be normalized to White's perspective.
  /// - Positive (+) = White advantage, regardless of side to move
  /// - Negative (-) = Black advantage
  double _getConsistentEvaluation(double evaluation, String fen) {
    final parts = fen.split(' ');
    final isWhiteToMove = parts.length > 1 ? parts[1] == 'w' : true;
    final normalizedEval = isWhiteToMove ? evaluation : -evaluation;

    // VALIDATION: Extreme values should only occur in mate scenarios
    if (normalizedEval.abs() > 100.0 && normalizedEval.abs() < 99999) {
      // TEMPO-01-COMMENT
      // _releaseLog(
      //   '⚠️ EVAL WARNING: Unusual evaluation value $normalizedEval for FEN: $fen',
      // );
    }

    return normalizedEval;
  }

  int? _getConsistentMate(int? mate, String fen) {
    if (mate == null || mate == 0) return mate;
    final parts = fen.split(' ');
    final isWhiteToMove = parts.length > 1 ? parts[1] == 'w' : true;
    return isWhiteToMove ? mate : -mate;
  }

  double _normalizeEvaluationForPerspective(
    double evaluation,
    String fen, {
    required bool whitePerspective,
  }) {
    return whitePerspective
        ? evaluation
        : _getConsistentEvaluation(evaluation, fen);
  }

  int? _normalizeMateForPerspective(
    int? mate,
    String fen, {
    required bool whitePerspective,
  }) {
    if (mate == null || mate == 0) return mate;
    return whitePerspective ? mate : _getConsistentMate(mate, fen);
  }

  double _evaluationFromPv(Pv pv, String fen) {
    return _normalizeEvaluationForPerspective(
      pv.cp / 100.0,
      fen,
      whitePerspective: pv.whitePerspective,
    );
  }

  int? _mateFromPv(Pv pv, String fen) {
    return _normalizeMateForPerspective(
      pv.mate,
      fen,
      whitePerspective: pv.whitePerspective,
    );
  }

  String _fenCacheKey(String fen, {int? multiPV}) {
    final parts = fen.split(' ');
    final baseFen = parts.length < 4
            ? fen
            : '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}';

    // Toby and Stockfish answer the same position differently: a switch of
    // source must never coalesce with, or count as, the other's result.
    final source = usesTobyOnBoard ? '_toby' : '';

    // Include multiPV count in cache key to prevent wrong PV count being returned
    // e.g., cached 3-PV result shouldn't be returned when user wants 5 PVs
    if (multiPV != null && multiPV > 0) {
      return '${baseFen}_pv$multiPV$source';
    }
    return '$baseFen$source';
  }

  void _updateLastSeenMoveCount(int moveCount) {
    Future.microtask(() {
      if (!mounted) return;
      final current = ref.read(lastSeenMoveCountProvider);
      ref.read(lastSeenMoveCountProvider.notifier).state = {
        ...current,
        game.gameId: moveCount,
      };
    });
  }

  void _handleGameStreamUpdate(
    Map<String, dynamic> gameData, {
    required String source,
    bool takenBack = false,
  }) {
    _releaseLog(
      '📦 DATA[$source]: game ${game.gameId}, '
      'white_clock=${gameData['last_clock_white']}, '
      'black_clock=${gameData['last_clock_black']}, '
      'pgn_length=${(gameData['pgn'] as String?)?.length ?? 0}',
    );

    final currentState = state.valueOrNull;
    if (currentState == null) return;
    if (gameData['status'] case final String text) {
      _followWhilePlayed(_parseGameStatus(text));
    }
    if (_analysisNavigator?.state.game.hasLocalNotationCut == true) {
      // Keep the latest relay snapshot for Undo while the edited line is open.
      // What a row does not say, such as notation that lags, stays known.
      _notationCutSourceUpdate = (
        data: {
          ...?_notationCutSourceUpdate?.data,
          for (final MapEntry(:key, :value) in gameData.entries)
            if (value != null) key: value,
        },
        source: source,
      );
      return;
    }
    // A game taken back below what the reader sees, or one that replaces the
    // sample shown for a game without moves.
    final acceptShorter =
        takenBack || currentState.pgnData == _getSamplePgnData();

    // Check if PGN has changed (new moves)
    final newPgn = gameData['pgn'] as String?;
    final previousResolvedPgn = currentState.pgnData ?? game.pgn;
    final pgnChanged = newPgn != null && newPgn != previousResolvedPgn;
    final streamStatus = gameData['status'] as String?;
    final liveLastMove = gameData['last_move'] as String? ?? game.lastMove;
    final rawLiveFen = gameData['fen'] as String? ?? game.fen;
    final resolvedLiveFen =
        resolveFreshestGameFen(
          fen: rawLiveFen,
          pgn: newPgn ?? game.pgn,
          lastMove: liveLastMove,
        ) ??
        rawLiveFen;

    // Update game data with ALL stream values including PGN
    game = game.copyWith(
      pgn: newPgn ?? game.pgn,
      fen: resolvedLiveFen,
      lastMove: liveLastMove,
      lastMoveTime: gameData['last_move_time'] != null
              ? DateTime.tryParse(gameData['last_move_time'] as String)
              : game.lastMoveTime,
      whiteClockSeconds: (gameData['last_clock_white'] as num?)?.round(),
      blackClockSeconds: (gameData['last_clock_black'] as num?)?.round(),
      gameStatus: streamStatus != null
              ? _parseGameStatus(streamStatus)
              : game.gameStatus,
    );

    // Update state immediately with new game object to show clock changes
    state = AsyncValue.data(currentState.copyWith(game: game));

    // Stop auto-following when game finishes
    if (game.gameStatus.isFinished) {
      _isFollowingLive = false;
    }

    final liveFenChanged =
        resolvedLiveFen != null &&
        resolvedLiveFen.trim().isNotEmpty &&
        (currentState.position == null ||
            _normalizeFen(currentState.position!.fen) !=
                _normalizeFen(resolvedLiveFen));

    // Update moves when PGN changes, or when the FEN/last_move pair reaches
    // the next ply before the PGN column catches up.
    if (pgnChanged || liveFenChanged) {
      final liveFen = resolvedLiveFen;
      final liveUci = liveLastMove;
      bool fastPathSuccess = false;

      // Audit Optimization: Fast-path incremental move application.
      // If we have a single new move (UCI) and its resulting FEN matches
      // the server's new FEN, we can just append it instead of reparsing the whole PGN.
      if (liveFen != null && liveUci != null) {
        try {
          // Find the actual final position from all moves
          Position finalPos =
              currentState.startingPosition ??
              Position.setupPosition(
                Rule.chess,
                Setup.parseFen(_defaultStartFen),
              );
          for (final m in currentState.allMoves) {
            finalPos = finalPos.play(m);
          }

          final extraMove = Move.parse(liveUci);
          if (extraMove != null && finalPos.isLegal(extraMove)) {
            final sanResult = finalPos.makeSan(extraMove);
            final candidatePos = finalPos.play(extraMove);

            if (_normalizeFen(candidatePos.fen) == _normalizeFen(liveFen)) {
              _releaseLog(
                '⚡ FAST PATH[$source]: Appending incremental move '
                '$liveUci without full PGN parse',
              );
              final nextPgnData = newPgn ?? currentState.pgnData ?? game.pgn;

              final newAllMoves = [...currentState.allMoves, extraMove];
              final newMoveSans = [...currentState.moveSans, sanResult.$2];

              final isWhiteMove = newAllMoves.length % 2 == 1;
              final timeStr = _resolveMoveTimeFromGameSnapshot(
                game,
                isWhiteMove: isWhiteMove,
              );
              final newMoveTimes = [...currentState.moveTimes, timeStr];

              final displayedMoveIndex =
                  currentState.analysisState.currentMoveIndex;
              final wasViewingLastMove =
                  displayedMoveIndex == currentState.allMoves.length - 1;
              final isFollowing = game.gameStatus.isOngoing
                      ? _isFollowingLive || currentState.allMoves.isEmpty
                      : wasViewingLastMove;
              final newMoveIndex = isFollowing
                      ? newAllMoves.length - 1
                      : displayedMoveIndex
                          .clamp(-1, newAllMoves.length - 1)
                          .toInt();

              Position displayPosition = currentState.analysisState.position;
              Move? displayLastMove = currentState.analysisState.lastMove;
              if (isFollowing) {
                displayPosition =
                    currentState.startingPosition ??
                    Position.setupPosition(
                      Rule.chess,
                      Setup.parseFen(_defaultStartFen),
                    );
                displayLastMove = null;
                if (newMoveIndex >= 0 && newMoveIndex < newAllMoves.length) {
                  for (int i = 0; i <= newMoveIndex; i++) {
                    displayLastMove = newAllMoves[i];
                    displayPosition = displayPosition.play(newAllMoves[i]);
                  }
                }
              }

              final newState = currentState.copyWith(
                game: game,
                position: candidatePos,
                lastMove: extraMove,
                allMoves: newAllMoves,
                moveSans: newMoveSans,
                moveTimes: newMoveTimes,
                currentMoveIndex: newMoveIndex,
                pgnData: nextPgnData,
                analysisState: currentState.analysisState.copyWith(
                  position: displayPosition,
                  lastMove: displayLastMove,
                  currentMoveIndex: newMoveIndex,
                  allMoves: newAllMoves,
                  moveSans: newMoveSans,
                ),
                hasUnseenMoves: !isFollowing,
                evaluation: isFollowing ? null : currentState.evaluation,
                isEvaluating: isFollowing ? true : currentState.isEvaluating,
              );

              state = AsyncValue.data(newState);

              final changedPgn = pgnChanged ? newPgn : null;
              final changedPgnPosition = resolveFinalPositionFromPgn(
                changedPgn,
              );
              if (changedPgn != null &&
                  changedPgnPosition != null &&
                  _normalizeFen(changedPgnPosition.fen) ==
                      _normalizeFen(liveFen)) {
                _analysisNavigator?.updateWithLatestGame(
                  _createChessGameFromPgn(changedPgn),
                  goToTail: isFollowing,
                );
              } else {
                _appendFastPathMoveToNavigator(
                  previousFinalPosition: finalPos,
                  nextPosition: candidatePos,
                  move: extraMove,
                  san: sanResult.$2,
                  clockTime: timeStr,
                  goToTail: isFollowing,
                );
              }

              if (isFollowing) {
                _updateLastSeenMoveCount(newMoveSans.length);

                final currentVisiblePage = ref.read(
                  currentlyVisiblePageIndexProvider,
                );
                if (index == currentVisiblePage) {
                  _updateEvaluation(force: true);
                }
              }

              fastPathSuccess = true;
            }
          }
        } catch (_) {
          // Fast path failed, fallback to full parse
        }
      }

      if (!fastPathSuccess) {
        final pgnToParse = newPgn;
        if (!pgnChanged || pgnToParse == null) return;
        _releaseLog(
          '🆕 NEW MOVES[$source]: Reparsing PGN for game ${game.gameId}',
        );
        _hasParsedMoves = false;
        unawaited(
          parseMoves(pgnOverride: pgnToParse, acceptShorter: acceptShorter),
        );
      }
    }
  }

  void _appendFastPathMoveToNavigator({
    required Position previousFinalPosition,
    required Position nextPosition,
    required Move move,
    required String san,
    required String clockTime,
    required bool goToTail,
  }) {
    final navigator = _analysisNavigator;
    if (navigator == null) return;

    final clock = clockTime.trim();
    final appendedMove = ChessMove(
      num: previousFinalPosition.fullmoves,
      fen: nextPosition.fen,
      san: san,
      uci: move.uci,
      turn: previousFinalPosition.turn == Side.white
              ? ChessColor.white
              : ChessColor.black,
      clockTime: clock.isEmpty ? null : clock,
    );
    // `_analysisGame` is the navigator provider's family key (ChessGame has
    // identity equality). Reassigning it here pointed every later read at a
    // fresh navigator nobody listens to, parked on the starting position: the
    // reader's moves then failed the sync check and the notation stopped
    // taking live moves. Keep the key; update the navigator in place.
    navigator.appendLiveMove(
      appendedMove,
      fromFen: previousFinalPosition.fen,
      goToTail: goToTail,
    );
  }

  void _setupPgnStreamListener() {
    // Only listen to game updates stream if the game is ongoing
    _releaseLog(
      '🔧 STREAM SETUP: game ${game.gameId}, index: $index, status: ${game.gameStatus}',
    );

    if (game.gameStatus.isOngoing) {
      _releaseLog('✅ LISTENER ACTIVE for game ${game.gameId}');
      // CONSOLIDATED: One stream for ALL game data (PGN, clocks, status, etc.)
      ref.listen(gameUpdatesStreamProvider(game.gameId), (previous, next) {
        _releaseLog('📡 STREAM EVENT for game ${game.gameId}');
        next.whenData((gameData) {
          if (gameData == null) return;
          _takeRealtimeRow(gameData, source: 'stream');
        });
      });

      // If the list/card view already has a live stream subscription for this
      // game, Riverpod may hand us the cached latest row without triggering the
      // listener immediately. Seed from that cached value so reopening the
      // board does not wait for yet another move to catch up.
      final seededGameData = ref
          .read(gameUpdatesStreamProvider(game.gameId))
          .valueOrNull;
      if (seededGameData != null) {
        Future.microtask(() {
          if (!mounted) return;
          _releaseLog('🌱 STREAM SEED for game ${game.gameId}');
          _takeRealtimeRow(seededGameData, source: 'seed');
        });
      }
      _setupLiveFeed();
    }
  }

  void _takeRealtimeRow(Map<String, dynamic> row, {required String source}) {
    final feed = _liveFeed;
    final admitted = feed == null ? row : feed.admit(row);
    if (admitted != null) _handleGameStreamUpdate(admitted, source: source);
  }

  /// Moves within a moment where the round is streamed. Elsewhere Realtime and
  /// `LiveCatchUp` bring them, and nothing more is asked for.
  void _setupLiveFeed() {
    final roundId = game.roundId;
    final gameId = game.gameId;
    if (game.source != GameSource.supabase ||
        gameId.isEmpty ||
        !isLiveRoundId(roundId)) {
      return;
    }
    _liveFeed = LiveBoardFeed(
      isStreamed: () => ref.read(liveWsClientProvider).isAlive(roundId),
      shown: _shownBroadcast,
      apply: (row, {required source, required takenBack}) {
        if (!mounted) return;
        _handleGameStreamUpdate(row, source: source, takenBack: takenBack);
      },
      readRow: () async {
        final rows = await ref
            .read(gameStreamRepositoryProvider)
            .fetchLiveGameRows([gameId]);
        return rows.firstOrNull;
      },
    );
    _followLiveFeed();
  }

  void _followLiveFeed() {
    final feed = _liveFeed;
    if (feed == null || _stopLiveFeed.isNotEmpty) return;
    final roundId = game.roundId;
    final gameId = game.gameId;
    _stopLiveFeed
      ..add(ref.read(liveWsClientProvider).watch(roundId, gameId, feed.take))
      ..add(
        ref.read(liveRoundRowsProvider).watchReads(roundId, gameId, feed.take),
      );
  }

  /// Lets go of the round a moment after the result, and takes it up again if
  /// the game goes on. [_liveFeed] stays, to keep late rows out.
  void _followWhilePlayed(GameStatus status) {
    if (_liveFeed == null) return;
    if (!status.isFinished) {
      _liveFeedEnd?.cancel();
      _liveFeedEnd = null;
      if (status.isOngoing) _followLiveFeed();
    } else if (_stopLiveFeed.isNotEmpty) {
      _liveFeedEnd ??= Timer(_afterResult, _leaveLiveFeed);
    }
  }

  void _leaveLiveFeed() {
    _liveFeedEnd?.cancel();
    _liveFeedEnd = null;
    for (final stop in _stopLiveFeed) {
      stop();
    }
    _stopLiveFeed.clear();
  }

  /// The broadcast's game as the board has it, whatever the reader looks at.
  LiveBoardState? _shownBroadcast() {
    final current = mounted ? state.valueOrNull : null;
    if (current == null ||
        current.isLoadingMoves ||
        _analysisNavigator == null) {
      return null;
    }
    final cut = _analysisNavigator?.state.game.hasLocalNotationCut == true
        ? _notationCutSourceUpdate?.data['pgn'] as String?
        : null;
    var pgn = cut ?? current.pgnData;
    if (pgn == null) return null;
    if (pgn == _getSamplePgnData()) pgn = '*';

    final status = switch (game.gameStatus) {
      GameStatus.whiteWins => '1-0',
      GameStatus.blackWins => '0-1',
      GameStatus.draw => '1/2-1/2',
      GameStatus.ongoing || GameStatus.unknown => '*',
    };
    LiveBoardState? stateOf(String pgn) => LiveBoardState.fromPgn(
      pgn,
      status: status,
      lastMoveTime: game.lastMoveTime?.millisecondsSinceEpoch,
      clockWhite: game.whiteClockSeconds?.toDouble(),
      clockBlack: game.blackClockSeconds?.toDouble(),
      hasUserVariation: !_isFollowingLive,
    );
    final shown = stateOf(pgn);
    // A row can bring a move before its notation has it. The board then shows
    // one more than the text.
    final position = livePositionKey(current.position?.fen);
    final last = current.lastMove?.uci;
    if (cut != null ||
        shown == null ||
        last == null ||
        position == null ||
        position == livePositionKey(shown.fen)) {
      return shown;
    }
    final played = reduceLiveBoard(
      shown,
      LiveIncoming(
        source: LiveSource.realtime,
        at: 0,
        board: WireBoard({
          'id': game.gameId,
          'ply': shown.ply + 1,
          'fen': current.position!.fen,
          'lm': last,
          'st': status,
        }),
      ),
    );
    return played.action == LiveAction.appendMove
        ? stateOf(played.state.pgn!)
        : shown;
  }

  static const String _defaultStartFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  String? _buildPgnFromSavedAnalysis() {
    final savedGame = savedAnalysisData?.chessGame;
    if (savedGame == null) return null;

    var pgn = exportGameToPgn(savedGame);
    final hasFenHeader = savedGame.metadata.keys.any(
      (key) => key.toLowerCase() == 'fen',
    );
    final needsFenHeader =
        savedGame.startingFen.isNotEmpty &&
        savedGame.startingFen != _defaultStartFen &&
        !hasFenHeader;

    if (needsFenHeader) {
      final sections = pgn.split('\n\n');
      if (sections.length >= 2) {
        final headers = sections.first;
        final body = sections.sublist(1).join('\n\n');
        pgn =
            '$headers\n[FEN "${savedGame.startingFen}"]\n[SetUp "1"]\n\n$body';
      } else {
        pgn = '[FEN "${savedGame.startingFen}"]\n[SetUp "1"]\n\n${pgn.trim()}';
      }
    }

    return pgn;
  }

  GameStatus _parseGameStatus(String status) {
    switch (status) {
      case '1-0':
        return GameStatus.whiteWins;
      case '0-1':
        return GameStatus.blackWins;
      case '1/2-1/2':
      case '½-½':
        return GameStatus.draw;
      case '*':
        return GameStatus.ongoing;
      default:
        return GameStatus.unknown;
    }
  }

  Future<void> parseMoves({
    String? pgnOverride,
    bool acceptShorter = false,
  }) async {
    if (_analysisNavigator?.state.game.hasLocalNotationCut == true) return;
    // Don't reparse if already parsing or already parsed
    if (_hasParsedMoves) return;
    _hasParsedMoves = true;
    final thisGeneration = ++_parseGeneration;

    // Get current state or null if in loading state (first initialization)
    final currentState = state.value;

    try {
      String? pgn = pgnOverride ?? game.pgn;
      // Reuse a mounted neighbouring card's snapshot without starting a new
      // prefetch. The normal per-board fetch below still handles cache misses.
      if (pgn == null || pgn.isEmpty) {
        final snapshot = tourGameSnapshotProvider(game.gameId);
        if (ref.exists(snapshot)) {
          pgn = ref.read(snapshot).valueOrNull?.pgn;
        }
      }

      Future<String?> fetchRemotePgn({required bool requireMoves}) async {
        final expected = requireMoves ? 'moves' : 'PGN';
        String? fallback;

        // 1) Supabase: live/tournament games.
        try {
          final supabasePgn = await ref
              .read(gameRepositoryProvider)
              .getGamePgn(game.gameId);
          if (supabasePgn != null && supabasePgn.trim().isNotEmpty) {
            if (!requireMoves) {
              _releaseLog(
                '✅ PGN fetch: Supabase provided $expected for ${game.gameId}',
              );
              return supabasePgn;
            }

            fallback ??= supabasePgn;
            if (pgnHasMoves(supabasePgn)) {
              _releaseLog(
                '✅ PGN fetch: Supabase provided $expected for ${game.gameId}',
              );
              return supabasePgn;
            }
          }
        } on ApiException catch (e) {
          _releaseLog('⚠️ PGN lookup skipped for ${game.gameId}: $e');
        } catch (e) {
          _releaseLog('⚠️ PGN lookup failed for ${game.gameId}: $e');
        }

        // 2) Gamebase: library / global search games.
        try {
          final gamebaseRepo = ref.read(gamebaseRepositoryProvider);
          final gameWithPgn = await gamebaseRepo.getGameWithPgn(game.gameId);
          if (gameWithPgn == null) return fallback;

          final selected = selectGamebaseBoardPgn(
            rawPgn: gameWithPgn.pgn,
            data: gameWithPgn.data,
          );
          if (selected != null) {
            _releaseLog(
              '✅ PGN fetch: Gamebase provided $expected for ${game.gameId}',
            );
            return selected;
          }

          if (!requireMoves) {
            final built = buildPgnFromGamebaseData(gameWithPgn.data);
            for (final candidate in [built, gameWithPgn.pgn]) {
              final trimmed = candidate?.trim();
              if (trimmed != null && trimmed.isNotEmpty) {
                return trimmed;
              }
            }
          }
        } catch (e) {
          _releaseLog('⚠️ Gamebase PGN lookup failed for ${game.gameId}: $e');
        }

        return fallback;
      }

      // Prefer locally saved analysis data to avoid remote lookups for archived games
      if ((pgn == null || pgn.isEmpty) && savedAnalysisData != null) {
        pgn = _buildPgnFromSavedAnalysis();
      }

      // If we have no PGN, fetch the best available one (even if it has no
      // moves) to avoid falling back to placeholder/sample PGNs.
      if (pgn == null || pgn.trim().isEmpty) {
        final fetched = await fetchRemotePgn(requireMoves: false);
        if (!mounted || thisGeneration != _parseGeneration) return;
        if (fetched != null) {
          pgn = fetched;
          game = game.copyWith(pgn: pgn);
        }
      }

      if ((pgn == null || pgn.trim().isEmpty) &&
          (game.fen?.isNotEmpty ?? false)) {
        pgn = _buildFenFallbackPgn(game.fen!);
      }

      // Ensure PGN is not empty
      if (pgn == null || pgn.trim().isEmpty) {
        pgn = _getSamplePgnData();
      }

      var resolvedPgn = pgn;

      // Avoid expensive re-parse when nothing changed (e.g. clock-only updates)
      if (currentState != null && currentState.pgnData == resolvedPgn) {
        state = AsyncValue.data(
          currentState.copyWith(game: game, isLoadingMoves: false),
        );
        _liveFeed?.loaded();
        return;
      }

      game = game.copyWith(pgn: resolvedPgn);
      var hasAttemptedUpgrade = false;
      late PgnGame gameData;
      late Position startingPos;
      late List<Move> allMoves;
      late List<String> moveSans;
      Move? lastMove;
      late Position finalPos;

      while (true) {
        gameData = PgnGame.parsePgn(resolvedPgn);
        try {
          startingPos = PgnGame.startingPosition(gameData.headers);
        } on PositionSetupException catch (e, st) {
          // Non-standard variant (e.g. Chess960/odds) whose starting FEN
          // dartchess can't set up. These occasionally slip past variant
          // filtering; surface a clean error state instead of letting the throw
          // escape through the eval microtask (Sentry CHESSEVER-1PB).
          if (mounted && thisGeneration == _parseGeneration) {
            state = AsyncValue.error(e, st);
          }
          return;
        }

        Position tempPos = startingPos;
        allMoves = [];
        moveSans = [];

        for (final node in gameData.moves.mainline()) {
          final move = tempPos.parseSan(node.san);
          if (move == null) break;
          allMoves.add(move);
          moveSans.add(node.san);
          tempPos = tempPos.play(move);
        }

        final lastMoveIndex = allMoves.length - 1;
        lastMove = null;
        finalPos = startingPos;
        for (int i = 0; i <= lastMoveIndex; i++) {
          lastMove = allMoves[i];
          finalPos = finalPos.play(allMoves[i]);
        }

        // Header-only PGNs (Gamebase previews) parse successfully but contain no
        // movetext. If that happens, try upgrading to a full PGN with moves and
        // re-parse once.
        if (allMoves.isNotEmpty || hasAttemptedUpgrade) {
          break;
        }

        hasAttemptedUpgrade = true;
        final upgraded = await fetchRemotePgn(requireMoves: true);
        if (!mounted || thisGeneration != _parseGeneration) return;
        if (upgraded == null ||
            upgraded.trim().isEmpty ||
            upgraded == resolvedPgn) {
          break;
        }

        resolvedPgn = upgraded;
        game = game.copyWith(pgn: resolvedPgn);
      }

      // Update game model with metadata from PGN headers if available
      if (gameData.headers.isNotEmpty) {
        final whiteName = (gameData.headers['White'] ?? game.whitePlayer.name)
            .trim();
        final blackName = (gameData.headers['Black'] ?? game.blackPlayer.name)
            .trim();
        final whiteElo =
            int.tryParse(gameData.headers['WhiteElo']?.toString() ?? '') ??
            game.whitePlayer.rating;
        final blackElo =
            int.tryParse(gameData.headers['BlackElo']?.toString() ?? '') ??
            game.blackPlayer.rating;
        // A header tag outranks the stored player only when it carries a
        // value. ChessEver-direct events store the normalised title in
        // `games.players` but relay the feed's `[WhiteTitle "-"]` verbatim, so
        // taking the header as written turned the stored `GM` into `-` on
        // every re-parse while the live card path restored it on every clock
        // tick: the title flipped for the whole game.
        final whiteFed = _headerIdentityText(
          gameData.headers['WhiteFed'],
          fallback: game.whitePlayer.federation,
        );
        final blackFed = _headerIdentityText(
          gameData.headers['BlackFed'],
          fallback: game.blackPlayer.federation,
        );
        // Archive games (gamebase, TWIC, explorer, saved) show the title held
        // when the game was played: the tags decide, and the card's title is
        // only the fallback when the PGN carries no titles at all. Broadcasts
        // keep the stored player title for the relay placeholder reason above.
        final titlesAsPlayed = game.source != GameSource.supabase;
        final whiteTitle = titlesAsPlayed
                ? ChessTitleUtils.gameTimeTitle(
                  gameData.headers,
                  isWhite: true,
                  fallback: game.whitePlayer.title,
                )
                : _headerTitle(
                  gameData.headers['WhiteTitle'],
                  fallback: game.whitePlayer.title,
                );
        final blackTitle = titlesAsPlayed
                ? ChessTitleUtils.gameTimeTitle(
                  gameData.headers,
                  isWhite: false,
                  fallback: game.blackPlayer.title,
                )
                : _headerTitle(
                  gameData.headers['BlackTitle'],
                  fallback: game.blackPlayer.title,
                );
        final whiteFideId =
            int.tryParse(gameData.headers['WhiteFideId']?.toString() ?? '') ??
            game.whitePlayer.fideId;
        final blackFideId =
            int.tryParse(gameData.headers['BlackFideId']?.toString() ?? '') ??
            game.blackPlayer.fideId;

        game = game.copyWith(
          whitePlayer: game.whitePlayer.copyWith(
            name: whiteName,
            rating: whiteElo,
            federation: whiteFed,
            countryCode: whiteFed,
            title: whiteTitle,
            fideId: whiteFideId,
          ),
          blackPlayer: game.blackPlayer.copyWith(
            name: blackName,
            rating: blackElo,
            federation: blackFed,
            countryCode: blackFed,
            title: blackTitle,
            fideId: blackFideId,
          ),
          eco: gameData.headers['ECO'] ?? game.eco,
          openingName: gameData.headers['Opening'] ?? game.openingName,
          gameStatus:
              GameStatus.fromString(gameData.headers['Result']) !=
                      GameStatus.unknown
                  ? GameStatus.fromString(gameData.headers['Result'])
                  : game.gameStatus,
        );
      }

      var lastMoveIndex = allMoves.length - 1;
      // Trello #1005: PGN clock tags are missing the move-40 block of time
      // until the relay credits it, so correct the whole series up front. Any
      // move appended below comes from the game snapshot, which the model has
      // already corrected — keeping the list consistently adjusted.
      final moveTimes = applySecondaryBonusToMoveClocks(
            _parseMoveTimesFromPgn(resolvedPgn),
            game.secondaryTimePeriod,
          ).toList();

      final liveFen = game.fen?.trim();
      final liveUci = game.lastMove?.trim();
      if (liveFen != null &&
          liveFen.isNotEmpty &&
          liveUci != null &&
          liveUci.isNotEmpty) {
        final parsedFen = _normalizeFen(finalPos.fen);
        final targetFen = _normalizeFen(liveFen);
        if (parsedFen != targetFen) {
          try {
            final extraMove = Move.parse(liveUci);
            if (extraMove != null && finalPos.isLegal(extraMove)) {
              final sanResult = finalPos.makeSan(extraMove);
              final candidate = finalPos.play(extraMove);
              if (_normalizeFen(candidate.fen) == targetFen) {
                allMoves.add(extraMove);
                moveSans.add(sanResult.$2);

                final isWhiteMove = allMoves.length % 2 == 1;
                moveTimes.add(
                  _resolveMoveTimeFromGameSnapshot(
                    game,
                    isWhiteMove: isWhiteMove,
                  ),
                );

                lastMove = extraMove;
                finalPos = candidate;
                lastMoveIndex = allMoves.length - 1;
              }
            }
          } catch (_) {
            // Ignore live move patch failures and fall back to PGN state.
          }
        }
      }

      // Only update state if still mounted and not superseded by a newer parse
      if (!mounted || thisGeneration != _parseGeneration) return;

      // A focused live-board stream may briefly replay a header-only or stale
      // PGN while its clock/status fields are already fresh. Never let that
      // non-monotonic snapshot erase a populated board and notation. Keep the
      // new non-PGN row fields, but restore the last accepted PGN/mainline and
      // wait for a later equal-or-newer movetext snapshot.
      // Re-read at commit time: a newer update may have taken the incremental
      // fast path while this parse was awaiting its PGN upgrade lookup.
      final acceptedState = state.valueOrNull ?? currentState;
      final previousMoveCount = acceptedState?.allMoves.length ?? 0;
      final isRegressiveStreamPgn =
          pgnOverride != null &&
          !acceptShorter &&
          previousMoveCount > 0 &&
          allMoves.length < previousMoveCount;
      final wasTakenBack =
          acceptShorter && allMoves.length < previousMoveCount;
      if (isRegressiveStreamPgn) {
        final previousPgn = acceptedState?.pgnData;
        game = acceptedState?.game ?? game;
        if (previousPgn != null && previousPgn.isNotEmpty) {
          game = game.copyWith(pgn: previousPgn);
        }
        state = AsyncValue.data(
          acceptedState!.copyWith(game: game, isLoadingMoves: false),
        );
        _releaseLog(
          '⚠️ Ignoring regressive streamed PGN for ${game.gameId}: '
          '${allMoves.length} plies < $previousMoveCount accepted plies',
        );
        return;
      }

      // Check if there are new unseen moves
      final lastSeenMoveCount =
          ref.read(lastSeenMoveCountProvider)[game.gameId] ?? 0;
      final currentMoveCount = moveSans.length;
      final hasNewMoves = currentMoveCount > lastSeenMoveCount;
      final hadMovesPreviously =
          currentState?.analysisState.allMoves.isNotEmpty ?? false;
      final hasMovesNow = moveSans.isNotEmpty;

      // Use instance-level initial load flag instead of global lastSeenMoveCount
      final isFirstLoad = _isInitialLoad;
      // Raw navigator state: was the UI actually on the last move index?
      final baseWasViewingLastMove =
          currentState != null &&
          currentState.analysisState.allMoves.isNotEmpty &&
          currentState.analysisState.currentMoveIndex ==
              currentState.analysisState.allMoves.length - 1;
      final shouldForceLatestPosition =
          isFirstLoad || (!hadMovesPreviously && hasMovesNow);
      // For live games, use the explicit _isFollowingLive flag to avoid race
      // conditions where _syncAnalysisFromNavigator temporarily corrupts
      // analysisState.currentMoveIndex between updateWithLatestGame and goToTail.
      final isFollowing = game.gameStatus.isOngoing
          ? _isFollowingLive
          : baseWasViewingLastMove;
      // Downstream bookkeeping (e.g. lastSeenMoveCount) historically keyed off
      // "wasViewingLastMove". Use isFollowing so auto-follow advances the count.
      final wasViewingLastMove = isFollowing;
      final shouldMarkAsUnseen =
          hasNewMoves && !shouldForceLatestPosition && !isFollowing;

      // Determine which move index to display:
      // - If initialFen is provided: find the move that matches it
      // - On initial load of a finished game: start at beginning (-1)
      //   unless startAtLastMove is explicitly set
      // - On initial load of a live game: show latest move
      // - If user was viewing last move: jump to new last move
      // - If user was viewing an earlier move AND it's not initial load: stay at current position
      final isPreviewActive = currentState?.isPvPreviewActive == true;

      final int newMoveIndex;
      if (isPreviewActive) {
        newMoveIndex =
            currentState?.analysisState.currentMoveIndex ?? lastMoveIndex;
      } else if (isFirstLoad && initialMoveIndex != null) {
        newMoveIndex = initialMoveIndex!.clamp(-1, lastMoveIndex);
      } else if (isFirstLoad &&
          (initialFen != null || initialFenCandidates.isNotEmpty)) {
        newMoveIndex =
            initialFenMoveIndexForMainline(
              startingPosition: startingPos,
              moves: allMoves,
              candidates: [
                if (initialFen != null) initialFen!,
                ...initialFenCandidates,
              ],
            ) ??
            (game.gameStatus.isFinished && !startAtLastMove
                ? -1
                : lastMoveIndex);
      } else if (isFirstLoad &&
          game.gameStatus.isFinished &&
          !startAtLastMove) {
        // Finished game on first load: open at starting position
        newMoveIndex = -1;
      } else if (shouldForceLatestPosition) {
        newMoveIndex = lastMoveIndex;
      } else if (isFollowing) {
        newMoveIndex = lastMoveIndex;
      } else {
        final kept =
            currentState?.analysisState.currentMoveIndex ?? lastMoveIndex;
        newMoveIndex = wasTakenBack ? math.min(kept, lastMoveIndex) : kept;
      }

      // Calculate position for the move index we're displaying
      Position displayPosition = startingPos;
      Move? displayLastMove;
      if (newMoveIndex >= 0 && newMoveIndex < allMoves.length) {
        for (int i = 0; i <= newMoveIndex; i++) {
          displayLastMove = allMoves[i];
          displayPosition = displayPosition.play(allMoves[i]);
        }
      }

      // Create new state (either from scratch or copying existing state)
      // A write that only re-annotates the moves already on the board (our
      // report landing on a live game) leaves the position and its engine
      // read alone: clearing them put the eval bar and lines back to loading
      // on every report.
      final sameMoves =
          currentState != null &&
          listEquals(currentState.moveSans, moveSans) &&
          currentState.analysisState.currentMoveIndex == newMoveIndex;
      final newState = currentState != null
              ? currentState.copyWith(
                position: finalPos, // Always track the actual final position
                startingPosition: startingPos,
                lastMove: lastMove, // Always track the actual last move
                allMoves: allMoves,
                moveSans: moveSans,
                currentMoveIndex: newMoveIndex, // Respects viewing position
                pgnData: resolvedPgn,
                isLoadingMoves: false,
                // Reset evaluation to trigger new calculation, with a loading
                // indicator while evaluating.
                evaluation: sameMoves ? currentState.evaluation : null,
                isEvaluating: sameMoves ? currentState.isEvaluating : true,
                analysisState: currentState.analysisState.copyWith(
                  startingPosition: startingPos,
                  currentMoveIndex: newMoveIndex,
                  position: displayPosition,
                  lastMove: displayLastMove,
                  moveSans: moveSans,
                  allMoves:
                      allMoves, // Must include all moves for proper navigation
                ),
                moveTimes: moveTimes,
              hasUnseenMoves: isPreviewActive
                        ? currentState.hasUnseenMoves
                        : shouldMarkAsUnseen,
              )
              : ChessBoardStateNew(
                game: game,
                position: finalPos,
                startingPosition: startingPos,
                lastMove: lastMove,
                allMoves: allMoves,
                moveSans: moveSans,
                currentMoveIndex: newMoveIndex,
                pgnData: resolvedPgn,
                isLoadingMoves: false,
                evaluation: null,
                isEvaluating: true,
                isAnalysisMode: true,
                showEngineAnalysis: currentState?.showEngineAnalysis ?? true,
              showPrincipalVariations:
                  currentState?.showPrincipalVariations ?? true,
                analysisState: AnalysisBoardState(
                  startingPosition: startingPos,
                  currentMoveIndex: newMoveIndex,
                  position: displayPosition,
                  lastMove: displayLastMove,
                  moveSans: moveSans,
                  allMoves: allMoves,
                ),
                moveTimes: moveTimes,
              hasUnseenMoves: isPreviewActive
                        ? (currentState?.hasUnseenMoves ?? false)
                        : shouldMarkAsUnseen,
              );

      state = AsyncValue.data(newState);

      // Update last seen move count when we auto-sync to the latest move
      // A taken-back game counts from its new end, or the next move would not
      // be a new one.
      if (shouldForceLatestPosition ||
          wasTakenBack ||
          (wasViewingLastMove && hasNewMoves)) {
        _updateLastSeenMoveCount(currentMoveCount);
      }
      if (_isInitialLoad) {
        _isInitialLoad =
            false; // Mark initial load as complete after first parse
      }
      _pvPreviewSnapshot = null;

      if (_analysisGame == null) {
        await _initializeAnalysisBoard();
        if (!mounted || thisGeneration != _parseGeneration) return;
      } else if (_analysisNavigator != null) {
        final liveAnalysisGame = _createChessGameFromPgn(resolvedPgn);
        _analysisNavigator!.updateWithLatestGame(
          liveAnalysisGame,
          // Emit a single navigator state when auto-following the latest move.
          // The previous two-step update (updateWithLatestGame + goToTail)
          // briefly pushed the board back to the old pointer, which in turn
          // re-triggered evaluation and could leave the PV/eval UI in a
          // perpetual restart loop on live/latest positions.
          goToTail: isFollowing && (hasNewMoves || wasTakenBack),
          takenBack: wasTakenBack,
        );

        unawaited(_persistAnalysisState());
      }

      // Only trigger evaluation if this is the currently visible game
      // This prevents resource-intensive analysis from running for off-screen games in PageView
      final currentVisiblePage = ref.read(currentlyVisiblePageIndexProvider);
      if (index == currentVisiblePage) {
        // Force immediate evaluation on live game new moves — bypasses the
        // 120ms debounce so the engine starts searching the new position ASAP.
        _updateEvaluation(force: hasNewMoves || wasTakenBack);
      } else {
        _releaseLog(
          '🚫 PARSE: Skipping evaluation for non-visible game (page $index, visible: $currentVisiblePage)',
        );
      }
      _liveFeed?.loaded();
    } catch (e, st) {
      if (mounted) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  List<String> _parseMoveTimesFromPgn(String pgn) {
    final List<String> times = [];

    try {
      final game = PgnGame.parsePgn(pgn);

      // Iterate through the mainline moves
      for (final nodeData in game.moves.mainline()) {
        String? timeString;

        // Check if this move has comments
        if (nodeData.comments != null) {
          // Extract time if it exists in any comment
          for (String comment in nodeData.comments!) {
            timeString = extractPgnClockStringFromComment(comment);
            if (timeString != null) {
              break; // Found time, no need to check other comments for this move
            }
          }
        }

        // Add formatted time or default if no time found
        if (timeString != null) {
          times.add(formatPgnClockForDisplay(timeString));
        } else {
          times.add('-:--:--'); // Default for moves without time
        }
      }
    } catch (e) {
      _releaseLog('Error parsing PGN: $e');
      // Fallback to regex method if dartchess parsing fails
      return _parseMoveTimesFromPgnFallback(pgn);
    }

    return times;
  }

  // Fallback method using the original regex approach
  List<String> _parseMoveTimesFromPgnFallback(String pgn) {
    return extractPgnClockStringsFromText(
      pgn,
    ).map(formatPgnClockForDisplay).toList();
  }

  String _resolveMoveTimeFromGameSnapshot(
    GamesTourModel game, {
    required bool isWhiteMove,
  }) {
    final clockSeconds = isWhiteMove
        ? game.whiteClockSeconds
        : game.blackClockSeconds;
    if (clockSeconds != null) {
      return formatClockDisplayFromSeconds(clockSeconds);
    }

    final clockCentiseconds = isWhiteMove
        ? game.whiteClockCentiseconds
        : game.blackClockCentiseconds;
    if (clockCentiseconds > 0) {
      return formatClockDisplayFromSeconds((clockCentiseconds / 100).floor());
    }

    final fallbackDisplay = isWhiteMove
        ? game.whiteTimeDisplay
        : game.blackTimeDisplay;
    return hasUsableClockDisplay(fallbackDisplay) ? fallbackDisplay : '';
  }

  /// Mark all moves as seen (clear the unseen indicator)
  void markMovesAsSeen() {
    final currentState = state.value;
    if (currentState == null) return;

    // Update the state to clear the unseen flag
    state = AsyncValue.data(currentState.copyWith(hasUnseenMoves: false));

    // Update the global provider with the current move count
    _updateLastSeenMoveCount(currentState.moveSans.length);
  }

  Future<void> goToMove(int moveIndex) async {
    // Analysis mode is always active, use analysis navigation
    await analysisModeGoToMove(moveIndex);
  }

  Future<void> analysisModeGoToMove(int moveIndex) async {
    var currentState = state.value;
    if (currentState == null) return;

    final clearedState = _clearVariantSelection(currentState);
    if (!identical(clearedState, currentState)) {
      state = AsyncValue.data(clearedState);
      currentState = clearedState;
    }

    if (_analysisGame != null) {
      if (moveIndex < 0) {
        _analysisNavigator?.goToMovePointerUnchecked(const []);
      } else {
        _analysisNavigator?.goToMovePointerUnchecked([moveIndex]);
      }

      // Sync state after navigation
      final updatedState = ref.read(chessGameNavigatorProvider(_analysisGame!));
      _syncAnalysisFromNavigator(updatedState);

      return;
    }

    if (_isProcessingMove) return;
    _isProcessingMove = true;
    try {
      if (currentState.isLoadingMoves) {
        return;
      }

      if (moveIndex < -1 ||
          moveIndex >= currentState.analysisState.allMoves.length) {
        return;
      }
      _cancelEvaluation = true;
      await StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId);
      _clearActiveEvalState();
      Position newPosition = currentState.analysisState.startingPosition!;
      Move? newLastMove;

      for (int i = 0; i <= moveIndex; i++) {
        newLastMove = currentState.analysisState.allMoves[i];
        newPosition = newPosition.play(currentState.analysisState.allMoves[i]);
      }

      // Check if navigating to the last move to clear unseen indicator
      final isNavigatingToLastMove =
          moveIndex == currentState.analysisState.allMoves.length - 1;

      state = AsyncValue.data(
        currentState.copyWith(
          analysisState: currentState.analysisState.copyWith(
            position: newPosition,
            lastMove: newLastMove,
            currentMoveIndex: moveIndex,
            suggestionLines: const [],
          ),
          evaluation: null, // Reset evaluation for new position
          mate: null,
          isEvaluating: true, // Show loading indicator while evaluating
          principalVariations: const [],
          principalVariationsBaseFen: null,
          selectedVariantIndex: null,
          variantMovePointer: const [],
          variantBaseFen: null,
          variantBaseMovePointer: null,
          variantBaseLastMove: null,
          variantBaseMoveIndex: null,
          shapes: const ISet.empty(),
          // Clear unseen indicator if navigating to the last move
          hasUnseenMoves: isNavigatingToLastMove
              ? false
              : currentState.hasUnseenMoves,
        ),
      );

      // Update last seen move count if navigating to the last move
      if (isNavigatingToLastMove && currentState.hasUnseenMoves) {
        _updateLastSeenMoveCount(currentState.moveSans.length);
      }

      _cancelEvaluation = false;
      _updateEvaluation(force: true);
    } finally {
      _isProcessingMove = false;
    }
  }

  Future<void> normalModeGoToMove(int moveIndex) async {
    if (_isProcessingMove) return;
    _isProcessingMove = true;

    final currentState = state.value;
    try {
      if (currentState == null || currentState.isLoadingMoves) {
        return;
      }
      if (moveIndex < -1 || moveIndex >= currentState.allMoves.length) {
        return;
      }

      _cancelEvaluation = true;
      await StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId);
      _clearActiveEvalState();

      Position newPosition = currentState.startingPosition!;
      Move? newLastMove;

      for (int i = 0; i <= moveIndex; i++) {
        newLastMove = currentState.allMoves[i];
        newPosition = newPosition.play(currentState.allMoves[i]);
      }

      state = AsyncValue.data(
        currentState.copyWith(
          position: newPosition,
          lastMove: newLastMove,
          currentMoveIndex: moveIndex,
          evaluation: null, // Reset evaluation for new position
          mate: null,
          isEvaluating: true, // Show loading indicator while evaluating
          analysisState: currentState.analysisState.copyWith(
            suggestionLines: const [],
          ),
          principalVariations: const [],
          principalVariationsBaseFen: null,
          selectedVariantIndex: null,
          variantMovePointer: const [],
          variantBaseFen: null,
          variantBaseMovePointer: null,
          variantBaseLastMove: null,
          variantBaseMoveIndex: null,
          shapes: const ISet.empty(),
        ),
      );

      _cancelEvaluation = false;
      _updateEvaluation(force: true);
    } finally {
      _isProcessingMove = false;
    }
  }

  void evaluateCurrentPosition() {
    _updateEvaluation();
  }

  /// Tracks whether the review sheet is open. Never cancels board Stockfish —
  /// report generation must not own or interrupt the eval bar / engine lines.
  /// Hiding the sheet forces a board eval refresh so MultiPV is not left stale.
  Future<void> setGameReviewVisible(bool visible) async {
    if (_gameReviewVisible == visible) return;
    _gameReviewVisible = visible;
    if (!visible) {
      _updateEvaluation(force: true);
    }
  }

  void goToMovePointer(ChessMovePointer pointer) {
    _exitPvPreviewIfActive();
    if (_analysisGame == null) return;
    _releaseLog('🎯 GO TO MOVE POINTER: Navigating to pointer=$pointer');
    final currentState = state.value;
    if (currentState != null) {
      _releaseLog(
        '🎯 GO TO MOVE POINTER: Current board pointer=${currentState.analysisState.movePointer}',
      );
      final cleared = _clearVariantSelection(currentState);
      if (!identical(cleared, currentState)) {
        state = AsyncValue.data(cleared);
      }
    }
    _analysisNavigator?.goToMovePointerUnchecked(pointer);

    // Manually sync state after navigation to ensure board updates immediately.
    // The ref.listen callback may not fire synchronously.
    final updatedState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    final stateAfterListener = state.value;
    if (stateAfterListener != null &&
        listEquals(
          stateAfterListener.analysisState.movePointer,
          updatedState.movePointer,
        ) &&
        _normalizeFen(stateAfterListener.analysisState.position.fen) ==
            _normalizeFen(updatedState.currentFen)) {
      return;
    }
    _syncAnalysisFromNavigator(updatedState);
  }

  ChessGameNavigatorState? navigatorStateSnapshot() {
    if (_analysisGame == null) return null;
    final snapshot = ref.read(chessGameNavigatorProvider(_analysisGame!));
    return ChessGameNavigatorState(
      game: snapshot.game,
      movePointer: List<Number>.of(snapshot.movePointer),
    );
  }

  Future<void> restoreNavigatorState(ChessGameNavigatorState snapshot) async {
    if (_analysisNavigator == null) return;
    _analysisNavigator!.replaceState(snapshot);
    await _persistAnalysisState();
  }

  Future<void> deleteVariationAtPointer(ChessMovePointer pointer) async {
    _exitPvPreviewIfActive();
    if (_analysisNavigator == null) return;
    final currentState = state.value;
    if (currentState == null) return;
    final cleared = _clearVariantSelection(currentState);
    if (!identical(cleared, currentState)) {
      state = AsyncValue.data(cleared);
    }
    _analysisNavigator!.deleteVariationAtPointer(pointer);
    HapticFeedback.heavyImpact();
    _syncAnalysisFromNavigator(_analysisNavigator!.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
  }

  Future<void> promoteVariationAtPointer(ChessMovePointer pointer) async {
    _exitPvPreviewIfActive();
    if (_analysisNavigator == null) return;
    final currentState = state.value;
    if (currentState == null) return;
    final cleared = _clearVariantSelection(currentState);
    if (!identical(cleared, currentState)) {
      state = AsyncValue.data(cleared);
    }
    _analysisNavigator!.promoteVariationToMainline(pointer);
    HapticFeedback.heavyImpact();
    _syncAnalysisFromNavigator(_analysisNavigator!.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
  }

  Future<void> insertNullMoveAfterCurrent() async {
    if (_isEditingBlockedByPreview(reason: 'insert null move')) {
      return;
    }
    _exitPvPreviewIfActive();
    if (_analysisNavigator == null) return;
    _analysisNavigator!.insertNullMoveAtPointer();
    HapticFeedback.mediumImpact();
    _syncAnalysisFromNavigator(_analysisNavigator!.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
  }

  /// Edit only the tree that supplied the menu. A live update or another edit
  /// can invalidate a pointer while the submenu is open.
  Future<Future<void> Function()?> deleteNotationMoves(
    NotationDeleteScope scope,
    ChessGameNavigatorState target,
  ) async {
    final navigator = _analysisNavigator;
    if (navigator == null || !identical(navigator.state.game, target.game)) {
      return null;
    }
    _exitPvPreviewIfActive();
    final current = state.valueOrNull;
    final before = navigator.state;
    if (current == null ||
        !identical(before.game, target.game) ||
        !scope.isAvailable(target)) {
      return null;
    }

    final pointer = target.movePointer;
    final prefix = pointer.sublist(0, pointer.length - 1);
    final variationParent = prefix.isEmpty
        ? prefix
        : prefix.sublist(0, prefix.length - 1);
    final first = pointer.last;
    String? rebase(String id) {
      final path = NotationPointer.decode(id);
      bool startsWith(ChessMovePointer parent) =>
          path.length >= parent.length &&
          listEquals(path.sublist(0, parent.length), parent);
      switch (scope) {
        case NotationDeleteScope.variation:
          if (!startsWith(variationParent) || path.length < prefix.length) {
            return id;
          }
          final sibling = path[variationParent.length];
          if (sibling == prefix.last) return null;
          if (sibling < prefix.last) return id;
          return NotationPointer.encode([
            ...variationParent,
            sibling - 1,
            ...path.skip(prefix.length),
          ]);
        case NotationDeleteScope.remaining:
          return startsWith(prefix) &&
                  path.length > prefix.length &&
                  path[prefix.length] > first
              ? null
              : id;
        case NotationDeleteScope.previous:
          if (!startsWith(prefix) ||
              path.length <= prefix.length ||
              path[prefix.length] < first) {
            return null;
          }
          return NotationPointer.encode([
            path[prefix.length] - first,
            ...path.skip(prefix.length + 1),
          ]);
      }
    }

    Map<String, T> rebaseMap<T>(Map<String, T> entries) => {
      for (final entry in entries.entries)
        if (rebase(entry.key) case final key?) key: entry.value,
    };

    final comments = rebaseMap(current.variationComments);
    final nags = rebaseMap(current.moveNags);
    state = AsyncValue.data(
      _clearVariantSelection(
        current,
      ).copyWith(variationComments: comments, moveNags: nags),
    );
    switch (scope) {
      case NotationDeleteScope.variation:
        navigator.deleteVariationAtPointer([...prefix, 0]);
        navigator.goToMovePointerUnchecked(variationParent);
      case NotationDeleteScope.remaining:
        navigator.deleteContinuationAfterPointer(pointer);
      case NotationDeleteScope.previous:
        navigator.deletePreviousMovesAtPointer(pointer);
    }
    final after = navigator.state.game;
    if (after.hasLocalNotationCut && !before.game.hasLocalNotationCut) {
      _notationCutSourceUpdate = null;
      // Invalidate an in-flight feed parse started before we detached.
      _parseGeneration++;
    }
    _syncAnalysisFromNavigator(navigator.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
    return () async {
      if (!mounted) return;
      final active = state.valueOrNull;
      if (active == null ||
          !identical(_analysisNavigator, navigator) ||
          !identical(navigator.state.game, after) ||
          !mapEquals(active.variationComments, comments) ||
          !mapEquals(active.moveNags, nags)) {
        return;
      }
      state = AsyncValue.data(
        _clearVariantSelection(active).copyWith(
        variationComments: current.variationComments,
        moveNags: current.moveNags,
        ),
      );
      navigator.replaceState(before);
      _syncAnalysisFromNavigator(navigator.state);
      final sourceUpdate = _notationCutSourceUpdate;
      if (sourceUpdate != null && !before.game.hasLocalNotationCut) {
        _notationCutSourceUpdate = null;
        _handleGameStreamUpdate(sourceUpdate.data, source: sourceUpdate.source);
      }
      _updateEvaluation(force: true);
      await _persistAnalysisState();
    };
  }

  Future<void> insertNullMoveAfterPointer(ChessMovePointer pointer) async {
    _exitPvPreviewIfActive();
    if (_analysisNavigator == null) return;
    final currentState = state.value;
    if (currentState == null) return;
    final cleared = _clearVariantSelection(currentState);
    if (!identical(cleared, currentState)) {
      state = AsyncValue.data(cleared);
    }
    _analysisNavigator!.insertNullMoveAtPointer(pointer);
    HapticFeedback.mediumImpact();
    _syncAnalysisFromNavigator(_analysisNavigator!.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
  }

  Future<void> promoteBranchToMainVariant(ChessMovePointer pointer) async {
    _releaseLog('🎯 PROMOTE BRANCH: Promoting variant at pointer $pointer');
    await promoteVariationAtPointer(pointer);
  }

  /// Removes all PGN analysis, including imported annotations and metadata on
  /// moves, and persists the bare mainline. Live engine settings are unchanged.
  ///
  /// The tree is stripped in place rather than rebuilt from a PGN string.
  /// `pgnData` is overwritten by preview promotion and a saved analysis exports
  /// its own variations back into `game.pgn`, so re-parsing either one can hand
  /// back the very work this action exists to delete — and on a live game it
  /// would rewind the board to a stale PGN.
  Future<void> clearUserAnalysis() async {
    // Destructive tree edits exit an open preview rather than refusing to run
    // (see [deleteVariationAtPointer]); blocking here would make Clear a no-op
    // whenever the PV preview happens to be open.
    _exitPvPreviewIfActive();
    if (_analysisNavigator == null) return;
    final currentState = state.value;
    if (currentState == null) return;

    ref.read(analysisViewSessionProvider(game.gameId).notifier).clear();

    var next = _clearVariantSelection(currentState);
    if (next.variationComments.isNotEmpty || next.moveNags.isNotEmpty) {
      next = next.copyWith(
        variationComments: const <String, String>{},
        moveNags: const <String, List<int>>{},
      );
    }
    if (!identical(next, currentState)) {
      state = AsyncValue.data(next);
    }

    final navigatorState = _analysisNavigator!.state;
    final strippedGame = navigatorState.game.withoutAnalysis(
      variationComments: currentState.variationComments,
      moveNags: currentState.moveNags,
    );
    final strippedMainline = strippedGame.mainline;
    // Keep the reader where they were standing. A pointer's first entry is
    // always a mainline index, so clamping to it survives deleting the branch
    // the pointer was pointing into.
    final pointer = navigatorState.movePointer;
    final restoredPointer = pointer.isEmpty || strippedMainline.isEmpty
            ? const <Number>[]
            : <Number>[pointer.first.clamp(0, strippedMainline.length - 1)];

    _analysisNavigator!.replaceState(
      ChessGameNavigatorState(game: strippedGame, movePointer: restoredPointer),
    );

    HapticFeedback.heavyImpact();
    _syncAnalysisFromNavigator(_analysisNavigator!.state);
    final synced = state.value;
    if (synced != null) {
      state = AsyncValue.data(
        synced.copyWith(pgnData: exportGameToPgn(strippedGame)),
      );
    }
    _updateEvaluation(force: true);
    await _persistAnalysisState();
    await setGameReviewVisible(false);
  }

  /// Restores the saved annotations without rewinding a live game's mainline.
  Future<void> restoreAnalysis() async {
    _exitPvPreviewIfActive();
    final navigator = _analysisNavigator;
    final current = state.valueOrNull;
    if (navigator == null || current == null) return;
    final clearedGame = navigator.state.game;
    final backup = clearedGame.analysisBackup;
    final original = backup?.game ?? _createChessGameFromPgn(game.pgn ?? '');
    final restored = ChessGameNavigator(original);
    // Keep new mainline moves received since Clear. The merge retains the
    // original annotations for matching moves and appends the new moves.
    if (clearedGame.mainline.length >= original.mainline.length &&
        original.mainline.asMap().entries.every(
          (entry) => clearedGame.mainline[entry.key].uci == entry.value.uci,
        )) {
      restored.updateWithLatestGame(clearedGame);
    }
    final restoredGame = restored.state.game.copyWith(
      analysisCleared: false,
      analysisBackup: null,
      overrideAnalysisBackup: true,
    );
    restored.dispose();
    final pointer = navigator.state.movePointer;
    final mainlinePointer = pointer.isEmpty || restoredGame.mainline.isEmpty
            ? const <int>[]
            : <int>[pointer.first.clamp(0, restoredGame.mainline.length - 1)];
    state = AsyncValue.data(
      _clearVariantSelection(current).copyWith(
        variationComments: {
          ...?backup?.variationComments,
          ...current.variationComments,
        },
        moveNags: {...?backup?.moveNags, ...current.moveNags},
        pgnData: exportGameToPgn(restoredGame),
      ),
    );
    ref.read(analysisViewSessionProvider(game.gameId).notifier).restore();
    navigator.replaceState(
      ChessGameNavigatorState(game: restoredGame, movePointer: mainlinePointer),
    );
    _syncAnalysisFromNavigator(navigator.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
  }

  void playPrincipalVariationMove(AnalysisLine line) {
    final wasPreviewActive = state.value?.isPvPreviewActive == true;
    if (wasPreviewActive) {
      _exitPvPreviewIfActive();
    }
    if (_isEditingBlockedByPreview(reason: 'play PV move')) {
      return;
    }
    final currentState = state.value;
    if (currentState == null) return;

    final index = currentState.principalVariations.indexOf(line);
    if (index == -1) return;

    _releaseLog(
      '🎯 PLAY PV MOVE: index=$index, currentSelected=${currentState.selectedVariantIndex}',
    );

    // If already on this variant, just play forward
    if (currentState.selectedVariantIndex == index) {
      _releaseLog('🎯 PLAY PV MOVE: Already selected, playing forward');
      playVariantMoveForward();
      return;
    }

    // Select variant first (this will update the arrows)
    _releaseLog('🎯 PLAY PV MOVE: Selecting new variant');
    selectVariant(index);

    // Then play the first move forward
    Future.microtask(() {
      if (mounted && state.value?.selectedVariantIndex == index) {
        playVariantMoveForward();
      }
    });
  }

  /// Inserts all PV moves into the game history.
  /// If at the end of the current line, appends moves to mainline/variation.
  /// If NOT at the end, creates a new variation with parentheses.
  void insertPvMoves(AnalysisLine line) {
    if (_isEditingBlockedByPreview(reason: 'insert PV moves')) {
      return;
    }
    _exitPvPreviewIfActive();
    final currentState = state.value;
    if (currentState == null || line.moves.isEmpty) return;

    final navigator = _analysisNavigator;
    if (navigator == null) {
      _releaseLog('🎯 INSERT PV MOVES: No navigator available');
      return;
    }

    _releaseLog(
      '🎯 INSERT PV MOVES: Inserting ${line.moves.length} moves (${line.sanMoves.join(" ")})',
    );

    // Use the navigator's new method to append PV moves
    navigator.appendMovesFromPv(moves: line.moves, sanMoves: line.sanMoves);

    // Sync state with navigator after insertion
    Future.microtask(() {
      if (mounted) {
        _syncAnalysisFromNavigator(navigator.state);
        _updateEvaluation();
      }
    });
  }

  Future<void> insertNullMoveAfterPvMove(
    AnalysisLine line,
    int moveIndex,
  ) async {
    if (_isEditingBlockedByPreview(reason: 'insert null move after PV move')) {
      return;
    }
    _exitPvPreviewIfActive();
    final currentState = state.value;
    if (currentState == null || line.moves.isEmpty) return;

    final navigator = _analysisNavigator;
    if (navigator == null) {
      _releaseLog('🎯 INSERT PV NULL MOVE: No navigator available');
      return;
    }

    final lastMoveIndex = moveIndex.clamp(0, line.moves.length - 1);
    final pvPrefix = line.copyWith(
      moves: line.moves.take(lastMoveIndex + 1).toList(growable: false),
      sanMoves: line.sanMoves.take(lastMoveIndex + 1).toList(growable: false),
    );

    if (pvPrefix.moves.isEmpty || pvPrefix.sanMoves.isEmpty) return;

    _releaseLog(
      '🎯 INSERT PV NULL MOVE: Inserting ${pvPrefix.moves.length} PV moves, then null move',
    );

    navigator.appendMovesFromPv(
      moves: pvPrefix.moves,
      sanMoves: pvPrefix.sanMoves,
    );
    navigator.insertNullMoveAtPointer();
    HapticFeedback.mediumImpact();
    _syncAnalysisFromNavigator(navigator.state);
    _updateEvaluation(force: true);
    await _persistAnalysisState();
  }

  void updateVariationComment({
    required String variationId,
    required String comment,
  }) {
    final currentState = state.value;
    if (currentState == null) {
      return;
    }
    final trimmed = comment.trim();
    final limited = trimmed.length > kVariationCommentMaxChars
            ? trimmed.substring(0, kVariationCommentMaxChars)
            : trimmed;
    final nextComments = Map<String, String>.from(
      currentState.variationComments,
    );

    final existing = nextComments[variationId];
    if (limited.isEmpty) {
      if (existing == null) {
        return;
      }
      nextComments.remove(variationId);
    } else {
      if (existing == limited) {
        return;
      }
      nextComments[variationId] = limited;
    }

    state = AsyncValue.data(
      currentState.copyWith(variationComments: nextComments),
    );
    _scheduleAutoSave();
  }

  /// Toggle a single user-applied NAG on a move pointer.
  ///
  /// Within each [NagCategory] (quality / evaluation / observation) only one
  /// glyph can be active at a time — tapping a different one in the same
  /// category replaces the previous selection. Tapping the same glyph again
  /// removes it. This matches how lichess study handles glyphs.
  void toggleMoveNag({required String pointerId, required int nag}) {
    final currentState = state.value;
    if (currentState == null) return;
    final tappedDisplay = getNagDisplay(nag);
    if (tappedDisplay == null) return;

    final nextMap = Map<String, List<int>>.from(currentState.moveNags);
    final existing = List<int>.from(nextMap[pointerId] ?? const <int>[]);

    if (existing.contains(nag)) {
      existing.remove(nag);
    } else {
      // Drop any other NAG in the same category (one slot per category).
      existing.removeWhere((other) {
        final d = getNagDisplay(other);
        return d != null && d.category == tappedDisplay.category;
      });
      existing.add(nag);
    }

    if (existing.isEmpty) {
      nextMap.remove(pointerId);
    } else {
      nextMap[pointerId] = existing;
    }

    state = AsyncValue.data(currentState.copyWith(moveNags: nextMap));
    _scheduleAutoSave();
  }

  /// Clear all user NAGs from a single move pointer.
  void clearMoveNags(String pointerId) {
    final currentState = state.value;
    if (currentState == null) return;
    if (!currentState.moveNags.containsKey(pointerId)) return;
    final nextMap = Map<String, List<int>>.from(currentState.moveNags)
      ..remove(pointerId);
    state = AsyncValue.data(currentState.copyWith(moveNags: nextMap));
    _scheduleAutoSave();
  }

  /// Replace the full moveNags map (used when restoring a saved analysis).
  void setMoveNags(Map<String, List<int>> moveNags) {
    final currentState = state.value;
    if (currentState == null) return;
    state = AsyncValue.data(currentState.copyWith(moveNags: moveNags));
  }

  void previewPrincipalVariationMoveAt(
    AnalysisLine line,
    int variantIndex,
    int targetMoveIndex,
  ) {
    final currentState = state.value;
    if (currentState == null) return;
    if (line.moves.isEmpty) return;

    final currentAnalysis = currentState.analysisState;
    final previewFenBase = currentAnalysis.position.fen
        .split(' ')
        .take(3)
        .join(' ');
    final pvBaseFen = currentState.principalVariationsBaseFen;
    if (pvBaseFen != null) {
      final pvFenBase = pvBaseFen.split(' ').take(3).join(' ');
      if (pvFenBase != previewFenBase) {
        _releaseLog(
          '🎯 PV PREVIEW: PV lines are stale for current position, forcing re-evaluation',
        );
        _updateEvaluation(force: true);
        return;
      }
    }

    final cappedIndex = targetMoveIndex.clamp(0, line.moves.length - 1);
    final isNestedPreview =
        currentState.isPvPreviewActive &&
        currentState.lockedPvMergedMoves != null &&
        currentState.lockedPvMergedMoveObjects != null &&
        currentState.lockedPvMergedPositions != null &&
        currentState.lockedPvMergedPositions!.isNotEmpty;

    // If already in preview mode, use current preview state as base for nested preview
    // Otherwise, save current state as snapshot for first preview
    final ChessBoardStateNew baseState;
    if (isNestedPreview) {
      // Nested preview: use current preview position as base
      baseState = currentState;
      _releaseLog(
        '🎯 PV PREVIEW: Creating nested preview from current preview state',
      );
    } else {
      // First preview: save original state to restore later
      _pvPreviewSnapshot ??= currentState.copyWith();
      baseState = _pvPreviewSnapshot ?? currentState;
      _releaseLog(
        '🎯 PV PREVIEW: Creating first preview, saving original state',
      );
    }
    final baseAnalysis = baseState.analysisState;

    var previewPosition = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(baseAnalysis.position.fen),
    );
    Move? lastMove;

    for (int i = 0; i <= cappedIndex; i++) {
      final move = line.moves[i];
      if (!previewPosition.isLegal(move)) {
        _releaseLog('🎯 PV PREVIEW: illegal move ${move.uci} at index $i');
        return;
      }
      previewPosition = previewPosition.play(move);
      lastMove = move;
    }

    final previewAnalysis = baseAnalysis.copyWith(
      position: previewPosition,
      lastMove: lastMove,
      validMoves: makeLegalMoves(previewPosition),
    );

    // Create locked PV line: merge PGN history with PV moves
    // When in nested preview, use the preview card's merged history as base
    final List<String> pgnHistory;
    final List<Move?> baseMoveObjects;
    List<Position> basePositions = const <Position>[];
    if (isNestedPreview) {
      // Keep only the locked-line prefix that reaches the position currently
      // displayed. The tail contains future moves and may have the wrong side
      // to move for a newly selected PV.
      final lockedSans = currentState.lockedPvMergedMoves!;
      final lockedMoves = currentState.lockedPvMergedMoveObjects!;
      final lockedPositions = currentState.lockedPvMergedPositions!;
      final availableMoveCount = math.min(
        math.min(lockedSans.length, lockedMoves.length),
        lockedPositions.length - 1,
      );
      final currentPreviewMoveCount = math.min(
        availableMoveCount,
        math.max(
          0,
          (currentState.lockedPvBaseMoveCount ?? 0) +
              (currentState.lockedPvNavigationIndex ?? -1) +
              1,
        ),
      );
      pgnHistory = lockedSans
          .take(currentPreviewMoveCount)
          .toList(growable: false);
      baseMoveObjects = lockedMoves
          .take(currentPreviewMoveCount)
          .toList(growable: false);
      basePositions = lockedPositions
          .take(currentPreviewMoveCount + 1)
          .toList(growable: false);
      _releaseLog(
        '🎯 PV PREVIEW: Using preview card history as base (${pgnHistory.length} moves)',
      );
    } else {
      // Prefer navigator history to ensure we capture the exact line (including parent variations)
      final navigatorState = _analysisNavigator?.state;
      final ChessGame? sourceGame =
          navigatorState?.game ?? baseState.analysisState.game;
      final ChessMovePointer effectivePointer =
          navigatorState != null && navigatorState.movePointer.isNotEmpty
              ? navigatorState.movePointer
              : baseState.analysisState.movePointer;

      final historySnapshot = sourceGame == null
              ? null
              : _collectBranchHistory(sourceGame, effectivePointer);

      if (historySnapshot != null) {
        pgnHistory = List<String>.of(historySnapshot.sanMoves);
        baseMoveObjects = List<Move?>.of(historySnapshot.moveObjects);
        basePositions = List<Position>.of(historySnapshot.positions);
      } else {
        // Fallback: use analysis state's linear history
        final currentMoveIndex = baseAnalysis.currentMoveIndex;
        final allSans = currentState.analysisState.moveSans;
        final allMoves = currentState.analysisState.allMoves;
        final endIndex = currentMoveIndex + 1;
        pgnHistory = endIndex > 0 && endIndex <= allSans.length
                ? allSans.sublist(0, endIndex)
                : <String>[];
        final movesSlice = endIndex > 0 && endIndex <= allMoves.length
                ? allMoves.sublist(0, endIndex)
                : <Move>[];
        baseMoveObjects = List<Move?>.of(movesSlice);

        Position startingPos;
        if (baseAnalysis.startingPosition != null) {
          startingPos = baseAnalysis.startingPosition!;
        } else if (baseState.startingPosition != null) {
          startingPos = baseState.startingPosition!;
        } else if (baseState.position != null) {
          startingPos = baseState.position!;
        } else {
          startingPos = baseAnalysis.position;
        }
        basePositions = <Position>[startingPos];
        var cursor = startingPos;
        for (final move in baseMoveObjects) {
          if (move == null) {
            continue;
          }
          cursor = cursor.play(move);
          basePositions.add(cursor);
        }
      }
      final loggedPositions = basePositions;
      _releaseLog(
        '🎯 PV PREVIEW: Using history snapshot (${pgnHistory.length} moves, ${baseMoveObjects.length} objects, ${loggedPositions.length} positions)',
      );
    }
    final pvMoves = line.moves;
    final mergedMoves = [...pgnHistory, ...line.sanMoves];
    final combinedMoveObjects = [...baseMoveObjects, ...pvMoves];

    // Build merged position history (start + every move).
    List<Position> basePositionHistory;
    if (basePositions.isNotEmpty) {
      basePositionHistory = List<Position>.of(basePositions);
    } else {
      Position startingPos;
      if (baseAnalysis.startingPosition != null) {
        startingPos = baseAnalysis.startingPosition!;
      } else if (baseState.startingPosition != null) {
        startingPos = baseState.startingPosition!;
      } else if (baseState.position != null) {
        startingPos = baseState.position!;
      } else {
        startingPos = baseAnalysis.position;
      }
      basePositionHistory = <Position>[startingPos];
      var cursor = startingPos;
      for (final move in baseMoveObjects) {
        if (move == null) {
          continue;
        }
        cursor = cursor.play(move);
        basePositionHistory.add(cursor);
      }
    }

    var positionCursor = basePositionHistory.isNotEmpty
            ? basePositionHistory.last
            : baseAnalysis.position;
    final newPositions = <Position>[];
    for (var i = 0; i < pvMoves.length; i++) {
      final move = pvMoves[i];
      if (!positionCursor.isLegal(move)) {
        _releaseLog(
          '🎯 PV PREVIEW: illegal cached move ${move.uci} at index $i',
        );
        return;
      }
      positionCursor = positionCursor.play(move);
      newPositions.add(positionCursor);
    }
    final mergedPositions = [...basePositionHistory, ...newPositions];
    _releaseLog(
      '🎯 PV PREVIEW: Built base positions (${basePositionHistory.length}) + PV moves (${newPositions.length}) = ${mergedPositions.length}',
    );

    final baseMoveCount = baseMoveObjects.length;
    final navigationIndex = cappedIndex;

    _releaseLog(
      '🎯 PV PREVIEW: Locking PV line (PGN history: ${pgnHistory.length}, PV moves: ${line.sanMoves.length}, merged: ${mergedMoves.length})',
    );

    // Stop evaluation for the prior position, then fetch a fresh full MultiPV
    // set for the displayed preview position. The generation guard prevents an
    // older cancellation from restarting work after a newer tap.
    _cancelEvaluation = true;
    final cancellation = StockfishSingleton().cancelEvaluationsForOwner(
      _stockfishOwnerId,
    );
    final previewEvaluationGeneration = ++_pvPreviewEvaluationGeneration;
    _clearActiveEvalState();

    state = AsyncValue.data(
      currentState.copyWith(
        analysisState: previewAnalysis,
        isPvPreviewActive: true,
        pvPreviewVariantIndex: variantIndex,
        pvPreviewMoveIndex: cappedIndex,
        lockedPvLine: line,
        lockedPvMergedMoves: mergedMoves,
        lockedPvMergedMoveObjects: combinedMoveObjects,
        lockedPvMergedPositions: mergedPositions,
        lockedPvBaseMoveCount: baseMoveCount,
        lockedPvNavigationIndex: navigationIndex,
        isEvaluating: false,
        shapes: const ISet.empty(),
      ),
    );

    _navigateToLockedPvIndex(navigationIndex, force: true);
    unawaited(
      _refreshPreviewPvsAfterCancellation(
        cancellation: cancellation,
        generation: previewEvaluationGeneration,
        previewFen: previewPosition.fen,
      ),
    );
  }

  Future<void> _refreshPreviewPvsAfterCancellation({
    required Future<void> cancellation,
    required int generation,
    required String previewFen,
  }) async {
    try {
      await cancellation;
    } catch (error) {
      _releaseLog('🎯 PV PREVIEW: cancellation failed: $error');
    }

    if (!mounted || generation != _pvPreviewEvaluationGeneration) return;
    final currentState = state.value;
    if (currentState == null ||
        !currentState.isPvPreviewActive ||
        _normalizeFen(currentState.analysisState.position.fen) !=
            _normalizeFen(previewFen)) {
      return;
    }

    _updateEvaluation(force: true, forceRestart: true, refreshPreviewPvs: true);
  }

  void clearPvPreview() {
    _exitPvPreviewIfActive();
  }

  _BranchHistory? _collectBranchHistory(
    ChessGame game,
    ChessMovePointer pointer,
  ) {
    final sanMoves = <String>[];
    final moveObjects = <Move?>[];
    final positions = <Position>[];

    var position = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(game.startingFen),
    );
    positions.add(position);

    if (game.mainline.isEmpty) {
      return _BranchHistory(
        sanMoves: sanMoves,
        moveObjects: moveObjects,
        positions: positions,
      );
    }

    ChessLine? currentLine = game.mainline;
    var pointerIndex = 0;
    var lastIncludedIndex = -1;

    while (currentLine != null) {
      if (currentLine.isEmpty) {
        break;
      }

      final rawMoveIndex = pointerIndex < pointer.length
              ? pointer[pointerIndex].toInt()
              : currentLine.length - 1;
      if (rawMoveIndex < 0) {
        break;
      }
      final cappedMoveIndex = rawMoveIndex.clamp(0, currentLine.length - 1);

      for (var i = lastIncludedIndex + 1; i <= cappedMoveIndex; i++) {
        final chessMove = currentLine[i];
        final parsed = Move.parse(chessMove.uci);
        position = Position.setupPosition(
          Rule.chess,
          Setup.parseFen(chessMove.fen),
        );
        positions.add(position);
        sanMoves.add(chessMove.san);
        moveObjects.add(parsed);
      }

      lastIncludedIndex = cappedMoveIndex;
      pointerIndex++;
      if (pointerIndex >= pointer.length) {
        break;
      }

      final variationIndex = pointer[pointerIndex].toInt();
      pointerIndex++;

      if (lastIncludedIndex < 0 || lastIncludedIndex >= currentLine.length) {
        break;
      }

      final baseMove = currentLine[lastIncludedIndex];
      final variations = baseMove.variations;
      if (variations == null ||
          variationIndex < 0 ||
          variationIndex >= variations.length) {
        break;
      }
      currentLine = variations[variationIndex];
      lastIncludedIndex = -1;
    }

    return _BranchHistory(
      sanMoves: sanMoves,
      moveObjects: moveObjects,
      positions: positions,
    );
  }

  void navigateToPreviewCardIndex(int targetIndex) {
    _navigateToLockedPvIndex(targetIndex);
  }

  /// Apply preview history and insert a new move from a tapped PV card
  /// This commits the preview position to the game history and adds the new move
  void applyPreviewHistoryAndInsertMove(AnalysisLine line) {
    _releaseLog('🎯 APPLY PREVIEW HISTORY AND INSERT MOVE');
    final currentState = state.value;
    if (currentState == null) return;
    if (currentState.lockedPvLine == null ||
        currentState.lockedPvMergedMoves == null) {
      _releaseLog('🎯 APPLY PREVIEW: No locked PV found, aborting');
      return;
    }
    if (_analysisNavigator == null) {
      _releaseLog('🎯 APPLY PREVIEW: No navigator available');
      return;
    }

    final lockedLine = currentState.lockedPvLine!;
    final currentNavIndex = currentState.lockedPvNavigationIndex ?? -1;
    final totalPvMoves = lockedLine.moves.length;

    _releaseLog(
      '🎯 APPLY PREVIEW: currentNavIndex=$currentNavIndex, lockedPvMoves=$totalPvMoves',
    );

    final movesToCommit = math.min(
      totalPvMoves,
      math.max(0, currentNavIndex + 1),
    );
    _releaseLog('🎯 APPLY PREVIEW: Need to commit $movesToCommit PV moves');

    final basePointerSource =
        _pvPreviewSnapshot?.analysisState.movePointer ??
        currentState.analysisState.movePointer;
    final basePointer = List<Number>.of(basePointerSource);

    _ensureNavigatorPointerSynced(basePointer);

    for (int i = 0; i < movesToCommit; i++) {
      final move = lockedLine.moves[i];
      _releaseLog(
        '🎯 APPLY PREVIEW: Committing PV move ${i + 1}/$movesToCommit: ${move.uci}',
      );
      _analysisNavigator!.makeOrGoToMove(move.uci);
    }

    // Clear preview state
    _pvPreviewSnapshot = null;
    state = AsyncValue.data(
      currentState.copyWith(
        isPvPreviewActive: false,
        pvPreviewVariantIndex: null,
        pvPreviewMoveIndex: null,
        lockedPvLine: null,
        lockedPvMergedMoves: null,
        lockedPvMergedMoveObjects: null,
        lockedPvMergedPositions: null,
        lockedPvBaseMoveCount: null,
        lockedPvNavigationIndex: null,
      ),
    );

    _releaseLog(
      '🎯 APPLY PREVIEW: Preview state cleared, now inserting new move',
    );

    // Now insert the first move from the tapped PV card
    if (line.moves.isNotEmpty) {
      final firstMove = line.moves.first;
      _releaseLog('🎯 APPLY PREVIEW: Inserting new move: ${firstMove.uci}');
      _ensureNavigatorPointerSynced();
      _analysisNavigator!.makeOrGoToMove(firstMove.uci);

      final (_, san) = currentState.analysisState.position.makeSan(firstMove);
      _playSoundForSan(san);
    }

    // Trigger fresh evaluation
    _updateEvaluation(force: true);
    _releaseLog('🎯 APPLY PREVIEW: Complete');
  }

  Future<void> promotePreviewToMainVariant() async {
    _releaseLog('🎯 PROMOTE PREVIEW: Replacing main variant with preview line');
    final currentState = state.value;
    if (currentState == null) return;
    if (_analysisNavigator == null) {
      _releaseLog('🎯 PROMOTE PREVIEW: No navigator available');
      return;
    }
    final lockedSans = currentState.lockedPvMergedMoves;
    final lockedMoves = currentState.lockedPvMergedMoveObjects;
    final lockedPositions = currentState.lockedPvMergedPositions;
    if (lockedSans == null ||
        lockedMoves == null ||
        lockedPositions == null ||
        lockedMoves.isEmpty) {
      _releaseLog('🎯 PROMOTE PREVIEW: Missing locked PV data');
      return;
    }

    final startingPosition = lockedPositions.isNotEmpty
            ? lockedPositions.first
        : currentState.analysisState.startingPosition ?? currentState.position;
    if (startingPosition == null) {
      _releaseLog('🎯 PROMOTE PREVIEW: Unable to determine starting position');
      return;
    }

    final newMainline = <ChessMove>[];
    Position cursor = startingPosition;
    for (int i = 0; i < lockedMoves.length; i++) {
      final move = lockedMoves[i];
      final Position resultPosition;
      if (i + 1 < lockedPositions.length) {
        resultPosition = lockedPositions[i + 1];
      } else if (move != null) {
        resultPosition = cursor.play(move);
      } else {
        resultPosition = cursor;
      }

      final san = i < lockedSans.length ? lockedSans[i] : move?.uci ?? '--';
      final chessMove = ChessMove(
        num: resultPosition.fullmoves,
        fen: resultPosition.fen,
        san: san,
        uci: move?.uci ?? '0000',
        turn: resultPosition.turn == Side.black
                ? ChessColor.black
                : ChessColor.white,
      );
      newMainline.add(chessMove);
      cursor = resultPosition;
    }

    final existingGame =
        currentState.analysisState.game ?? _analysisNavigator!.state.game;
    final metadata = Map<String, dynamic>.from(existingGame.metadata);
    final newGame = ChessGame(
      gameId: existingGame.gameId,
      startingFen: startingPosition.fen,
      metadata: metadata,
      mainline: newMainline,
      // The game comment describes the start position; keep it while the
      // promoted line still starts there.
      rootComments: existingGame.startingFen == startingPosition.fen
          ? existingGame.rootComments
          : const [],
    );

    final movePointer = newMainline.isEmpty
            ? const <Number>[]
            : <Number>[newMainline.length - 1];

    _analysisNavigator!.replaceState(
      ChessGameNavigatorState(game: newGame, movePointer: movePointer),
    );

    final newPgn = exportGameToPgn(newGame);

    _pvPreviewSnapshot = null;
    state = AsyncValue.data(
      currentState.copyWith(
        isPvPreviewActive: false,
        pvPreviewVariantIndex: null,
        pvPreviewMoveIndex: null,
        lockedPvLine: null,
        lockedPvMergedMoves: null,
        lockedPvMergedMoveObjects: null,
        lockedPvMergedPositions: null,
        lockedPvBaseMoveCount: null,
        lockedPvNavigationIndex: null,
        principalVariations: const [],
        selectedVariantIndex: null,
        variantBaseFen: null,
        variantMovePointer: const [],
        pgnData: newPgn,
      ),
    );

    _syncAnalysisFromNavigator(_analysisNavigator!.state);
    await _persistAnalysisState();
    _updateEvaluation(force: true);
    _releaseLog('🎯 PROMOTE PREVIEW: Promotion complete');
  }

  void navigateLockedPvForward() {
    final currentState = state.value;
    if (currentState == null) {
      return;
    }
    if (!currentState.isPvPreviewActive) {
      return;
    }
    final pvLine = currentState.lockedPvLine;
    if (pvLine == null) {
      return;
    }

    final currentIndex = currentState.lockedPvNavigationIndex ?? -1;
    final maxIndex = pvLine.moves.length - 1;
    if (maxIndex < 0 || currentIndex >= maxIndex) {
      return;
    }

    final newIndex = currentIndex < 0 ? 0 : currentIndex + 1;
    _navigateToLockedPvIndex(newIndex);
  }

  void navigateLockedPvBackward() {
    final currentState = state.value;
    if (currentState == null) {
      return;
    }
    if (!currentState.isPvPreviewActive) {
      return;
    }
    final pvLine = currentState.lockedPvLine;
    if (pvLine == null) {
      return;
    }

    final currentIndex = currentState.lockedPvNavigationIndex ?? -1;

    if (currentIndex <= 0) {
      _navigateToLockedPvIndex(0);
      return;
    }

    final newIndex = currentIndex - 1;
    _navigateToLockedPvIndex(newIndex);
  }

  void _navigateToLockedPvIndex(int targetIndex, {bool force = false}) {
    final currentState = state.value;
    if (currentState == null) return;
    final mergedMoves = currentState.lockedPvMergedMoves;
    final moveObjects = currentState.lockedPvMergedMoveObjects;
    final positions = currentState.lockedPvMergedPositions;
    final baseCount = currentState.lockedPvBaseMoveCount ?? 0;
    final pvMoveCount = currentState.lockedPvLine?.moves.length ?? 0;
    if (mergedMoves == null ||
        moveObjects == null ||
        positions == null ||
        pvMoveCount == 0) {
      return;
    }
    if (moveObjects.isEmpty || positions.length != moveObjects.length + 1) {
      return;
    }

    final maxPvIndex = pvMoveCount - 1;
    final clampedPvIndex = targetIndex.clamp(0, maxPvIndex);
    if (!force &&
        clampedPvIndex == (currentState.lockedPvNavigationIndex ?? -1)) {
      return;
    }

    final absoluteIndex = baseCount + clampedPvIndex;
    if (absoluteIndex < 0 || absoluteIndex >= moveObjects.length) {
      return;
    }
    if (absoluteIndex + 1 >= positions.length) {
      return;
    }

    final position = positions[absoluteIndex + 1];
    final lastMove = moveObjects[absoluteIndex];

    final updatedAnalysis = currentState.analysisState.copyWith(
      position: position,
      lastMove: lastMove,
      validMoves: makeLegalMoves(position),
    );

    state = AsyncValue.data(
      currentState.copyWith(
        analysisState: updatedAnalysis,
        lockedPvNavigationIndex: clampedPvIndex,
        pvPreviewMoveIndex: clampedPvIndex,
        isEvaluating: false,
      ),
    );

    // While previewing, the engine stays stopped: stepping only moves the board
    // using pre-computed positions, so nothing re-evaluates and the lines/board
    // never shift. The engine resumes on preview exit (_exitPvPreviewIfActive).
    if (!currentState.isPvPreviewActive) {
      _updateEvaluation(
        force: true,
        preserveCurrentPvs: true,
        preserveDepthProgress: true,
      );
    }
  }

  /// Select a variant (engine suggestion) for navigation
  void selectVariant(
    int variantIndex, {
    bool forceReset = false,
    bool preservePreview = false,
  }) {
    _releaseLog(
      '🎯 SELECT VARIANT: index=$variantIndex, preservePreview=$preservePreview',
    );
    if (!preservePreview) {
      _exitPvPreviewIfActive();
    }
    final currentState = state.value;
    if (currentState == null) {
      _releaseLog('🎯 SELECT VARIANT: FAILED - state null');
      return;
    }
    if (variantIndex < 0 ||
        variantIndex >= currentState.principalVariations.length) {
      _releaseLog(
        '🎯 SELECT VARIANT: FAILED - invalid index (pvs=${currentState.principalVariations.length})',
      );
      return;
    }

    // If same variant already selected, don't reset - just return
    if (!forceReset && currentState.selectedVariantIndex == variantIndex) {
      _releaseLog('🎯 SELECT VARIANT: Already selected, skipping re-selection');
      return;
    }

    // Lock the exact current position as the base for this variant exploration
    final baseFen = currentState.analysisState.position.fen;
    final basePointer = currentState.analysisState.movePointer;

    _releaseLog(
      '🎯 SELECT VARIANT: Locking base state (fen=$baseFen, pointer=$basePointer)',
    );

    // Show all variants as arrows (unless preview is active)
    final arrowShapes = _maybeSuppressShapes(
      currentState,
      _getAllVariantArrowShapes(
        currentState.principalVariations,
        variantIndex,
        isThreatsMode: currentState.isThreatsMode,
      ),
    );

    // When preserving preview mode, explicitly maintain all preview-related state
    final updatedState = preservePreview
            ? currentState.copyWith(
              selectedVariantIndex: variantIndex,
              variantMovePointer: const [],
              variantBaseFen: baseFen,
              variantBaseMovePointer: basePointer,
              variantBaseLastMove: currentState.analysisState.lastMove,
              variantBaseMoveIndex: currentState.analysisState.currentMoveIndex,
              shapes: arrowShapes,
              // Explicitly preserve preview state to prevent accidental exit
              isPvPreviewActive: currentState.isPvPreviewActive,
              pvPreviewVariantIndex: currentState.pvPreviewVariantIndex,
              pvPreviewMoveIndex: currentState.pvPreviewMoveIndex,
              lockedPvLine: currentState.lockedPvLine,
              lockedPvMergedMoves: currentState.lockedPvMergedMoves,
              lockedPvMergedMoveObjects: currentState.lockedPvMergedMoveObjects,
              lockedPvMergedPositions: currentState.lockedPvMergedPositions,
              lockedPvBaseMoveCount: currentState.lockedPvBaseMoveCount,
              lockedPvNavigationIndex: currentState.lockedPvNavigationIndex,
            )
            : currentState.copyWith(
              selectedVariantIndex: variantIndex,
              variantMovePointer: const [],
              variantBaseFen: baseFen,
              variantBaseMovePointer: basePointer,
              variantBaseLastMove: currentState.analysisState.lastMove,
              variantBaseMoveIndex: currentState.analysisState.currentMoveIndex,
              shapes: arrowShapes,
            );

    _resumeVariantAutoPlay = false;
    _isPlayingVariant = false;
    state = AsyncValue.data(updatedState);

    _releaseLog('🎯 SELECT VARIANT: Variant selected, base locked');
  }

  /// Play next move of the selected variant forward
  void playVariantMoveForward() {
    _releaseLog('🎯 PLAY VARIANT FORWARD called');
    if (_isEditingBlockedByPreview(reason: 'variant forward')) {
      return;
    }
    _exitPvPreviewIfActive();

    // Prevent concurrent execution
    if (_isPlayingVariant) {
      _releaseLog('🎯 PLAY VARIANT FORWARD: Already playing, skipping');
      return;
    }
    _isPlayingVariant = true;

    try {
      var currentState = state.value;
      if (currentState == null) {
        _releaseLog('🎯 PLAY VARIANT FORWARD: State is null');
        return;
      }
      if (currentState.principalVariations.isNotEmpty &&
          !_principalVariationsMatchCurrentPosition(currentState)) {
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: PVs are stale, requesting next PV',
        );
        _requestVariantMoveFromCurrentPosition(currentState);
        return;
      }
      if (!_ensureVariantSelection()) {
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: No variants available, requesting next PV',
        );
        _requestVariantMoveFromCurrentPosition(currentState);
        return;
      }
      currentState = state.value;
      if (currentState == null || currentState.selectedVariantIndex == null) {
        _releaseLog('🎯 PLAY VARIANT FORWARD: Variant selection failed');
        return;
      }

      // Validate variant navigation is safe
      if (!_isVariantNavigationValid(currentState)) {
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: Variant navigation invalid, clearing stale PVs',
        );
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: New PVs will be calculated for current position',
        );
        _requestVariantMoveFromCurrentPosition(currentState);
        return;
      }

      if (currentState.variantBaseFen == null) {
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: Missing base FEN, requesting next PV',
        );
        _requestVariantMoveFromCurrentPosition(currentState);
        return;
      }

      final selectedVariant =
          currentState.principalVariations[currentState.selectedVariantIndex!];
      final nextMoveIndex = currentState.variantMovePointer.length;

      _releaseLog(
        '🎯 PLAY VARIANT FORWARD: nextMoveIndex=$nextMoveIndex, variantLength=${selectedVariant.moves.length}',
      );

      if (nextMoveIndex >= selectedVariant.moves.length) {
        if (!_resumeVariantAutoPlay) {
          _releaseLog(
            '🎯 PLAY VARIANT FORWARD: Reached end of variant, requesting extension',
          );
          _resumeVariantAutoPlay = true;
          final currentFen = currentState.analysisState.position.fen;
          // Update variant base to current position for extension
          // The new PVs will start from here, and variantMovePointer resets to []
          final updatedForExtension = currentState.copyWith(
            isEvaluating: true,
            variantBaseFen: currentFen,
            variantBaseMovePointer: currentState.analysisState.movePointer,
            variantMovePointer: const [], // Reset pointer for new base
          );
          state = AsyncValue.data(updatedForExtension);

          _releaseLog(
            '🎯 PLAY VARIANT FORWARD: Extension base set to $currentFen, resetting pointer',
          );
          _updateEvaluation(force: true);
        } else {
          _releaseLog(
            '🎯 PLAY VARIANT FORWARD: Extension already in progress, waiting',
          );
        }
        return;
      }

      _resumeVariantAutoPlay = false;

      final nextMove = selectedVariant.moves[nextMoveIndex];
      _releaseLog('🎯 PLAY VARIANT FORWARD: Next move UCI=${nextMove.uci}');

      if (nextMove is NormalMove && isPromotionPawnMove(nextMove)) {
        state = AsyncValue.data(
          currentState.copyWith(
            analysisState: currentState.analysisState.copyWith(
              promotionMove: nextMove,
            ),
          ),
        );
        return;
      }

      // Commit the move to the navigator so PV moves stay in the analysis history.
      if (_analysisNavigator != null) {
        _releaseLog('🎯 PLAY VARIANT FORWARD: Committing move to navigator');
        final (positionAfterMove, san) = currentState.analysisState.position
            .makeSan(nextMove);

        final rebasedState = _rebaseVariantAfterCommittedMove(
          currentState: currentState,
          committedMoveIndex: nextMoveIndex,
          positionAfterMove: positionAfterMove,
          committedMove: nextMove,
        );
        state = AsyncValue.data(rebasedState);

        // Make move through navigator - this is now the single source of truth
        _ensureNavigatorPointerSynced();
        _analysisNavigator!.makeOrGoToMove(nextMove.uci);
        _playSoundForSan(san);

        final navigatorSnapshot = _analysisGame == null
                ? null
                : ref.read(chessGameNavigatorProvider(_analysisGame!));
        if (navigatorSnapshot != null) {
          final latestState = state.value;
          if (latestState != null && latestState.selectedVariantIndex != null) {
            state = AsyncValue.data(
              latestState.copyWith(
                variantBaseMovePointer: navigatorSnapshot.movePointer,
                variantBaseMoveIndex: navigatorSnapshot.movePointer.isEmpty
                        ? null
                        : navigatorSnapshot.movePointer.last.toInt(),
              ),
            );
          }
        }

        // Trigger new evaluation for the new position
        // Cache will be checked first, fresh eval if needed
        _updateEvaluation(
          force: true,
          preserveCurrentPvs: true,
          preserveDepthProgress: true,
        );
        return;
      }

      // FALLBACK: Old pointer-based navigation if navigator unavailable
      _releaseLog(
        '🎯 PLAY VARIANT FORWARD: FALLBACK - Navigator unavailable, using pointer',
      );
      final newPointer = List<int>.from(currentState.variantMovePointer)
        ..add(nextMoveIndex);

      Position positionAfter;
      try {
        positionAfter = _variantPositionFromBase(
          currentState,
          selectedVariant,
          newPointer.length,
        );
      } catch (e) {
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: ERROR - Variant moves don\'t match base position',
        );
        _releaseLog('   Error: $e');
        _releaseLog('   Base FEN: ${currentState.variantBaseFen}');
        _releaseLog(
          '   Current FEN: ${currentState.analysisState.position.fen}',
        );
        _releaseLog('   Moves to apply: ${newPointer.length}');
        _releaseLog(
          '   Variant moves: ${selectedVariant.moves.map((m) => m.uci).join(" ")}',
        );
        _releaseLog(
          '🎯 PLAY VARIANT FORWARD: Clearing stale variant and triggering fresh evaluation',
        );
        // Clear stale variant and PVs, trigger fresh evaluation
        final clearedState = _clearVariantSelection(currentState).copyWith(
          principalVariations: const [],
          principalVariationsBaseFen: null,
          isEvaluating: true,
        );
        state = AsyncValue.data(clearedState);
        _updateEvaluation();
        return;
      }

      final updatedState = currentState.copyWith(
        variantMovePointer: newPointer,
        analysisState: currentState.analysisState.copyWith(
          position: positionAfter,
          lastMove: nextMove,
          currentMoveIndex:
              currentState.variantBaseMoveIndex ??
              currentState.analysisState.currentMoveIndex,
          validMoves: makeLegalMoves(positionAfter),
          promotionMove: null,
        ),
      );

      // Show all variants as arrows (unless suppressed)
      final arrowShapes = _maybeSuppressShapes(
        updatedState,
        _getAllVariantArrowShapes(
          currentState.principalVariations,
          currentState.selectedVariantIndex!,
          isThreatsMode: currentState.isThreatsMode,
        ),
      );

      state = AsyncValue.data(updatedState.copyWith(shapes: arrowShapes));
      final sanMoves = selectedVariant.sanMoves;
      if (nextMoveIndex < sanMoves.length) {
        _playSoundForSan(sanMoves[nextMoveIndex]);
      }
      _updateEvaluation();
    } finally {
      _isPlayingVariant = false;
    }
  }

  bool _principalVariationsMatchCurrentPosition(ChessBoardStateNew state) {
    final currentFen = state.isAnalysisMode
            ? state.analysisState.position.fen
            : state.position?.fen;
    if (currentFen == null) {
      return false;
    }

    return boardPvLinesBelongToBoard(
      principalVariationsBaseFen: state.principalVariationsBaseFen,
      currentBoardFen: currentFen,
      normalizeFen: _normalizeFen,
    );
  }

  void _requestVariantMoveFromCurrentPosition(ChessBoardStateNew currentState) {
    if (!currentState.isAnalysisMode) {
      return;
    }

    final currentFen = currentState.analysisState.position.fen;
    final clearedState = _clearVariantSelection(currentState).copyWith(
      principalVariations: const [],
      principalVariationsBaseFen: null,
      isEvaluating: true,
      variantBaseFen: currentFen,
      variantBaseMovePointer: currentState.analysisState.movePointer,
      variantBaseMoveIndex: currentState.analysisState.currentMoveIndex,
      variantMovePointer: const [],
    );
    _resumeVariantAutoPlay = true;
    state = AsyncValue.data(clearedState);
    _updateEvaluation(force: true);
  }

  /// Undo last move of the selected variant OR navigator move
  void playVariantMoveBackward() {
    _releaseLog('🎯 PLAY VARIANT BACKWARD called');
    if (_isEditingBlockedByPreview(reason: 'variant backward')) {
      return;
    }
    _exitPvPreviewIfActive();
    _resumeVariantAutoPlay = false;
    var currentState = state.value;
    if (currentState == null) {
      _releaseLog('🎯 PLAY VARIANT BACKWARD: State is null');
      return;
    }

    // With no variant pointer, undo through the navigator: the move was committed there.
    if (currentState.variantMovePointer.isEmpty ||
        currentState.selectedVariantIndex == null) {
      _releaseLog(
        '🎯 PLAY VARIANT BACKWARD: No active variant exploration, using navigator undo',
      );
      if (_analysisNavigator != null) {
        final navigatorState = ref.read(
          chessGameNavigatorProvider(_analysisGame!),
        );
        if (navigatorState.movePointer.isNotEmpty) {
          _releaseLog('🎯 PLAY VARIANT BACKWARD: Navigator undo available');
          analysisStepBackward();
        } else {
          _releaseLog('🎯 PLAY VARIANT BACKWARD: At start of game');
        }
      } else {
        _releaseLog('🎯 PLAY VARIANT BACKWARD: Navigator unavailable');
        analysisStepBackward();
      }
      return;
    }

    // OLD APPROACH: Handle pointer-based variant exploration (fallback)
    if (!_ensureVariantSelection()) {
      _releaseLog('🎯 PLAY VARIANT BACKWARD: No variants available');
      return;
    }
    currentState = state.value;
    if (currentState == null || currentState.selectedVariantIndex == null) {
      _releaseLog('🎯 PLAY VARIANT BACKWARD: Variant selection failed');
      return;
    }

    // Validate variant navigation is safe
    if (!_isVariantNavigationValid(currentState)) {
      _releaseLog(
        '🎯 PLAY VARIANT BACKWARD: Variant navigation invalid, clearing stale PVs',
      );
      _releaseLog(
        '🎯 PLAY VARIANT BACKWARD: New PVs will be calculated for current position',
      );
      // Clear variant selection AND old PVs, then trigger fresh evaluation
      final clearedState = _clearVariantSelection(currentState).copyWith(
        principalVariations: const [],
        principalVariationsBaseFen: null,
        isEvaluating: true,
      );
      state = AsyncValue.data(clearedState);
      _updateEvaluation(
        force: true,
      ); // Force fresh evaluation for current position
      return;
    }

    if (currentState.variantMovePointer.isEmpty) {
      _releaseLog(
        '🎯 PLAY VARIANT BACKWARD: Already at variant start, reverting to main line',
      );
      analysisStepBackward();
      return;
    }

    final newPointer = List<int>.from(currentState.variantMovePointer)
      ..removeLast();
    final appliedCount = newPointer.length;
    final selectedVariant =
        currentState.principalVariations[currentState.selectedVariantIndex!];
    final positionAfter = _variantPositionFromBase(
      currentState,
      selectedVariant,
      appliedCount,
    );

    final lastMove = appliedCount > 0
            ? selectedVariant.moves[appliedCount - 1]
            : currentState.variantBaseLastMove;

    final updatedState = currentState.copyWith(
      variantMovePointer: newPointer,
      analysisState: currentState.analysisState.copyWith(
        position: positionAfter,
        lastMove: lastMove,
        currentMoveIndex:
            currentState.variantBaseMoveIndex ??
            currentState.analysisState.currentMoveIndex,
        validMoves: makeLegalMoves(positionAfter),
        promotionMove: null,
      ),
    );

    final arrowShapes = _maybeSuppressShapes(
      updatedState,
      _variantArrowShapes(
        selectedVariant,
        newPointer.length,
        isThreatsMode: currentState.isThreatsMode,
      ),
    );

    state = AsyncValue.data(updatedState.copyWith(shapes: arrowShapes));
    final sanMoves = selectedVariant.sanMoves;
    if (appliedCount < sanMoves.length) {
      final sanForUndo = sanMoves[appliedCount];
      _playSoundForSan(sanForUndo);
    } else {
      _playSoundForSan('');
    }
    _updateEvaluation();
  }

  void cycleVariant(int delta) {
    final currentState = state.value;
    if (currentState == null ||
        !currentState.isAnalysisMode ||
        currentState.principalVariations.isEmpty) {
      return;
    }

    final count = currentState.principalVariations.length;
    int targetIndex;
    final currentIndex = currentState.selectedVariantIndex;
    if (currentIndex == null) {
      targetIndex = delta > 0 ? 0 : count - 1;
    } else {
      targetIndex = (currentIndex + delta) % count;
      if (targetIndex < 0) {
        targetIndex += count;
      }
      if (targetIndex == currentIndex) {
        return;
      }
    }
    selectVariant(targetIndex);
  }

  bool _canLockedPvPreviewMoveForward(ChessBoardStateNew state) {
    if (!state.isPvPreviewActive) {
      return false;
    }
    final pvLine = state.lockedPvLine;
    if (pvLine == null) {
      return false;
    }
    final currentIndex = state.lockedPvNavigationIndex ?? -1;
    final maxIndex = pvLine.moves.length - 1;
    return maxIndex >= 0 && currentIndex < maxIndex;
  }

  bool _canLockedPvPreviewMoveBackward(ChessBoardStateNew state) {
    if (!state.isPvPreviewActive) {
      return false;
    }
    final pvLine = state.lockedPvLine;
    if (pvLine == null) {
      return false;
    }
    final currentIndex = state.lockedPvNavigationIndex ?? -1;
    final maxIndex = pvLine.moves.length - 1;
    return maxIndex >= 0 && (currentIndex > 0 || currentIndex == -1);
  }

  bool _canMoveForwardInCurrentContext(ChessBoardStateNew state) {
    if (state.isPvPreviewActive) {
      return _canLockedPvPreviewMoveForward(state);
    }
    return state.isAnalysisMode
        ? _canAnalysisNavigatorMoveForward()
        : state.canMoveForward;
  }

  bool _canMoveBackwardInCurrentContext(ChessBoardStateNew state) {
    if (state.isPvPreviewActive) {
      return _canLockedPvPreviewMoveBackward(state);
    }
    return state.isAnalysisMode
        ? _canAnalysisNavigatorMoveBackward()
        : state.canMoveBackward;
  }

  Future<void> moveForward() async {
    final currentState = state.value;
    if (currentState == null || _isProcessingMove) return;

    if (!_canMoveForwardInCurrentContext(currentState)) return;

    await _queueNavigation(1);
  }

  Future<void> moveForwardOrAppendBestLineMove() async {
    final currentState = state.value;
    if (currentState == null || _isProcessingMove) return;

    if (currentState.isPvPreviewActive) {
      await moveForward();
      return;
    }

    if (!currentState.isAnalysisMode) {
      await moveForward();
      return;
    }

    final navigator = _analysisNavigator;
    if (_analysisGame == null || navigator == null) {
      playVariantMoveForward();
      return;
    }

    final navigatorState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    final currentLine = navigatorState.currentLine;
    final currentIndex = navigatorState.movePointer.isEmpty
            ? -1
            : navigatorState.movePointer.last.toInt();
    final isAtLineEnd =
        currentLine == null ||
        currentLine.isEmpty ||
        currentIndex >= currentLine.length - 1;

    if (!isAtLineEnd && navigatorState.canGoForward) {
      await moveForward();
      return;
    }

    if (currentState.principalVariations.isNotEmpty &&
        _principalVariationsMatchCurrentPosition(currentState)) {
      clearPvPreview();
      playPrincipalVariationMove(currentState.principalVariations.first);
      return;
    }

    playVariantMoveForward();
  }

  Future<void> moveBackward() async {
    final currentState = state.value;
    if (currentState == null || _isProcessingMove) return;

    if (!_canMoveBackwardInCurrentContext(currentState)) return;

    await _queueNavigation(-1);
  }

  Future<void> _queueNavigation(int delta) {
    if (delta == 0 || !mounted) return Future.value();
    final request = _NavigationRequest(delta);
    _navigationQueue.add(request);
    if (!_isNavigationProcessing) {
      unawaited(_processQueuedNavigation());
    }
    return request.completer.future;
  }

  Future<void> _processQueuedNavigation() async {
    if (_isNavigationProcessing || !mounted) return;
    _isNavigationProcessing = true;
    try {
      while (mounted && _navigationQueue.isNotEmpty) {
        final request = _navigationQueue.removeAt(0);
        final step = request.delta >= 0 ? 1 : -1;
        final didMove = step > 0
                ? await _moveForwardInternal()
                : await _moveBackwardInternal();
        if (!request.completer.isCompleted) {
          request.completer.complete();
        }
        if (!didMove) {
          // Drop any remaining queued steps in the same direction.
          _navigationQueue.removeWhere(
            (pending) => (pending.delta >= 0) == (step > 0),
          );
          break;
        }
        // Yield to allow navigator/listeners to settle between rapid steps.
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      _isNavigationProcessing = false;
    }
  }

  Future<bool> _moveForwardInternal() async {
    final currentState = state.value;

    // If in preview mode with locked PV, navigate within locked PV
    if (currentState?.isPvPreviewActive == true &&
        currentState?.lockedPvLine != null) {
      if (!_canLockedPvPreviewMoveForward(currentState!)) return false;
      navigateLockedPvForward();
      return true;
    }

    _exitPvPreviewIfActive();
    final freshState = state.value;
    // Bottom nav arrows should navigate within the active context
    // (analysis variation or main game) without forcing a mode change
    if (freshState == null || _isProcessingMove) {
      return false;
    }

    final canAdvance = freshState.isAnalysisMode
            ? _canAnalysisNavigatorMoveForward()
            : freshState.canMoveForward;

    if (!canAdvance) {
      return false;
    }

    if (freshState.isAnalysisMode) {
      analysisStepForward();
      return true;
    }

    await goToMove(freshState.currentMoveIndex + 1);
    return true;
  }

  Future<bool> _moveBackwardInternal() async {
    final currentState = state.value;

    // If in preview mode with locked PV, navigate within locked PV
    if (currentState?.isPvPreviewActive == true &&
        currentState?.lockedPvLine != null) {
      if (!_canLockedPvPreviewMoveBackward(currentState!)) return false;
      navigateLockedPvBackward();
      return true;
    }

    _exitPvPreviewIfActive();
    final freshState = state.value;
    if (freshState == null || _isProcessingMove) {
      return false;
    }

    final canRetreat = freshState.isAnalysisMode
            ? _canAnalysisNavigatorMoveBackward()
            : freshState.canMoveBackward;

    if (!canRetreat) {
      return false;
    }

    if (freshState.isAnalysisMode) {
      analysisStepBackward();
      return true;
    }

    await goToMove(freshState.currentMoveIndex - 1);
    return true;
  }

  Future<void> _initializeAnalysisBoard() async {
    if (_analysisGame != null) {
      return;
    }

    final currentState = state.value;
    if (currentState == null) return;

    // Check if we're restoring from saved analysis
    if (savedAnalysisData != null) {
      // Use the pre-built ChessGame with all variations directly
      _analysisGame = savedAnalysisData!.chessGame;
      // Seed the auto-save snapshot so trivial state churn after restore
      // does not push a redundant write to Supabase.
      _lastAutoSavedGameJson ??= _analysisGame!.toJson().toString();
      debugPrint(
        '🎯 ChessBoard[$index]: Using saved ChessGame with ${_analysisGame!.mainline.length} moves',
      );
    } else {
      // Ensure PGN is available
      if (currentState.pgnData == null) {
        await parseMoves();
      }

      final updatedState = state.value;
      if (updatedState == null || updatedState.pgnData == null) {
        return;
      }

      final pgn = updatedState.pgnData!;
      _analysisGame = _createChessGameFromPgn(pgn);
    }

    _analysisStateManager = ChessGameNavigatorStateManager();

    final navigator = ref.read(
      chessGameNavigatorProvider(_analysisGame!).notifier,
    );
    // Built straight from the broadcast PGN, so its mainline is the broadcast's
    // own: the first live correction can then drop a retracted move instead of
    // keeping it as a variation. Saved analysis may carry a promoted line, so
    // it never seeds this.
    if (savedAnalysisData == null && _analysisGame!.isLiveGame) {
      navigator.noteBroadcastMainline(_analysisGame!.mainline);
    }

    // Determine the initial move position
    // Priority: savedAnalysisData.movePointer > savedAnalysisData.lastViewedPosition > currentState.currentMoveIndex
    List<int> movePointer;
    if (savedAnalysisData?.movePointer != null) {
      // Use saved move pointer to restore exact position in variation tree
      // (an explicitly empty pointer means the starting position).
      movePointer = savedAnalysisData!.movePointer!;
      debugPrint(
        '🎯 ChessBoard[$index]: Restoring saved movePointer: $movePointer',
      );
    } else if (savedAnalysisData != null &&
        savedAnalysisData!.lastViewedPosition >= 0) {
      // Use saved last viewed position
      movePointer = [savedAnalysisData!.lastViewedPosition];
      debugPrint(
        '🎯 ChessBoard[$index]: Restoring lastViewedPosition: ${savedAnalysisData!.lastViewedPosition}',
      );
    } else {
      // Use current state's move index
      final currentMoveIndex = currentState.currentMoveIndex;
      movePointer = currentMoveIndex < 0 ? const <int>[] : [currentMoveIndex];
    }

    _releaseLog(
      '===== ANALYSIS MODE: Initializing with movePointer: $movePointer =====',
    );

    // Set up listener BEFORE replaceState to capture the state change
    _navigatorSubscription?.close();
    _navigatorSubscription = ref.listen<ChessGameNavigatorState>(
      chessGameNavigatorProvider(_analysisGame!),
      (previous, next) {
        _releaseLog(
          '===== ANALYSIS MODE: Navigator state changed, movePointer: ${next.movePointer} =====',
        );
        _syncAnalysisFromNavigator(next);
      },
      fireImmediately:
          false, // Don't fire immediately - we'll sync manually after replaceState
    );

    // Initialize navigator with determined move pointer.
    // Defer to microtask to avoid mutating another provider during build.
    Future.microtask(() {
      if (!mounted) return;
      navigator.replaceState(
        ChessGameNavigatorState(game: _analysisGame!, movePointer: movePointer),
      );

      // Manually sync the initial state after replaceState
      final initialState = ref.read(chessGameNavigatorProvider(_analysisGame!));
      _syncAnalysisFromNavigator(initialState);
    });
  }

  Future<void> _persistAnalysisState() async {
    if (!_persistenceEnabled ||
        _analysisGame == null ||
        _analysisStateManager == null) {
      return;
    }

    try {
      final navigatorState = ref.read(
        chessGameNavigatorProvider(_analysisGame!),
      );
      await _analysisStateManager!.saveState(navigatorState);
    } catch (e) {
      _releaseLog('⚠️ Failed to persist analysis navigator state: $e');
    }
  }

  /// Called after the save-analysis sheet creates a new row in Supabase.
  /// Sets the analysis ID so that auto-save and manual update start working.
  /// [movesOnly]: the row holds a moves-only copy (copy level `moves`), and
  /// every later write to it stays moves-only ([savedAnalysisWrite]).
  void attachSavedAnalysisId({
    required String analysisId,
    required String title,
    String? folderId,
    List<String> tags = const <String>[],
    bool movesOnly = false,
  }) {
    _savedRowMovesOnly = movesOnly;
    final currentState = state.valueOrNull;
    savedAnalysisData = SavedAnalysisData(
      analysisId: analysisId,
      sourceGameId:
          savedAnalysisData?.sourceGameId ??
          (currentState?.game.source == GameSource.savedAnalysis
              ? null
              : currentState?.game.gameId),
      chessGame:
          currentState?.analysisState.game ?? savedAnalysisData!.chessGame,
      variationComments: currentState?.variationComments ?? const {},
      moveNags: currentState?.moveNags ?? const <String, List<int>>{},
      isBoardFlipped: currentState?.isBoardFlipped ?? false,
      lastViewedPosition: currentState?.analysisState.currentMoveIndex ?? 0,
      title: title,
      folderId: folderId,
      tags: tags,
    );
    // Snapshot current game tree so auto-save doesn't immediately re-save
    final analysisGame = currentState?.analysisState.game;
    if (analysisGame != null) {
      _lastAutoSavedGameJson = analysisGame.toJson().toString();
    }
    // Emit a state change so the save button rebuilds to show auto-save icon
    if (currentState != null) {
      state = AsyncValue.data(
        currentState.copyWith(autoSaveStatus: AutoSaveStatus.saved),
      );
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (!mounted) return;
        final s = state.valueOrNull;
        if (s != null && s.autoSaveStatus == AutoSaveStatus.saved) {
          state = AsyncValue.data(
            s.copyWith(autoSaveStatus: AutoSaveStatus.idle),
          );
        }
      });
    }
    debugPrint('🎯 ChessBoard[$index]: Attached saved analysis ID=$analysisId');
  }

  /// Forget the library analysis this board was editing. Used when the game is
  /// removed from its database via the save sheet: auto-save and manual update
  /// both key off `savedAnalysisData?.analysisId`, so nulling it (and cancelling
  /// the pending timer) stops them targeting the now-deleted row.
  void detachSavedAnalysis() {
    _autoSaveTimer?.cancel();
    savedAnalysisData = null;
    _savedRowMovesOnly = false;
    final currentState = state.valueOrNull;
    if (currentState != null &&
        currentState.autoSaveStatus != AutoSaveStatus.idle) {
      state = AsyncValue.data(
        currentState.copyWith(autoSaveStatus: AutoSaveStatus.idle),
      );
    }
    debugPrint('🎯 ChessBoard[$index]: Detached saved analysis');
  }

  void updateSavedAnalysisTagsSnapshot(List<String> tags) {
    final current = savedAnalysisData;
    if (current == null) return;
    savedAnalysisData = SavedAnalysisData(
      analysisId: current.analysisId,
      sourceGameId: current.sourceGameId,
      chessGame: current.chessGame,
      variationComments: current.variationComments,
      moveNags: current.moveNags,
      movePointer: current.movePointer,
      isBoardFlipped: current.isBoardFlipped,
      lastViewedPosition: current.lastViewedPosition,
      title: current.title,
      folderId: current.folderId,
      tags: List<String>.unmodifiable(tags),
    );
  }

  /// Performs an immediate save update to the existing library analysis.
  /// Returns true on success, false on failure.
  Future<bool> performManualUpdate() async {
    _autoSaveTimer?.cancel();
    final analysisId = savedAnalysisData?.analysisId;
    if (analysisId == null) return false;

    final currentState = state.valueOrNull;
    if (currentState == null) return false;

    final analysisGame = currentState.analysisState.game;
    if (analysisGame == null) return false;

    try {
      final repository = ref.read(libraryRepositoryProvider);
      final userId = repository.supabase.auth.currentUser?.id;
      if (userId == null) return false;

      final write = savedAnalysisWrite(
        game: analysisGame,
        variationComments: currentState.variationComments,
        moveNags: currentState.moveNags,
        movePointer: currentState.analysisState.movePointer,
        currentMoveIndex: currentState.analysisState.currentMoveIndex,
        movesOnly: _savedRowMovesOnly,
      );
      final analysisStateJson = <String, dynamic>{
        'move_pointer': write.movePointer,
        'is_board_flipped': currentState.isBoardFlipped,
      };

      final savedAnalysis = SavedAnalysis(
        id: analysisId,
        userId: userId,
        folderId: savedAnalysisData?.folderId,
        title:
            savedAnalysisData?.title ??
            '${currentState.game.whitePlayer.name} vs ${currentState.game.blackPlayer.name}',
        chessGame: write.chessGame,
        analysisState: analysisStateJson,
        variationComments: write.variationComments,
        moveNags: write.moveNags,
        lastViewedPosition: write.lastViewedPosition,
        tags: savedAnalysisData?.tags ?? const <String>[],
        isFavorite: false,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await repository.updateSavedAnalysis(savedAnalysis);
      _refreshAutoSaveBaseline(
        gameJson: analysisGame.toJson().toString(),
        analysisGame: analysisGame,
        variationComments: currentState.variationComments,
        moveNags: currentState.moveNags,
        isBoardFlipped: currentState.isBoardFlipped,
        lastViewedPosition: currentState.analysisState.currentMoveIndex,
      );

      if (!mounted) return true;
      final s = state.valueOrNull;
      if (s != null) {
        state = AsyncValue.data(
          s.copyWith(autoSaveStatus: AutoSaveStatus.saved),
        );
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (!mounted) return;
          final s2 = state.valueOrNull;
          if (s2 != null && s2.autoSaveStatus == AutoSaveStatus.saved) {
            state = AsyncValue.data(
              s2.copyWith(autoSaveStatus: AutoSaveStatus.idle),
            );
          }
        });
      }
      return true;
    } catch (e) {
      debugPrint('⚠️ Manual update failed: $e');
      return false;
    }
  }

  /// Whether the reader put anything on this board a restart would lose: a
  /// line, a comment or a mark of their own, or a save on its way. A game
  /// whose own PGN has some counts too; it is only left alone longer.
  bool get hasReaderWork {
    final board = state.valueOrNull;
    if (board == null || savedAnalysisData != null) return true;
    final tree = board.analysisState.game;
    return (_autoSaveTimer?.isActive ?? false) ||
        board.variationComments.isNotEmpty ||
        board.moveNags.isNotEmpty ||
        (tree != null &&
            (tree.mainline.length != board.allMoves.length ||
                tree.mainline.any((m) => m.variations?.isNotEmpty ?? false)));
  }

  /// Schedule a debounced auto-save to Supabase for library games.
  /// Only activates when we have a saved analysis ID to update.
  void _scheduleAutoSave() {
    final analysisId = savedAnalysisData?.analysisId;
    if (analysisId == null) return;

    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(seconds: 3), _performAutoSave);
  }

  /// Perform the actual auto-save by updating the existing row in Supabase.
  Future<void> _performAutoSave() async {
    final analysisId = savedAnalysisData?.analysisId;
    if (analysisId == null || !mounted) return;

    final currentState = state.valueOrNull;
    if (currentState == null) return;

    final analysisGame = currentState.analysisState.game;
    if (analysisGame == null) return;

    final currentJson = analysisGame.toJson().toString();
    if (!_hasUnsavedChanges(currentState, currentJson)) {
      return;
    }

    // Set saving status
    state = AsyncValue.data(
      currentState.copyWith(autoSaveStatus: AutoSaveStatus.saving),
    );

    try {
      final repository = ref.read(libraryRepositoryProvider);
      final userId = repository.supabase.auth.currentUser?.id;
      if (userId == null) return;

      final write = savedAnalysisWrite(
        game: analysisGame,
        variationComments: currentState.variationComments,
        moveNags: currentState.moveNags,
        movePointer: currentState.analysisState.movePointer,
        currentMoveIndex: currentState.analysisState.currentMoveIndex,
        movesOnly: _savedRowMovesOnly,
      );
      final analysisStateJson = <String, dynamic>{
        'move_pointer': write.movePointer,
        'is_board_flipped': currentState.isBoardFlipped,
      };

      final savedAnalysis = SavedAnalysis(
        id: analysisId,
        userId: userId,
        folderId: savedAnalysisData?.folderId,
        title:
            savedAnalysisData?.title ??
            '${currentState.game.whitePlayer.name} vs ${currentState.game.blackPlayer.name}',
        chessGame: write.chessGame,
        analysisState: analysisStateJson,
        variationComments: write.variationComments,
        moveNags: write.moveNags,
        lastViewedPosition: write.lastViewedPosition,
        tags: savedAnalysisData?.tags ?? const <String>[],
        isFavorite: false,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await repository.updateSavedAnalysis(savedAnalysis);
      _refreshAutoSaveBaseline(
        gameJson: currentJson,
        analysisGame: analysisGame,
        variationComments: currentState.variationComments,
        moveNags: currentState.moveNags,
        isBoardFlipped: currentState.isBoardFlipped,
        lastViewedPosition: currentState.analysisState.currentMoveIndex,
      );

      if (!mounted) return;
      final afterState = state.valueOrNull;
      if (afterState == null) return;

      state = AsyncValue.data(
        afterState.copyWith(autoSaveStatus: AutoSaveStatus.saved),
      );

      // Reset status back to idle after 1.5s
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (!mounted) return;
        final s = state.valueOrNull;
        if (s != null && s.autoSaveStatus == AutoSaveStatus.saved) {
          state = AsyncValue.data(
            s.copyWith(autoSaveStatus: AutoSaveStatus.idle),
          );
        }
      });
    } catch (e) {
      debugPrint('⚠️ Auto-save failed: $e');
      if (!mounted) return;
      final s = state.valueOrNull;
      if (s != null) {
        state = AsyncValue.data(
          s.copyWith(autoSaveStatus: AutoSaveStatus.idle),
        );
      }
    }
  }

  /// Returns true if any auto-save-relevant state differs from the last
  /// persisted snapshot. Covers the game tree, variation comments, NAGs,
  /// board orientation, and last viewed position.
  bool _hasUnsavedChanges(
    ChessBoardStateNew currentState,
    String currentGameJson,
  ) {
    final baseline = savedAnalysisData;
    if (baseline == null) return true;

    if (currentGameJson != _lastAutoSavedGameJson) {
      return true;
    }
    if (!_autoSaveEquality.equals(
      currentState.variationComments,
      baseline.variationComments,
    )) {
      return true;
    }
    if (!_autoSaveEquality.equals(currentState.moveNags, baseline.moveNags)) {
      return true;
    }
    if (currentState.isBoardFlipped != baseline.isBoardFlipped) {
      return true;
    }
    if (currentState.analysisState.currentMoveIndex !=
        baseline.lastViewedPosition) {
      return true;
    }
    return false;
  }

  /// Update the auto-save baseline so the next diff compares against the
  /// just-persisted state. Without this, every flush after the first edit
  /// would still see the original snapshot and write redundantly.
  void _refreshAutoSaveBaseline({
    required String gameJson,
    required ChessGame analysisGame,
    required Map<String, String> variationComments,
    required Map<String, List<int>> moveNags,
    required bool isBoardFlipped,
    required int lastViewedPosition,
    String? title,
    String? folderId,
    List<String>? tags,
  }) {
    _lastAutoSavedGameJson = gameJson;
    final current = savedAnalysisData;
    if (current == null) return;
    savedAnalysisData = SavedAnalysisData(
      analysisId: current.analysisId,
      sourceGameId: current.sourceGameId,
      chessGame: analysisGame,
      variationComments: Map<String, String>.unmodifiable(variationComments),
      moveNags: Map<String, List<int>>.unmodifiable(
        moveNags.map(
          (key, value) => MapEntry(key, List<int>.unmodifiable(value)),
        ),
      ),
      movePointer: current.movePointer,
      isBoardFlipped: isBoardFlipped,
      lastViewedPosition: lastViewedPosition,
      title: title ?? current.title,
      folderId: folderId ?? current.folderId,
      tags: tags ?? current.tags,
    );
  }

  ChessGame _createChessGameFromPgn(String pgn) {
    final parsed = ChessGame.fromPgn(game.gameId, pgn);

    final metadata = Map<String, dynamic>.from(parsed.metadata);

    // Enrich metadata from GamesTourModel if missing in PGN
    // This ensures saved games preserve player info, flags, and ECO
    if (metadata['White'] == null ||
        metadata['White'] == '?' ||
        metadata['White'] == 'White') {
      metadata['White'] = game.whitePlayer.name;
    }
    if (metadata['Black'] == null ||
        metadata['Black'] == '?' ||
        metadata['Black'] == 'Black') {
      metadata['Black'] = game.blackPlayer.name;
    }

    if (metadata['WhiteElo'] == null && game.whitePlayer.rating > 0) {
      metadata['WhiteElo'] = game.whitePlayer.rating.toString();
    }
    if (metadata['BlackElo'] == null && game.blackPlayer.rating > 0) {
      metadata['BlackElo'] = game.blackPlayer.rating.toString();
    }

    if (metadata['WhiteFed'] == null &&
        game.whitePlayer.countryCode.isNotEmpty) {
      metadata['WhiteFed'] = game.whitePlayer.countryCode;
    }
    if (metadata['BlackFed'] == null &&
        game.blackPlayer.countryCode.isNotEmpty) {
      metadata['BlackFed'] = game.blackPlayer.countryCode;
    }

    if (metadata['WhiteTitle'] == null && game.whitePlayer.title.isNotEmpty) {
      metadata['WhiteTitle'] = game.whitePlayer.title;
    }
    if (metadata['BlackTitle'] == null && game.blackPlayer.title.isNotEmpty) {
      metadata['BlackTitle'] = game.blackPlayer.title;
    }

    if (metadata['ECO'] == null && game.eco != null && game.eco!.isNotEmpty) {
      metadata['ECO'] = game.eco;
    }
    if (metadata['Opening'] == null &&
        game.openingName != null &&
        game.openingName!.isNotEmpty) {
      metadata['Opening'] = game.openingName;
    }

    if (metadata['Event'] == null ||
        metadata['Event'] == '?' ||
        metadata['Event'] == 'Gamebase') {
      final eventName = (game.tourSlug != null && game.tourSlug!.isNotEmpty)
              ? game.tourSlug!
              : game.tourId;
      if (eventName.isNotEmpty &&
          eventName != 'library' &&
          eventName != 'Gamebase') {
        metadata['Event'] = eventName;
      }
    }

    if (metadata['Round'] == null || metadata['Round'] == '?') {
      final roundName = (game.roundSlug != null && game.roundSlug!.isNotEmpty)
              ? game.roundSlug!
              : game.roundId;
      if (roundName.isNotEmpty &&
          roundName != 'saved_analysis' &&
          roundName != 'gamebase') {
        metadata['Round'] = roundName;
      }
    }

    if (metadata['Date'] == null || metadata['Date'] == '?') {
      if (game.lastMoveTime != null) {
        metadata['Date'] =
            "${game.lastMoveTime!.year}.${game.lastMoveTime!.month.toString().padLeft(2, '0')}.${game.lastMoveTime!.day.toString().padLeft(2, '0')}";
      }
    }

    // PGN's TimeControl is a machine field (`40/5400+30:1800+30`), never a
    // category word. ChessBase converts every `[%clk]` into its own elapsed
    // time using this tag, so `[TimeControl "standard"]` cost the reader the
    // whole game's clocks. Derive it from the tournament's real time-control
    // text, and leave the tag out when we cannot — no tag beats a wrong one.
    // Only ever an upgrade: an unusable value is left in place for the info
    // panel to display, and the export layer drops it there. Deleting it here
    // would blank the Time Control row for games whose category is all we know.
    if (!isValidPgnTimeControl(metadata['TimeControl']?.toString())) {
      final field = pgnTimeControlField(game.timeControlText);
      if (field != null) {
        // Keep the speed word on the key the app already displays from, so
        // library cards and the info row still read "Standard" rather than the
        // machine field. [TcCategory] predates this and is the same idea.
        final category =
            game.timeControl ?? metadata['TimeControl']?.toString();
        if (category != null &&
            category.isNotEmpty &&
            category != '?' &&
            (metadata['TcCategory'] == null ||
                metadata['TcCategory'].toString().isEmpty)) {
          metadata['TcCategory'] = category;
        }
        metadata['TimeControl'] = field;
      } else if (metadata['TimeControl'] == null ||
          metadata['TimeControl'] == '?') {
        metadata['TimeControl'] = game.timeControl;
      }
    }

    if (metadata['Result'] == null ||
        metadata['Result'] == '*' ||
        metadata['Result'] == '?') {
      if (game.gameStatus != GameStatus.unknown) {
        metadata['Result'] = game.gameStatus.displayText;
      }
    }

    // Preserve clock times
    if (metadata['WhiteClockSeconds'] == null &&
        game.whiteClockSeconds != null) {
      metadata['WhiteClockSeconds'] = game.whiteClockSeconds.toString();
    }
    if (metadata['BlackClockSeconds'] == null &&
        game.blackClockSeconds != null) {
      metadata['BlackClockSeconds'] = game.blackClockSeconds.toString();
    }
    if (metadata['WhiteTimeDisplay'] == null &&
        game.whiteTimeDisplay != '--:--') {
      metadata['WhiteTimeDisplay'] = game.whiteTimeDisplay;
    }
    if (metadata['BlackTimeDisplay'] == null &&
        game.blackTimeDisplay != '--:--') {
      metadata['BlackTimeDisplay'] = game.blackTimeDisplay;
    }

    // Preserve board number
    if (metadata['BoardNr'] == null && game.boardNr != null) {
      metadata['BoardNr'] = game.boardNr.toString();
    }

    // Preserve slugs for URLs
    if (metadata['TourSlug'] == null && game.tourSlug != null) {
      metadata['TourSlug'] = game.tourSlug;
    }
    if (metadata['RoundSlug'] == null && game.roundSlug != null) {
      metadata['RoundSlug'] = game.roundSlug;
    }

    final needsLiveFlag = game.gameStatus.isOngoing;
    final needsMainlineExtension =
        game.source == GameSource.boardEditor ||
        game.roundId == 'board_editor' ||
        // A live game's mainline is the broadcast's: the reader's own moves
        // at its end are a variation, however the board was opened. An archive
        // game without a result also reads as ongoing.
        (!(needsLiveFlag && game.source == GameSource.supabase) &&
            (initialFen != null || initialFenCandidates.isNotEmpty));

    if (needsLiveFlag) {
      metadata[ChessGame.metadataIsLiveKey] = true;
    }
    if (needsMainlineExtension) {
      metadata[ChessGame.metadataAllowMainlineExtensionKey] = true;
    }
    return parsed.copyWith(metadata: metadata);
  }

  bool isPromotionPawnMove(NormalMove move) {
    var currentState = state.value;
    if (currentState == null) return false;
    Position pos = currentState.isAnalysisMode
            ? currentState.analysisState.position
            : currentState.position!;
    return move.promotion == null &&
        pos.board.roleAt(move.from) == Role.pawn &&
        ((move.to.rank == Rank.first && pos.turn == Side.black) ||
            (move.to.rank == Rank.eighth && pos.turn == Side.white));
  }

  void onAnalysisMove(Move rawMove, {bool? viaDragAndDrop}) {
    // chessground 9 passes the base Move type. Standard chess only produces
    // NormalMove (no drops), so narrow here. Keep the rest of the body untouched.
    if (rawMove is! NormalMove) return;
    final NormalMove move = rawMove;
    _releaseLog(
      '🎯 ANALYSIS MOVE: Received move ${move.uci}, viaDragAndDrop=$viaDragAndDrop',
    );
    if (_isEditingBlockedByPreview(reason: 'board move')) {
      return;
    }
    _exitPvPreviewIfActive();
    _releaseLog(
      '🎯 ANALYSIS MOVE: _analysisGame is ${_analysisGame == null ? "null" : "not null"}',
    );
    var currentState = state.value;
    if (currentState == null) {
      _releaseLog('🎯 ANALYSIS MOVE: state is null, aborting');
      return;
    }

    final clearedState = _clearVariantSelection(currentState);
    if (!identical(clearedState, currentState)) {
      state = AsyncValue.data(clearedState);
      currentState = clearedState;
    }

    currentState = state.value;
    if (currentState == null) {
      _releaseLog('🎯 ANALYSIS MOVE: state missing after clear, aborting');
      return;
    }

    final boardPosition = currentState.isAnalysisMode
            ? currentState.analysisState.position
            : currentState.position!;

    try {
      if (!boardPosition.isLegal(move)) {
        _releaseLog(
          '🎯 ANALYSIS MOVE: ERROR - Move ${move.uci} is ILLEGAL in current board position ${boardPosition.fen}',
        );
        _releaseLog('🎯 ANALYSIS MOVE: Turn to move: ${boardPosition.turn}');
        HapticFeedback.heavyImpact();
        return;
      }
    } catch (e) {
      _releaseLog('🎯 ANALYSIS MOVE: ERROR - Failed legality check: $e');
      return;
    }

    // chessground v10 resolves promotion inside the board: [move] already has
    // its promotion role set (the board showed the selector and waited for the
    // user). We no longer defer the move here. Clear any pending programmatic
    // promotion (set by PV/variant playback) so it doesn't linger in state —
    // the navigator sync below preserves it via copyWith otherwise.
    if (currentState.analysisState.promotionMove != null) {
      currentState = currentState.copyWith(
        analysisState: currentState.analysisState.copyWith(promotionMove: null),
      );
      state = AsyncValue.data(currentState);
    }

    if (_analysisGame != null) {
      final navigatorState = ref.read(
        chessGameNavigatorProvider(_analysisGame!),
      );
      final currentFen = navigatorState.currentFen;
      _releaseLog('🎯 ANALYSIS MOVE: Current FEN from navigator: $currentFen');

      if (_normalizeFen(currentFen) == _normalizeFen(boardPosition.fen)) {
        _releaseLog(
          '🎯 ANALYSIS MOVE: Navigator aligned, applying move via navigator',
        );
        const pointerEquality = ListEquality<int>();
        final boardPointer = currentState.analysisState.movePointer;
        if (!pointerEquality.equals(navigatorState.movePointer, boardPointer)) {
          _releaseLog(
            '🎯 ANALYSIS MOVE: Syncing navigator pointer to $boardPointer before move',
          );
          _analysisNavigator?.goToMovePointerUnchecked(boardPointer);
        }
        final (_, san) = boardPosition.makeSan(move);

        _analysisNavigator?.makeOrGoToMove(move.uci);

        // Sync state after navigation
        final updatedState = ref.read(
          chessGameNavigatorProvider(_analysisGame!),
        );
        _syncAnalysisFromNavigator(updatedState);

        HapticFeedback.lightImpact();
        _playSoundForSan(san);
        return;
      } else {
        _releaseLog(
          '🎯 ANALYSIS MOVE: Navigator FEN differs from board, applying manual fallback',
        );
      }
    } else {
      _releaseLog('🎯 ANALYSIS MOVE: _analysisGame is null, using fallback');
    }

    _applyManualAnalysisMove(currentState, boardPosition, move);
  }

  void _applyManualAnalysisMove(
    ChessBoardStateNew currentState,
    Position currentPosition,
    NormalMove move,
  ) {
    try {
      _releaseLog('🎯 MANUAL MOVE FALLBACK: Applying move ${move.uci}');

      // Navigator must be the single source of truth for analysis moves
      // If navigator is out of sync, this is a bug that should not happen
      if (_analysisNavigator == null) {
        _releaseLog(
          '🎯 MANUAL MOVE FALLBACK: ERROR - Navigator is null, cannot apply move',
        );
        return;
      }

      final navigatorState = ref.read(
        chessGameNavigatorProvider(_analysisGame!),
      );

      if (_normalizeFen(navigatorState.currentFen) !=
          _normalizeFen(currentPosition.fen)) {
        _releaseLog(
          '🎯 MANUAL MOVE FALLBACK: CRITICAL - Navigator out of sync!',
        );
        _releaseLog('   Navigator FEN: ${navigatorState.currentFen}');
        _releaseLog('   Board FEN: ${currentPosition.fen}');
        _releaseLog(
          '   This should not happen - navigator should always match board',
        );
        return;
      }

      // Navigator is in sync, apply move through it
      _releaseLog('🎯 MANUAL MOVE FALLBACK: Navigator in sync, applying move');
      const pointerEquality = ListEquality<int>();
      final boardPointer = currentState.analysisState.movePointer;
      if (!pointerEquality.equals(navigatorState.movePointer, boardPointer)) {
        _analysisNavigator?.goToMovePointerUnchecked(boardPointer);
      }
      _analysisNavigator?.makeOrGoToMove(move.uci);

      // Sync state after navigation
      final updatedState = ref.read(chessGameNavigatorProvider(_analysisGame!));
      _syncAnalysisFromNavigator(updatedState);

      HapticFeedback.lightImpact();
      return;
    } catch (e) {
      _releaseLog('🎯 MANUAL MOVE FALLBACK: ERROR - $e');
      return;
    }
  }

  void _ensureNavigatorPointerSynced([ChessMovePointer? pointerOverride]) {
    if (_analysisNavigator == null || _analysisGame == null) {
      return;
    }
    final currentState = state.value;
    if (currentState == null) {
      return;
    }
    final targetPointer =
        pointerOverride ?? currentState.analysisState.movePointer;
    final navigatorState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    const pointerEquality = ListEquality<int>();
    if (!pointerEquality.equals(navigatorState.movePointer, targetPointer)) {
      _analysisNavigator!.goToMovePointerUnchecked(
        List<Number>.of(targetPointer),
      );
    }
  }

  // chessground v10 handles promotion selection inside the board widget; the
  // resolved move arrives through [onAnalysisMove]. The old
  // `onAnalysisPromotionSelection` callback (and its navigator/manual apply
  // plumbing) is therefore gone — programmatic promotions (PV/variant playback)
  // set `analysisState.promotionMove`, which the board mirrors onto
  // `ChessboardController.pendingPromotion` to show the selector.

  /// Clears a pending programmatic promotion when the in-board promotion
  /// selector closes without a move (the user dismissed it). Guarded so it only
  /// writes when there is something to clear — making it a safe no-op when
  /// called from the board's `didUpdateWidget`-time controller sync.
  void onAnalysisPromotionDismissed() {
    final currentState = state.value;
    if (currentState == null) return;
    if (currentState.analysisState.promotionMove == null) return;
    state = AsyncValue.data(
      currentState.copyWith(
        analysisState: currentState.analysisState.copyWith(promotionMove: null),
      ),
    );
  }

  /// Navigate forward in analysis mode (through main line when no variant selected)
  void analysisStepForward() {
    _releaseLog('🎯 ANALYSIS STEP FORWARD called');

    final currentState = state.value;
    if (currentState == null) return;

    // If preview mode is active, navigate within preview instead of exiting
    if (currentState.isPvPreviewActive) {
      _releaseLog(
        '🎯 ANALYSIS STEP FORWARD: Preview mode active, navigating in preview',
      );
      final currentNavIndex = currentState.lockedPvNavigationIndex ?? -1;
      final pvLength = currentState.lockedPvLine?.moves.length ?? 0;
      if (pvLength == 0) {
        return;
      }
      final nextIndex = currentNavIndex < 0 ? 0 : currentNavIndex + 1;
      if (nextIndex < pvLength) {
        _navigateToLockedPvIndex(nextIndex);
      }
      return;
    }

    _exitPvPreviewIfActive();

    // Re-read state after exiting preview as it may have changed
    final freshState = state.value;
    if (freshState == null || freshState.isAnalysisMode != true) {
      _releaseLog(
        '🎯 ANALYSIS STEP FORWARD: Not in analysis mode after preview exit',
      );
      return;
    }

    if (_analysisGame == null || _analysisNavigator == null) {
      _releaseLog('🎯 ANALYSIS STEP FORWARD: ERROR - Navigator unavailable');
      return;
    }

    // DEFENSIVE: Verify we can actually move forward before proceeding.
    // Tapping quickly beyond the end should be a NO-OP to avoid disrupting ongoing evaluations.
    if (!_canAnalysisNavigatorMoveForward()) {
      _releaseLog('🎯 ANALYSIS STEP FORWARD: Already at the end, bailing out');
      return;
    }

    if (freshState.selectedVariantIndex != null ||
        freshState.variantMovePointer.isNotEmpty) {
      state = AsyncValue.data(_clearVariantSelection(freshState));
    }

    // Reset cancellation flag before navigation to ensure evaluation happens
    _cancelEvaluation = false;

    final navigatorState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    _releaseLog(
      '🎯 ANALYSIS STEP FORWARD: Current movePointer=${navigatorState.movePointer}',
    );
    _releaseLog(
      '🎯 ANALYSIS STEP FORWARD: Current FEN=${navigatorState.currentFen}',
    );
    _releaseLog('🎯 ANALYSIS STEP FORWARD: Calling goToNextMove on navigator');
    _analysisNavigator?.goToNextMove();

    // Manually sync state after navigation to ensure board updates immediately.
    // The ref.listen callback may not fire synchronously, causing the notation to update
    // (it watches navigator directly) while the board state lags behind.
    final updatedState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    _syncAnalysisFromNavigator(updatedState);
  }

  /// Navigate backward in analysis mode (through main line when no variant selected)
  void analysisStepBackward() {
    _releaseLog('🎯 ANALYSIS STEP BACKWARD called');

    final currentState = state.value;
    if (currentState == null) return;

    // If preview mode is active, navigate within preview instead of exiting
    if (currentState.isPvPreviewActive) {
      _releaseLog(
        '🎯 ANALYSIS STEP BACKWARD: Preview mode active, navigating in preview',
      );
      final currentNavIndex = currentState.lockedPvNavigationIndex ?? -1;
      if (currentNavIndex > 0) {
        _navigateToLockedPvIndex(currentNavIndex - 1);
      } else if (currentNavIndex == -1) {
        _navigateToLockedPvIndex(0);
      }
      return;
    }

    _exitPvPreviewIfActive();

    // Re-read state after exiting preview as it may have changed
    final freshState = state.value;
    if (freshState == null || freshState.isAnalysisMode != true) {
      _releaseLog(
        '🎯 ANALYSIS STEP BACKWARD: Not in analysis mode after preview exit',
      );
      return;
    }

    if (_analysisGame == null || _analysisNavigator == null) {
      _releaseLog('🎯 ANALYSIS STEP BACKWARD: ERROR - Navigator unavailable');
      return;
    }

    // DEFENSIVE: Verify we can actually move backward before proceeding.
    // Tapping quickly beyond the start should be a NO-OP to avoid disrupting ongoing evaluations.
    if (!_canAnalysisNavigatorMoveBackward()) {
      _releaseLog(
        '🎯 ANALYSIS STEP BACKWARD: Already at the beginning, bailing out',
      );
      return;
    }

    if (freshState.selectedVariantIndex != null ||
        freshState.variantMovePointer.isNotEmpty) {
      state = AsyncValue.data(_clearVariantSelection(freshState));
    }

    // Reset cancellation flag before navigation to ensure evaluation happens
    _cancelEvaluation = false;
    // User manually navigated backwards
    final navigatorState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    _releaseLog(
      '🎯 ANALYSIS STEP BACKWARD: Current movePointer=${navigatorState.movePointer}',
    );
    _releaseLog(
      '🎯 ANALYSIS STEP BACKWARD: Current FEN=${navigatorState.currentFen}',
    );
    _releaseLog(
      '🎯 ANALYSIS STEP BACKWARD: Calling goToPreviousMove on navigator',
    );
    _analysisNavigator?.goToPreviousMove();

    // Manually sync state after navigation to ensure board updates immediately.
    // The ref.listen callback may not fire synchronously, causing the notation to update
    // (it watches navigator directly) while the board state lags behind.
    final updatedState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    _syncAnalysisFromNavigator(updatedState);
  }

  void _cancelQueuedNavigationForJump() {
    for (final request in _navigationQueue) {
      if (!request.completer.isCompleted) request.completer.complete();
    }
    _navigationQueue.clear();
  }

  void jumpToStart() {
    _releaseLog('🎯 JUMP TO START called');
    stopLongPress();
    _cancelQueuedNavigationForJump();
    _exitPvPreviewIfActive();
    // User manually navigated to start
    final currentState = state.value;
    if (currentState == null) return;

    if (currentState.isAnalysisMode) {
      // Holds are absolute game navigation, even with an engine line selected
      // or a saved notation variation active. Never insert suggested moves.
      goToMovePointer(const []);
    } else {
      goToMove(-1);
    }
  }

  void jumpToEnd() {
    _releaseLog('🎯 JUMP TO END called');
    stopLongPress();
    _cancelQueuedNavigationForJump();
    _exitPvPreviewIfActive();
    final currentState = state.value;
    if (currentState == null) return;

    if (currentState.isAnalysisMode) {
      final navigator = navigatorStateSnapshot();
      if (navigator == null) return;
      // goToTail follows the current variation; the hold contract is the
      // game's last available mainline move, not the engine or variation tail.
      final mainline = navigator.game.mainline;
      goToMovePointer(mainline.isEmpty ? const [] : [mainline.length - 1]);
    } else {
      // Non-analysis mode — resume auto-following live moves
      _isFollowingLive = true;
      goToMove(currentState.allMoves.length - 1);
    }
  }

  void resetGame() {
    _exitPvPreviewIfActive();
    _isFollowingLive = false;
    if (state.value?.isAnalysisMode == true) {
      _analysisNavigator?.goToHead();

      // Sync state after navigation
      if (_analysisGame != null) {
        final updatedState = ref.read(
          chessGameNavigatorProvider(_analysisGame!),
        );
        _syncAnalysisFromNavigator(updatedState);
      }
    } else {
      jumpToStart();
    }
  }

  void flipBoard() {
    final currentState = state.value;
    if (currentState == null) return;
    final newValue = !currentState.isBoardFlipped;

    // Update local state
    state = AsyncValue.data(currentState.copyWith(isBoardFlipped: newValue));

    // Sync to global provider so other boards stay flipped during swiping
    ref.read(activeBoardFlippedProvider.notifier).state = newValue;

    _scheduleAutoSave();
  }

  void updatePlayerName({required bool isWhite, required String newName}) {
    final currentState = state.value;
    if (currentState == null) return;
    final updatedGame = isWhite
            ? currentState.game.copyWith(
            whitePlayer: currentState.game.whitePlayer.copyWith(name: newName),
            )
            : currentState.game.copyWith(
            blackPlayer: currentState.game.blackPlayer.copyWith(name: newName),
            );
    state = AsyncValue.data(currentState.copyWith(game: updatedGame));
  }

  /// Whether Toby replaces Stockfish as this board's engine. Never in Both:
  /// Stockfish runs here and Toby reads beside it. Choosing Both keeps the
  /// earlier engine choice underneath, so a Toby reader who picks Both still
  /// has [EngineSettings.usesToby]. Both used to count only on broadcast
  /// rows, so a game opened from a player profile (TWIC rows), Likes, the
  /// Library, search or a collection ran Toby alone or Stockfish alone.
  bool _usesToby(EngineSettings? settings, bool entitled) =>
      entitled &&
      (settings?.usesToby ?? false) &&
      !(settings?.wantsBothEngines ?? false);

  bool get usesTobyOnBoard => _usesToby(
    ref.read(engineSettingsProviderNew).valueOrNull,
    ref.read(tobyReaderHasPremiumProvider),
  );

  void _onPrimaryEngineChanged() {
    _clearPrimaryEngineResults();
    if (index == ref.read(currentlyVisiblePageIndexProvider)) {
      _evaluationTimer?.cancel();
      _cancelEvaluation = false;
      unawaited(_evaluatePosition(force: true, forceRestart: true));
    }
  }

  void _clearPrimaryEngineResults() {
    _tobyCompleteKey = null;
    // Invalidate in-flight work before clearing the displayed snapshot.
    _clearActiveEvalState();
    _activeEvalRequestId = ++_evalRequestCounter;
    if (state.valueOrNull?.lockedPvLine?.evalLabel != null)
      _exitPvPreviewIfActive();
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        principalVariations: const [],
        principalVariationsBaseFen: null,
        tobyPosition: null,
        evaluation: null,
        mate: null,
        shapes: const ISet<Shape>.empty(),
        selectedVariantIndex: null,
        variantBaseFen: null,
        variantMovePointer: const [],
      ),
    );
    if (usesTobyOnBoard) {
      unawaited(
        StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId),
      );
    }
  }

  void togglePlayPause() {
    final currentState = state.value;
    if (currentState == null) return;
    state = AsyncValue.data(
      currentState.copyWith(isPlaying: !currentState.isPlaying),
    );
  }

  void pauseGame() {
    final currentState = state.value;
    if (currentState == null || !currentState.isPlaying) return;
    state = AsyncValue.data(currentState.copyWith(isPlaying: false));
  }

  Future<void> onBecameInvisible() async {
    _evaluationTimer?.cancel();
    _cancelEvaluation = true;
    _cancelEvalWatchdog(resetPending: true);
    _clearActiveEvalState();
    // Cancel only THIS provider's Stockfish jobs, not all jobs globally
    await StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId);
    // Do NOT reset _cancelEvaluation here — keep it true so async retry
    // callbacks (.then, Future.microtask) that fire after cancellation see
    // the flag and bail out. onBecameVisible() resets it when the board
    // is actually visible again.
  }

  Future<void> onBecameVisible({bool force = true}) async {
    _evaluationTimer?.cancel();

    final stockfish = StockfishSingleton();
    final currentState = state.value;
    final currentPosition = currentState?.isAnalysisMode == true
            ? currentState!.analysisState.position
            : currentState?.position;
    final currentFen = currentPosition?.fen;
    final activeFen = currentFen == null
            ? null
            : (currentState?.isThreatsMode == true
                ? _getThreatFen(currentFen)
                : currentFen);
    final activeCacheKey = activeFen == null
            ? null
            : _fenCacheKey(activeFen, multiPV: _currentMultiPvSetting());
    final alreadyEvaluatingCurrentFen =
        !force &&
        currentState != null &&
        currentState.isEvaluating &&
        activeCacheKey != null &&
        _activeEvalRequestId != null &&
        _activeEvalKey == activeCacheKey;

    // If an evaluation is already active for the currently visible FEN,
    // avoid cancelling and restarting it. This prevents depth jitter/resets
    // from duplicate visibility callbacks.
    if (alreadyEvaluatingCurrentFen && !stockfish.requiresRecovery) {
      _cancelEvaluation = false;
      // A running Toby read is not watched (see _evaluateWithToby).
      if (activeFen != null && _tobyDone == null) {
        _registerPendingEvaluation(activeFen);
      }
      return;
    }

    // Cancel only THIS provider's stale jobs before starting new evaluation
    await stockfish.cancelEvaluationsForOwner(_stockfishOwnerId);

    // Recover engine when lifecycle transitions leave it in a bad state.
    // Do NOT await: engine dispose+reinit is heavy native work, and this runs on
    // the resume path. Awaiting it here stalls foregrounding. Kick it off in the
    // background; the cloud-first cascade serves evals until the engine is back,
    // and the eval retry circuit-breaker prevents any stuck-engine loop.
    if (stockfish.requiresRecovery) {
      _releaseLog(
        '🔧 LIFECYCLE: Recovering Stockfish in background (state: ${stockfish.engineStateDebug})',
      );
      unawaited(() async {
        try {
          await stockfish.forceRecovery();
        } catch (e) {
          _releaseLog('⚠️ LIFECYCLE: Stockfish recovery failed: $e');
        }
      }());
    }

    _cancelEvaluation = false;
    _cancelEvalWatchdog(resetPending: true);
    _clearActiveEvalState();
    _updateEvaluation(force: force);
  }

  String _getSamplePgnData() {
    return '''
[Event "Round 3: Binks, Michael - Hardman, Michael J"]
[Site "?"]
[Date "????.??.??"]
[Round "3.3"]
[White "Binks, Michael"]
[Black "Hardman, Michael J"]
[Result "0-1"]
[WhiteElo "1894"]
[WhiteFideId "1800957"]
[BlackElo "2057"]
[BlackFideId "409324"]
[Variant "Standard"]
[ECO "A55"]
[Opening "Old Indian Defense: Normal Variation"]

1. d4 d6 2. Nf3 Nf6 3. c4 Nbd7 4. Nc3 e5 5. e4 c6 6. Be2 Be7 7. O-O Qc7 8. h3 O-O 9. Be3 Re8 10. Rc1 exd4 11. Nxd4 Nc5 12. Qc2 a5 13. f4 Bf8 14. Bf3 g6 15. Nde2 Ncxe4 16. Nxe4 Nxe4 17. Bxe4 Qe7 18. Ng3 d5 19. cxd5 cxd5 20. Bxd5 Qxe3+ 21. Qf2 Qxf2+ 22. Kxf2 Be6 23. Bxe6 Rxe6 24. Rfd1 b6 25. Kf3 Rae8 26. Rc4 Re3+ 27. Kf2 Bc5 28. Rxc5 bxc5 29. Rc1 Rd3 30. Rc2 Kg7 31. Nf1 Re4 32. g3 Rb4 33. b3 a4 34. Rxc5 axb3 35. axb3 Rbxb3 36. Rc2 h5 37. h4 Rf3+ 38. Kg2 Rfc3 39. Re2 Rc5 40. Kf2 Rcb5 41. Re8 Rb2+ 42. Kf3 R5b3+ 43. Ne3 Ra2 44. Re7 Rbb2 45. g4 hxg4+ 46. Nxg4 Ra3+ 47. Ne3 Kf8 48. Re4 f6 49. Kg3 Kf7 50. Kf3 Rh2 51. Kg3 Rh1 52. Kg2 Rxh4 53. Nd5 Ra7 0-1
''';
  }

  String _buildFenFallbackPgn(String rawFen) {
    final safeFen = rawFen.trim();
    String sanitize(String value) => value.replaceAll('"', "'");
    final whiteName = sanitize(game.whitePlayer.name);
    final blackName = sanitize(game.blackPlayer.name);
    final eventName = sanitize(game.roundSlug ?? game.roundId);
    final siteName = sanitize(game.tourSlug ?? game.tourId);

    return '''
[Event "$eventName"]
[Site "$siteName"]
[White "$whiteName"]
[Black "$blackName"]
[SetUp "1"]
[FEN "$safeFen"]

*
''';
  }

  Future<List<AnalysisLine>> _buildPrincipalVariations(
    String fen,
    List<Pv> pvs,
  ) async {
    if (pvs.isEmpty) {
      _releaseLog('⚠️ BUILD PV: Empty PVs list provided');
      return const [];
    }

    // Filter out PVs with empty or invalid moves BEFORE validation
    // This prevents cloud cache pollution from breaking the entire cascade
    final validPvs = pvs.where((pv) => pv.moves.trim().isNotEmpty).toList();
    if (validPvs.isEmpty) {
      _releaseLog(
        '⚠️ BUILD PV: All PVs have empty moves - likely stale cloud cache',
      );
      return const [];
    }

    // TEMPO-01-COMMENT
    // _releaseLog(
    //   '🎯 BUILD PV: Starting with ${validPvs.length} valid PVs (filtered ${pvs.length - validPvs.length} empty) for $fen',
    // );

    // OPTIMIZATION: Skip validation check - worker will filter out invalid moves
    // The validation was making PV cards load slowly by doing upfront position creation
    // If worker returns empty, we'll handle it gracefully below
    final limitedPvs = validPvs;
    final payload = {
      'fen': fen,
      'pvs': limitedPvs
              .map(
                (pv) => {
                  'moves': pv.moves,
                  'cp': pv.cp,
                  'isMate': pv.isMate,
                  'mate': pv.mate,
                  'whitePerspective': pv.whitePerspective,
                },
              )
              .toList(),
    };

    // Run analysis on main thread - the calculation is lightweight
    final workerResult = _analysisLinesWorker(payload);
    if (workerResult.isEmpty) {
      _releaseLog('❌ BUILD PV: Analysis returned empty result');
      return const [];
    }

    final lines = <AnalysisLine>[];
    for (final entry in workerResult) {
      final uciMoves = (entry['uci'] as List<dynamic>? ?? const [])
          .cast<String>();
      final sanMoves = (entry['san'] as List<dynamic>? ?? const [])
          .cast<String>();
      final bool isMate = entry['isMate'] == true;
      final mateValue = entry['mate'];
      final cpValue = entry['cp'];
      final bool whitePerspective = entry['whitePerspective'] == true;

      // Parse UCI → Move directly; the worker already validated every move
      // via position.makeSan(), so skip the expensive position.play() loop.
      final moves = <Move>[];
      var valid = true;

      for (final uci in uciMoves) {
        if (uci.isEmpty) continue;
        final parsedMove = Move.parse(uci);
        if (parsedMove == null) {
          valid = false;
          break;
        }
        moves.add(parsedMove);
      }

      if (!valid || moves.isEmpty) continue;

      double? evaluation;
      int? mate;

      if (isMate) {
        mate = mateValue is int
                ? mateValue
                : int.tryParse(mateValue?.toString() ?? '');
        mate = _normalizeMateForPerspective(
          mate,
          fen,
          whitePerspective: whitePerspective,
        );
      } else {
        final cp = cpValue is int
                ? cpValue
                : int.tryParse(cpValue?.toString() ?? '0') ?? 0;
        evaluation = _normalizeEvaluationForPerspective(
          cp / 100.0,
          fen,
          whitePerspective: whitePerspective,
        );
      }

      lines.add(
        AnalysisLine(
          moves: moves,
          sanMoves: sanMoves,
          evaluation: evaluation,
          mate: mate,
        ),
      );
    }

    // TEMPO-01-COMMENT
    // _releaseLog(
    //   '🎯 BUILD PV: Successfully built ${lines.length} analysis lines',
    // );
    if (lines.isEmpty) {
      _releaseLog(
        '❌ BUILD PV: No valid lines could be built from ${workerResult.length} worker results',
      );
    }

    // Return actual variations without padding
    // UI will handle displaying 1-3 PV cards dynamically
    // TEMPO-01-COMMENT
    // _releaseLog(
    //   '✅ BUILD PV: Returning ${lines.length} principal variations (no padding)',
    // );

    return lines;
  }

  List<AnalysisLine> _mergePvProgress(
    List<AnalysisLine> previous,
    List<AnalysisLine> incoming, {
    String? previousBaseFen,
    String? currentBoardFen,
  }) {
    // When callers know the board FEN, never re-attach previous half-move /
    // opposite-side lines into the merge (regression: stale white lines on
    // black-to-move after cascade race or incomplete clear).
    if (currentBoardFen != null) {
      return mergeBoardPvProgressForPosition(
        previous: previous,
        incoming: incoming,
        previousBaseFen: previousBaseFen,
        currentBoardFen: currentBoardFen,
        normalizeFen: _normalizeFen,
      );
    }
    return mergeBoardPvProgress(previous, incoming);
  }

  /// True when this eval request still owns the UI and the board FEN matches
  /// [expectedBoardFen] (including side to move). Stale cascade frames after a
  /// half-move must not paint opposite-side PVs.
  bool _evalApplyStillValid({
    required int currentRequestId,
    required String expectedBoardFen,
  }) {
    if (!mounted || _cancelEvaluation) return false;
    if (_activeEvalRequestId != null &&
        _activeEvalRequestId != currentRequestId) {
      return false;
    }
    final snapshot = state.value;
    if (snapshot == null) return false;
    final pos = snapshot.isAnalysisMode
            ? snapshot.analysisState.position
            : snapshot.position;
    final currentFen = pos?.fen;
    if (currentFen == null) return false;
    return _normalizeFen(currentFen) == _normalizeFen(expectedBoardFen);
  }

  /// Legal-move count for MultiPV completeness (caps target width).
  int? _maxLegalLinesForPosition(Position? position) {
    if (position == null || position.isGameOver) return 0;
    var count = 0;
    final turn = position.turn;
    for (final from in Square.values) {
      final piece = position.board.pieceAt(from);
      if (piece == null || piece.color != turn) continue;
      count += position.legalMovesOf(from).size;
      // MultiPV is at most 5; no need to census past that.
      if (count >= 5) return count;
    }
    return count;
  }

  int? _maxLegalLinesForCurrentState(ChessBoardStateNew state) {
    final position = state.isAnalysisMode
        ? state.analysisState.position
        : state.position;
    return _maxLegalLinesForPosition(position);
  }

  ChessGameNavigator? get _analysisNavigator => _analysisGame == null
          ? null
          : ref.read(chessGameNavigatorProvider(_analysisGame!).notifier);

  bool _canAnalysisNavigatorMoveForward() {
    if (_analysisGame == null) return false;
    final navigatorState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    return navigatorState.canGoForward;
  }

  bool _canAnalysisNavigatorMoveBackward() {
    if (_analysisGame == null) return false;
    final navigatorState = ref.read(chessGameNavigatorProvider(_analysisGame!));
    return navigatorState.canGoBackward;
  }

  void _exitPvPreviewIfActive() {
    if (_pvPreviewSnapshot == null && state.value?.isPvPreviewActive != true) {
      return;
    }
    _pvPreviewEvaluationGeneration++;
    final currentState = state.value;
    if (currentState == null) {
      _pvPreviewSnapshot = null;
      return;
    }
    final snapshot = _pvPreviewSnapshot ?? currentState;
    _pvPreviewSnapshot = null;

    state = AsyncValue.data(
      currentState.copyWith(
        analysisState: snapshot.analysisState,
        evaluation: snapshot.evaluation,
        mate: snapshot.mate,
        shapes: snapshot.shapes,
        isPvPreviewActive: false,
        pvPreviewVariantIndex: null,
        pvPreviewMoveIndex: null,
        lockedPvLine: null,
        lockedPvMergedMoves: null,
        lockedPvMergedMoveObjects: null,
        lockedPvMergedPositions: null,
        lockedPvBaseMoveCount: null,
        lockedPvNavigationIndex: null,
        // Engine was stopped on preview entry — resume with progress.
        isEvaluating: true,
      ),
    );

    // The engine is stopped while previewing, so always resume on exit to
    // re-evaluate the restored position (the "position unchanged, keep the
    // background eval running" assumption no longer holds).
    _cancelEvaluation = false;
    _updateEvaluation(
      force: true,
      preserveCurrentPvs: true,
      preserveDepthProgress: true,
    );
  }

  bool _isEditingBlockedByPreview({String? reason}) {
    final currentState = state.value;
    if (currentState?.isPvPreviewActive == true) {
      final description = reason != null ? ' ($reason)' : '';
      _releaseLog(
        '🚫 PREVIEW BLOCK: Edit attempt while preview is active$description',
      );
      HapticFeedback.mediumImpact();
      return true;
    }
    return false;
  }

  void _playSoundForSan(String san) {
    // Check if sound is enabled in user settings
    final boardSettings = ref.read(boardSettingsProviderNew).valueOrNull;
    if (boardSettings?.soundEnabled != true) {
      return; // Sound disabled, skip playing
    }

    // Always the ordinary move sound. When this move is classified, the board
    // screen's audio listener has already announced it: that listener resolves
    // the class from the same badge the board draws, and it runs synchronously
    // on the state change that precedes every call here. A classification
    // sound wins over the ordinary one for the same move, so this call yields.
    // (Engine-line steps that never enter the game tree are never classified.)
    ClassificationSfx.playMove(san: san);
  }

  bool _ensureVariantSelection() {
    final currentState = state.value;
    if (currentState == null || !currentState.isAnalysisMode) {
      return false;
    }
    if (currentState.principalVariations.isEmpty) {
      return false;
    }
    if (currentState.selectedVariantIndex != null) {
      return true;
    }
    selectVariant(0);
    return true;
  }

  /// Validates if variant navigation is safe from the current position
  /// Returns false if the variant base FEN is stale or unreachable
  bool _isVariantNavigationValid(ChessBoardStateNew state) {
    if (state.variantBaseFen == null) {
      _releaseLog('🎯 VARIANT VALIDATION: No variant base FEN');
      return false;
    }
    if (state.selectedVariantIndex == null) {
      _releaseLog('🎯 VARIANT VALIDATION: No variant selected');
      return false;
    }
    if (state.selectedVariantIndex! >= state.principalVariations.length) {
      _releaseLog('🎯 VARIANT VALIDATION: Invalid variant index');
      return false;
    }

    final currentFen = state.analysisState.position.fen;
    final baseFen = state.variantBaseFen!;

    // Compare first 3 FEN components (position, turn, castling)
    final currentParts = currentFen.split(' ').take(3).join(' ');
    final baseParts = baseFen.split(' ').take(3).join(' ');

    // If we're at the base position, it's valid
    if (currentParts == baseParts) {
      _releaseLog('🎯 VARIANT VALIDATION: At base position - VALID');
      return true;
    }

    // If we've applied variant moves from base, verify the position is reachable
    if (state.variantMovePointer.isNotEmpty) {
      try {
        final selectedVariant =
            state.principalVariations[state.selectedVariantIndex!];
        final testPosition = _variantPositionFromBase(
          state,
          selectedVariant,
          state.variantMovePointer.length,
        );
        final matches =
            testPosition.fen.split(' ').take(3).join(' ') == currentParts;
        _releaseLog(
          '🎯 VARIANT VALIDATION: Position reachable from base - ${matches ? "VALID" : "INVALID"}',
        );
        return matches;
      } catch (e) {
        _releaseLog('🎯 VARIANT VALIDATION: ERROR calculating position: $e');
        return false;
      }
    }

    // If pointer is empty, we must be at the base position
    // If we're not at base and pointer is empty, the variant base is stale
    // This means PVs were recalculated for a new position
    _releaseLog(
      '🎯 VARIANT VALIDATION: Position mismatch with empty pointer - base FEN is stale, INVALID',
    );
    return false;
  }

  ChessBoardStateNew _clearVariantSelection(ChessBoardStateNew stateToUpdate) {
    _resumeVariantAutoPlay = false;
    if (stateToUpdate.selectedVariantIndex == null &&
        stateToUpdate.variantMovePointer.isEmpty &&
        stateToUpdate.variantBaseFen == null) {
      return stateToUpdate;
    }

    return stateToUpdate.copyWith(
      selectedVariantIndex: null,
      variantMovePointer: const [],
      variantBaseFen: null,
      variantBaseMovePointer: null,
      variantBaseLastMove: null,
      variantBaseMoveIndex: null,
    );
  }

  ChessBoardStateNew _rebaseVariantAfterCommittedMove({
    required ChessBoardStateNew currentState,
    required int committedMoveIndex,
    required Position positionAfterMove,
    required Move committedMove,
  }) {
    final selectedIndex = currentState.selectedVariantIndex;
    if (selectedIndex == null ||
        selectedIndex >= currentState.principalVariations.length) {
      return _clearVariantSelection(
        currentState.copyWith(
          principalVariations: const [],
          principalVariationsBaseFen: positionAfterMove.fen,
          analysisState: currentState.analysisState.copyWith(
            suggestionLines: const [],
            position: positionAfterMove,
            lastMove: committedMove,
            validMoves: makeLegalMoves(positionAfterMove),
            currentMoveIndex: currentState.analysisState.currentMoveIndex + 1,
          ),
        ),
      );
    }

    final variant = currentState.principalVariations[selectedIndex];
    final continuationStart = committedMoveIndex + 1;
    if (continuationStart >= variant.moves.length) {
      return _clearVariantSelection(
        currentState.copyWith(
          principalVariations: const [],
          principalVariationsBaseFen: positionAfterMove.fen,
          analysisState: currentState.analysisState.copyWith(
            suggestionLines: const [],
            position: positionAfterMove,
            lastMove: committedMove,
            validMoves: makeLegalMoves(positionAfterMove),
            currentMoveIndex: currentState.analysisState.currentMoveIndex + 1,
          ),
        ),
      );
    }

    final trimmedVariant = variant.copyWith(
      moves: variant.moves.sublist(continuationStart),
      sanMoves: variant.sanMoves.sublist(continuationStart),
    );
    final rebasedLines = <AnalysisLine>[trimmedVariant];
    final arrowShapes = _maybeSuppressShapes(
      currentState,
      _getAllVariantArrowShapes(
        rebasedLines,
        0,
        isThreatsMode: currentState.isThreatsMode,
      ),
    );

    final updatedAnalysis = currentState.analysisState.copyWith(
      position: positionAfterMove,
      lastMove: committedMove,
      validMoves: makeLegalMoves(positionAfterMove),
      currentMoveIndex: currentState.analysisState.currentMoveIndex + 1,
      suggestionLines: rebasedLines,
    );

    return currentState.copyWith(
      principalVariations: rebasedLines,
      principalVariationsBaseFen: positionAfterMove.fen,
      analysisState: updatedAnalysis,
      // This trimmed continuation bridges the UI until the new position's
      // configured MultiPV search completes; it is not a complete result.
      isEvaluating: true,
      selectedVariantIndex: 0,
      variantMovePointer: const [],
      variantBaseFen: positionAfterMove.fen,
      variantBaseMovePointer: currentState.analysisState.movePointer,
      variantBaseLastMove: committedMove,
      variantBaseMoveIndex: currentState.analysisState.currentMoveIndex + 1,
      shapes: arrowShapes,
    );
  }

  ChessBoardStateNew _setVariantProgress({
    required ChessBoardStateNew currentState,
    required Position currentPosition,
  }) {
    final selectedIndex = currentState.selectedVariantIndex;
    final baseFen = currentState.variantBaseFen;

    if (selectedIndex == null || baseFen == null) {
      return currentState;
    }

    if (selectedIndex >= currentState.principalVariations.length) {
      return _clearVariantSelection(currentState);
    }

    final variant = currentState.principalVariations[selectedIndex];
    if (variant.moves.isEmpty) {
      return _clearVariantSelection(currentState);
    }

    final progress = _calculateVariantProgress(
      baseFen,
      variant.moves,
      currentPosition.fen,
      isThreatsMode: currentState.isThreatsMode,
    );

    if (progress < 0) {
      return _clearVariantSelection(currentState);
    }

    final pointer = List<int>.generate(progress, (index) => index);
    return currentState.copyWith(variantMovePointer: pointer);
  }

  void _applyPrincipalVariationResults({
    required ChessBoardStateNew currentState,
    required Position currentPosition,
    required String baseFen,
    required ChessMovePointer? baseMovePointer,
    required List<AnalysisLine> pvLines,
  }) {
    final previousSelection = currentState.selectedVariantIndex;
    final previousBaseFen = currentState.variantBaseFen;
    final previousVariantPointer = currentState.variantMovePointer;
    final shouldResumeAutoPlay = _resumeVariantAutoPlay;

    // Validate PVs match the variant base FEN
    // BUT: Allow PV updates during extension (when pointer is empty and we're resuming)
    // Extension means we updated the base to current position and reset pointer to []
    final isExtensionUpdate =
        previousVariantPointer.isEmpty && shouldResumeAutoPlay;

    // Only reject (preserve the locked variant base) while the user is ACTIVELY
    // exploring a variant subline — i.e. variantMovePointer is non-empty. When a
    // variant is merely selected at its base and the board then advances on the
    // mainline, the pointer is empty: the board is now one (or more) plies past
    // the selection, so every freshly-evaluated cloud PV for the CURRENT position
    // would be rejected here and never applied. That dead-ends the eval, and the
    // failure/cancellation retry paths (_evaluatePosition force:true) then
    // re-fire forever → UI freeze. In the not-exploring case we fall through to
    // the logic below (≈"Not in variant exploration - safe to update base"),
    // which re-anchors variantBaseFen to the new position (or clears an invalid
    // selection) and applies the PVs.
    if (previousSelection != null &&
        previousBaseFen != null &&
        previousVariantPointer.isNotEmpty &&
        !isExtensionUpdate) {
      // Only validate if NOT an extension update
      final baseFenCompare = previousBaseFen.split(' ').take(3).join(' ');
      final pvFenCompare = baseFen.split(' ').take(3).join(' ');

      if (baseFenCompare != pvFenCompare) {
        _releaseLog('❌ PV APPLY: REJECTED - FEN mismatch');
        _releaseLog('   Current base: $baseFenCompare');
        _releaseLog('   PV from: $pvFenCompare');
        _releaseLog('   Lines: ${pvLines.length}');
        // Keep current state, don't apply these PVs
        return;
      }
      // TEMPO-01-COMMENT
      // _releaseLog(
      //   '✅ PV APPLY: FEN match confirmed, applying ${pvLines.length} lines',
      // );
    } else {
      // TEMPO-01-COMMENT
      // _releaseLog(
      //   '✅ PV APPLY: No validation needed (new selection or extension), applying ${pvLines.length} lines',
      // );
    }

    // Preserve evaluation, mate, and isEvaluating from currentState
    // The caller already set these values and we must NOT reset them
    var nextState = currentState.copyWith(
      principalVariations: pvLines,
      principalVariationsBaseFen: baseFen,
      analysisState: currentState.analysisState.copyWith(
        suggestionLines: pvLines,
      ),
      // Explicitly preserve evaluation state
      evaluation: currentState.evaluation,
      mate: currentState.mate,
      isEvaluating: currentState.isEvaluating,
    );

    // Check if we're in middle of variant exploration
    final bool inVariantExploration =
        previousSelection != null &&
        previousVariantPointer.isNotEmpty &&
        previousBaseFen != null;

    // Engine delivery populates suggestions, not a user selection. Explicit
    // PV preview/play/insert controls still select and preserve their line.
    if (previousSelection != null &&
        previousSelection < pvLines.length &&
        currentState.isAnalysisMode) {
      // Variant was already selected

      if (inVariantExploration) {
        // We're exploring a variant
        // Always keep the original locked base - even if current position changed
        // TEMPO-01-COMMENT
        // _releaseLog(
        //   '🎯 PV RESULTS: Preserving locked base FEN during variant exploration',
        // );
        final arrowShapes = _getAllVariantArrowShapes(
          pvLines,
          previousSelection,
          isThreatsMode: currentState.isThreatsMode,
        );
        nextState = nextState.copyWith(
          selectedVariantIndex: previousSelection,
          // Keep the ORIGINAL base FEN, don't update it!
          variantBaseFen: previousBaseFen,
          variantBaseMovePointer: currentState.variantBaseMovePointer,
          variantBaseLastMove: currentState.variantBaseLastMove,
          variantBaseMoveIndex: currentState.variantBaseMoveIndex,
          variantMovePointer: previousVariantPointer,
          shapes: _maybeSuppressShapes(nextState, arrowShapes),
        );
      } else {
        // Not in variant exploration - safe to update base
        // TEMPO-01-COMMENT
        // _releaseLog(
        //   '🎯 PV RESULTS: Not in variant exploration, updating base FEN',
        // );

        // Validate the selected variant is still valid for the new base
        // The variant index might be the same, but the actual variant is different now
        final newSelectedVariant = pvLines[previousSelection];
        bool variantIsValid = true;

        if (newSelectedVariant.moves.isNotEmpty) {
          try {
            // Try to apply the first move from the new base position
            final testPosition = Position.setupPosition(
              Rule.chess,
              Setup.parseFen(baseFen),
            );
            testPosition.play(newSelectedVariant.moves.first);
          } catch (e) {
            _releaseLog(
              '🎯 PV RESULTS: Selected variant no longer valid for new base position',
            );
            _releaseLog('   Old base: $previousBaseFen');
            _releaseLog('   New base: $baseFen');
            _releaseLog('   First move: ${newSelectedVariant.moves.first.uci}');
            variantIsValid = false;
          }
        }

        if (variantIsValid) {
          final arrowShapes = _getAllVariantArrowShapes(
            pvLines,
            previousSelection,
            isThreatsMode: currentState.isThreatsMode,
          );
          nextState = nextState.copyWith(
            selectedVariantIndex: previousSelection,
            variantBaseFen: baseFen,
            variantBaseMovePointer: baseMovePointer,
            variantBaseLastMove: currentState.analysisState.lastMove,
            variantBaseMoveIndex: currentState.analysisState.currentMoveIndex,
            variantMovePointer: const [],
            shapes: _maybeSuppressShapes(nextState, arrowShapes),
          );
        } else {
          // Variant is invalid, clear selection
          _releaseLog('🎯 PV RESULTS: Clearing invalid variant selection');
          nextState = _clearVariantSelection(nextState);
        }
      }
    } else {
      // No variant selected - but if in preview mode, still show PV arrows
      if (currentState.isPvPreviewActive && pvLines.isNotEmpty) {
        final arrowShapes = _getAllVariantArrowShapes(
          pvLines,
          0,
          isThreatsMode: currentState.isThreatsMode,
        );
        nextState = nextState.copyWith(
          shapes: _maybeSuppressShapes(nextState, arrowShapes),
        );
      } else {
        nextState = _clearVariantSelection(nextState);
      }
    }

    _resumeVariantAutoPlay = false;
    state = AsyncValue.data(nextState);

    // Auto-resume variant playback if we were waiting for extension
    if (shouldResumeAutoPlay &&
        nextState.selectedVariantIndex != null &&
        nextState.selectedVariantIndex! < pvLines.length) {
      final newVariant = pvLines[nextState.selectedVariantIndex!];

      _releaseLog(
        '🎯 AUTO-RESUME: Extension completed, newVariantLength=${newVariant.moves.length}',
      );

      // After extension, variantMovePointer was reset to []
      // and variantBaseFen was updated to current position
      // So we can start playing from index 0 of the new variant
      if (newVariant.moves.isNotEmpty) {
        _releaseLog(
          '🎯 AUTO-RESUME: New PVs available, resuming playback from new base',
        );
        // Use Future.microtask to avoid calling during build
        Future.microtask(() {
          if (mounted && state.value?.selectedVariantIndex != null) {
            playVariantMoveForward();
          }
        });
      } else {
        _releaseLog(
          '🎯 AUTO-RESUME: No moves in extended variant - game may be over',
        );
      }
    }
  }

  int _calculateVariantProgress(
    String baseFen,
    List<Move> moves,
    String currentFen, {
    bool isThreatsMode = false,
  }) {
    try {
      final effectiveBaseFen = isThreatsMode ? _getThreatFen(baseFen) : baseFen;
      final effectiveCurrentFen = isThreatsMode
          ? _getThreatFen(currentFen)
          : currentFen;

      var position = Position.setupPosition(
        Rule.chess,
        Setup.parseFen(effectiveBaseFen),
      );
      if (position.fen == effectiveCurrentFen) return 0;

      for (int i = 0; i < moves.length; i++) {
        position = position.play(moves[i]);
        if (position.fen == effectiveCurrentFen) {
          return i + 1;
        }
      }
    } catch (_) {
      return -1;
    }
    return -1;
  }

  Position _variantPositionFromBase(
    ChessBoardStateNew state,
    AnalysisLine variant,
    int movesToApply,
  ) {
    final baseFen = state.variantBaseFen ?? state.analysisState.position.fen;
    final effectiveBaseFen = state.isThreatsMode
        ? _getThreatFen(baseFen)
        : baseFen;
    var position = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(effectiveBaseFen),
    );

    for (int i = 0; i < movesToApply && i < variant.moves.length; i++) {
      position = position.play(variant.moves[i]);
    }

    return position;
  }

  Future<void> _evaluatePosition({
    bool force = false,
    bool forceRestart = false,
    bool preserveCurrentPvs = false,
    bool preserveDepthProgress = false,
    bool skipPvUpdates = false,
    bool allowPvUpdatesDuringPreview = false,
  }) async {
    int? requestId;
    String? lastEvaluatedFen;
    try {
      final initialState = state.value;
      if (initialState == null || initialState.isLoadingMoves) {
        // Clear evaluating state on early return
        if (initialState != null && initialState.isEvaluating) {
          state = AsyncValue.data(initialState.copyWith(isEvaluating: false));
        }
        return;
      }

      final previewActive = initialState.isPvPreviewActive;
      final effectiveSkipPv =
          skipPvUpdates || (previewActive && !allowPvUpdatesDuringPreview);
      final currentFenForState = initialState.isAnalysisMode
              ? initialState.analysisState.position.fen
              : initialState.position?.fen;
      final sameFenAsActiveEval =
          currentFenForState != null &&
          _activeEvalKey != null &&
          _fenCacheKey(
                initialState.isThreatsMode
                    ? _getThreatFen(currentFenForState)
                    : currentFenForState,
                multiPV: _currentMultiPvSetting(),
              ) ==
              _activeEvalKey;
      final keepPvs =
          preserveCurrentPvs ||
          effectiveSkipPv ||
          (sameFenAsActiveEval && initialState.principalVariations.isNotEmpty);
      final keepDepth =
          preserveDepthProgress ||
          previewActive ||
          (sameFenAsActiveEval && initialState.isEvaluating);

      // Skip evaluation entirely if this is not the currently visible game
      // This prevents resource-intensive Stockfish analysis from running for off-screen games
      final currentVisiblePage = ref.read(currentlyVisiblePageIndexProvider);
      if (index != currentVisiblePage && !force && !forceRestart) {
        _releaseLog(
          '🚫 EVAL: Skipping evaluation for non-visible game (page $index, visible: $currentVisiblePage)',
        );
        // Clear evaluating state if it was set
        if (initialState.isEvaluating) {
          state = AsyncValue.data(initialState.copyWith(isEvaluating: false));
        }
        return;
      }

      final Position? currentPosition = initialState.isAnalysisMode
              ? initialState.analysisState.position
              : initialState.position;
      final fen = currentPosition?.fen;
      if (fen == null) {
        // Clear evaluating state on early return
        state = AsyncValue.data(initialState.copyWith(isEvaluating: false));
        return;
      }

      // In threats mode, analyze from opponent's perspective
      final isThreatsMode = initialState.isThreatsMode;
      final fenToAnalyze = boardEvalAnalysisFen(
        fen,
        isThreatsMode: isThreatsMode,
      );
      final Position positionForAnalysis = isThreatsMode
              ? Position.setupPosition(Rule.chess, Setup.parseFen(fenToAnalyze))
              : currentPosition!;

      if (isThreatsMode) {
        _releaseLog(
          '🎯 THREATS MODE: Analyzing opponent threats for position: $fen',
        );
        _releaseLog('   Threat FEN: $fenToAnalyze');
      }

      lastEvaluatedFen = fen;

      // Single source of truth: user engine settings → Stockfish job profile.
      // Never re-derive multiPV / movetime / maxDepth with local caps here.
      final engineSettingsAsync = ref.read(boardEngineSettingsProvider);
      final engineSettings = engineSettingsAsync.value;
      final effectiveEngineSettings = engineSettings ?? const EngineSettings();
      final boardProfile = effectiveEngineSettings.resolveBoardSearchProfile();
      final configuredMultiPV = boardProfile.multiPv;
      final combinedSearchDuration = boardProfile.searchDuration;
      final combinedMaxDepth = boardProfile.maxDepth;

      // Board depth is never capped for the report. Pre-game-analysis stability:
      // the viewed position always uses full user engine settings. The report
      // waits for handoff/idle and runs only as a low-priority Stockfish job.

      // Generate cache key with multiPV count to avoid wrong PV count collisions
      final cacheKey = _fenCacheKey(fenToAnalyze, multiPV: configuredMultiPV);

      final depthTracker = ref.read(engineDepthTrackerProvider.notifier);

      if (currentPosition!.isGameOver) {
        final bool isCheckmate = currentPosition.isCheckmate;
        _releaseLog(
          '🎯 EVAL: Position is game over (${isCheckmate ? "checkmate" : "draw"}), stopping evaluation',
        );
        depthTracker.clear(
          EngineComponent.evaluationGauge,
          reason: 'game over',
        );
        depthTracker.clear(
          EngineComponent.principalVariation,
          reason: 'game over',
        );
        depthTracker.clear(EngineComponent.cascadeEval, reason: 'game over');

        double? evaluation;
        int? mate;

        if (isCheckmate) {
          evaluation = currentPosition.turn == Side.white ? -100.0 : 100.0;
          mate = 0;
        } else {
          evaluation = 0.0;
          mate = null;
        }

        state = AsyncValue.data(
          initialState.copyWith(
            evaluation: evaluation,
            mate: mate,
            isEvaluating: false,
            principalVariations: const [],
            principalVariationsBaseFen: null,
          ),
        );
        return;
      }

      // NOTE: cacheKey is now defined above (after getting configuredMultiPV)

      CloudEval? primaryEval;
      double? evaluation;
      List<AnalysisLine> pvLines = const [];

      // OPTIMIZATION: Skip recently failed evaluations (avoid hammering engine)
      final lastFailure = _failedEvalTimestamps[cacheKey];
      if (!force &&
          !forceRestart &&
          lastFailure != null &&
          DateTime.now().difference(lastFailure) < const Duration(seconds: 3)) {
        _releaseLog('⚠️ EVAL: Skipping (recent failure < 3s ago)');
        state = AsyncValue.data(
          initialState.copyWith(
            isEvaluating: false,
            evaluation: initialState.evaluation ?? 0.0,
            principalVariations: const [],
            principalVariationsBaseFen: null,
          ),
        );
        return;
      }

      // Same-FEN restart policy: coalesce in-flight and skip complete results
      // even when [force] is true (visible-page / navigation). Only
      // [forceRestart] (settings, threats, stalled watchdog) may bypass.
      final activeRequestIsStale =
          _activeEvalStartTime != null &&
          DateTime.now().difference(_activeEvalStartTime!) >
              _staleRequestAfter();
      final hasCompleteUsable = hasCompleteUsableBoardEval(
        principalVariationsBaseFen: initialState.principalVariationsBaseFen,
        principalVariationCount: initialState.principalVariations.length,
        currentBoardFen: fen,
        isEvaluating: initialState.isEvaluating,
        normalizeFen: _normalizeFen,
        configuredMultiPv: configuredMultiPV,
        maxLegalLines: _maxLegalLinesForCurrentState(initialState),
        // Mate cloud settles are full results even when MultiPV > 1, and so
        // is a final Toby reading (as many lines as Toby has candidates).
        waiveWidthRequirement:
            initialState.mate != null || _tobyCompleteKey == cacheKey,
        // Depth is not used for short-circuit after natural budget exhaust —
        // isEvaluating stays true for the whole live search so interim
        // half-move frames never look "complete" mid-flight.
        reachedDepth: null,
      );
      final startDecision = decideBoardEvalStart(
        requestedCacheKey: cacheKey,
        activeEvalKey: _activeEvalKey,
        hasActiveRequest: _activeEvalRequestId != null,
        activeRequestIsStale: activeRequestIsStale,
        hasCompleteUsableResultForKey: hasCompleteUsable,
        forceRestart: forceRestart,
      );
      if (!startDecision.shouldStart) {
        if (startDecision.action == BoardEvalStartAction.coalesceInFlight) {
          _releaseLog('⏭️ EVAL: Coalescing (already evaluating same position)');
        } else {
          _releaseLog('⏭️ EVAL: Skipping restart — ${startDecision.reason}');
          // Ensure we never leave a stuck loading spinner after a complete apply.
          if (initialState.isEvaluating && hasCompleteUsable) {
            state = AsyncValue.data(initialState.copyWith(isEvaluating: false));
          }
        }
        return;
      }

      if (activeRequestIsStale &&
          _activeEvalKey == cacheKey &&
          _activeEvalRequestId != null) {
        _releaseLog(
          '⚠️ EVAL: Stale request (${DateTime.now().difference(_activeEvalStartTime!).inSeconds}s), forcing fresh eval',
        );
        state = AsyncValue.data(initialState.copyWith(isEvaluating: false));
        _activeEvalRequestId = null;
        _activeEvalKey = null;
        _activeEvalStartTime = null;
      }

      _registerPendingEvaluation(fen);

      if (!keepDepth) {
        depthTracker.clear(
          EngineComponent.evaluationGauge,
          reason: 'new evaluation request',
        );
        depthTracker.clear(
          EngineComponent.principalVariation,
          reason: 'new evaluation request',
        );
        depthTracker.clear(
          EngineComponent.cascadeEval,
          reason: 'new evaluation request',
        );
      }

      final currentRequestId = requestId = ++_evalRequestCounter;
      // A new request owns the board: the previous position's Toby loop (if
      // any) stops and cancels its request.
      _stopToby();
      _tobyCompleteKey = null;
      _cancelLiveEvalRequeries();
      _activeEvalKey = cacheKey;
      _activeEvalRequestId = currentRequestId;
      _activeEvalStartTime = DateTime.now(); // Track when this request started

      final baselineState = state.value ?? initialState;
      if (keepPvs) {
        state = AsyncValue.data(baselineState.copyWith(isEvaluating: true));
      } else {
        state = AsyncValue.data(
          baselineState.copyWith(
            shapes: const ISet.empty(),
            isEvaluating: true,
            tobyPosition: null,
            principalVariations: const [],
            principalVariationsBaseFen: null,
            analysisState: baselineState.analysisState.copyWith(
              suggestionLines: const [],
            ),
          ),
        );
      }

      // Silenced — per-eval spam.
      // _releaseLog(
      //   '🎯 EVAL START: Evaluating position $fen (requesting $configuredMultiPV PVs)',
      // );

      // Toby instead of Stockfish (Settings > Engine). Runs before the cached
      // evaluation cascade, never persists, and never touches Stockfish. When
      // Toby cannot read this position (threats mode, another variant, a
      // refusal, an empty busy answer), the Stockfish path below runs.
      if (usesTobyOnBoard && !isThreatsMode) {
        final tobyRequest = buildTobyRequestFromBoardState(
          state.value ?? baselineState,
          targetFen: fen,
        );
        if (tobyRequest != null && tobyRequest.isSupported) {
          final handled = await _evaluateWithToby(
            request: tobyRequest,
            currentRequestId: currentRequestId,
            fen: fen,
            position: positionForAnalysis,
            configuredMultiPV: configuredMultiPV,
            skipPv: effectiveSkipPv,
          );
          if (handled) return;
          if (!_evalApplyStillValid(
            currentRequestId: currentRequestId,
            expectedBoardFen: fen,
          )) {
            return;
          }
          final current = state.valueOrNull;
          if (current?.tobyPosition != null) {
            state = AsyncValue.data(current!.copyWith(tobyPosition: null));
          }
          _releaseLog('🎯 EVAL: Toby unavailable here, using Stockfish');
          _registerPendingEvaluation(fen);
        }
      }

      // Continuity incumbent: the deepest eval this board has shown. When
      // it belongs to this position it floors the search; when it belongs
      // to the parent position and the played move started one of its
      // lines, the child inherits that line at depth - 1 (contract 4.2).
      // Local Stockfish updates at or below the incumbent depth are
      // suppressed below, and the final settle must beat the incumbent
      // under deepest-wins before it replaces what is on screen.
      CloudEval? shownEval;
      CloudEval? seedEval;
      if (!isThreatsMode &&
          _lastShownBoardEval != null &&
          _lastShownBoardEvalFen != null) {
        if (_normalizeFen(_lastShownBoardEvalFen!) ==
            _normalizeFen(fenToAnalyze)) {
          shownEval = _lastShownBoardEval;
        } else {
          seedEval = continuitySeedEval(
            parent: _lastShownBoardEval!,
            parentFen: _lastShownBoardEvalFen!,
            childFen: fenToAnalyze,
          );
          shownEval = seedEval;
        }
      }
      int startingDepth = shownEval?.depth ?? 0;

      // Live re-query ladder (contract rule 2): while this live position
      // stays current, re-ask the server at 1/2/4/8 s. A row published
      // after our first lookup replaces the shown eval only if it is
      // deeper (or equally deep with more lines); raising startingDepth
      // here also stops a still-running local search from overwriting it
      // with shallower bursts.
      // Applies a server/cache eval that arrived while the local search runs
      // (a live re-query, or a cascade that answered after the engine
      // started). It replaces what is shown only under deepest-wins.
      Future<void> applyLateEval(CloudEval fresh) async {
        if (fresh.pvs.isEmpty) return;
        if (!mounted || _cancelEvaluation) return;
        if (!_evalApplyStillValid(
          currentRequestId: currentRequestId,
          expectedBoardFen: fen,
        )) {
          return;
        }
        final incumbent = shownEval;
        if (incumbent != null && !cloudEvalReplaces(fresh, incumbent)) return;
        shownEval = fresh;
        startingDepth = fresh.depth;
        primaryEval = fresh;
        evaluation = _evaluationFromPv(fresh.pvs.first, fenToAnalyze);
        final freshLines = await _buildPrincipalVariations(
          fenToAnalyze,
          fresh.pvs,
        );
        if (freshLines.isEmpty || !mounted) return;
        if (!_evalApplyStillValid(
          currentRequestId: currentRequestId,
          expectedBoardFen: fen,
        )) {
          return;
        }
        final snapshot = state.value;
        if (snapshot == null) return;
        // Keep any wider lines already shown beyond the fresh width.
        final roots = <String>{
          for (final line in freshLines)
            if (line.moves.isNotEmpty) line.moves.first.uci,
        };
        final extras = <AnalysisLine>[
          for (final line in snapshot.principalVariations)
            if (line.moves.isNotEmpty && roots.add(line.moves.first.uci)) line,
        ];
        final merged = [
          ...freshLines,
          ...extras,
        ].take(configuredMultiPV).toList(growable: false);
        final progress = EngineSearchProgress(
          depth: fresh.depth,
          kiloNodes: fresh.knodes,
          fenFragment: fenToAnalyze,
        );
        for (final component in const [
          EngineComponent.evaluationGauge,
          EngineComponent.principalVariation,
          EngineComponent.cascadeEval,
        ]) {
          depthTracker.update(
            component: component,
            progress: progress,
            context: 'live requery D:${fresh.depth}',
            allowDecrease: false,
          );
        }
        final updated = snapshot.copyWith(
          evaluation: evaluation,
          mate: _mateFromPv(fresh.pvs.first, fenToAnalyze),
          principalVariations: merged,
          principalVariationsBaseFen: fen,
          analysisState: snapshot.analysisState.copyWith(
            suggestionLines: merged,
          ),
        );
        state = AsyncValue.data(updated);
        _rememberShownBoardEval(fenToAnalyze, fresh);
        final requeryPosition = snapshot.isAnalysisMode
            ? snapshot.analysisState.position
            : snapshot.position;
        if (requeryPosition != null) {
          _applyPrincipalVariationResults(
            currentState: updated,
            currentPosition: requeryPosition,
            baseFen: fen,
            baseMovePointer: snapshot.isAnalysisMode
                ? snapshot.analysisState.movePointer
                : null,
            pvLines: merged,
          );
        }
      }

      Future<void> requeryLiveEval() async {
        if (!mounted || _cancelEvaluation) return;
        if (!_evalApplyStillValid(
          currentRequestId: currentRequestId,
          expectedBoardFen: fen,
        )) {
          return;
        }
        final params = CascadeEvalParams(
          fen: fenToAnalyze,
          multiPV: configuredMultiPV,
          isCurrentPosition: true,
        );
        ref.invalidate(cascadeEvalProviderForBoard(params));
        final CloudEval fresh;
        try {
          fresh = await ref.read(cascadeEvalProviderForBoard(params).future);
        } catch (_) {
          return;
        }
        await applyLateEval(fresh);
      }

      void scheduleLiveRequeries() {
        if (isThreatsMode || !game.gameStatus.isOngoing) return;
        // Only a miss or a shallower/narrower-than-wanted result retries
        // (contract rule 2). A shown eval that already silences the engine
        // needs no ladder — and scheduling one would still invalidate the
        // cascade provider for nothing.
        final shown = shownEval;
        if (shown != null &&
            cloudEvalSkipsBoardStockfish(
              shown,
              requestedMultiPv: configuredMultiPV,
            )) {
          return;
        }
        _cancelLiveEvalRequeries();
        for (final delaySeconds in const [1, 2, 4, 8]) {
          _liveEvalRequeryTimers.add(
            Timer(Duration(seconds: delaySeconds), () {
              unawaited(requeryLiveEval());
            }),
          );
        }
      }

      // Show the continuity seed at once, while the cascade loads: the
      // score cannot jump on a predicted move. The cascade and the local
      // search below replace it only by beating its depth.
      if (seedEval != null &&
          !effectiveSkipPv &&
          _evalApplyStillValid(
            currentRequestId: currentRequestId,
            expectedBoardFen: fen,
          )) {
        final seedSnapshot = state.value;
        if (seedSnapshot != null) {
          evaluation = _evaluationFromPv(seedEval.pvs.first, fenToAnalyze);
          pvLines = await _buildPrincipalVariations(fenToAnalyze, seedEval.pvs);
          final seedProgress = EngineSearchProgress(
            depth: seedEval.depth,
            kiloNodes: seedEval.knodes,
            fenFragment: fenToAnalyze,
          );
          for (final component in const [
            EngineComponent.evaluationGauge,
            EngineComponent.principalVariation,
            EngineComponent.cascadeEval,
          ]) {
            depthTracker.update(
              component: component,
              progress: seedProgress,
              context: 'continuity seed D:${seedEval.depth}',
              allowDecrease: false,
            );
          }
          state = AsyncValue.data(
            seedSnapshot.copyWith(
              evaluation: evaluation,
              mate: _mateFromPv(seedEval.pvs.first, fenToAnalyze),
              isEvaluating: true,
              principalVariations: pvLines,
              principalVariationsBaseFen: fen,
              analysisState: seedSnapshot.analysisState.copyWith(
                suggestionLines: pvLines,
              ),
            ),
          );
          _rememberShownBoardEval(fenToAnalyze, seedEval);
        }
      }

      // Fast-path cache lookup through local → Gamebase → Supabase.
      // Local Stockfish only starts if the best available eval is still too
      // shallow for the main board.
      final cascadeAt = EngineTrace.nowMs;
      Future<CloudEval>? lateCascade;
      // True while the lookup the engine did not wait for is still out.
      var cascadePending = false;
      EngineTrace.mark(
        'board eval started (seed ${seedEval?.depth}, shown ${shownEval?.depth})',
      );
      try {
        // Silenced — per-eval spam.
        // _releaseLog(
        //   '🎯 EVAL: Requesting cascade evaluation (local → Gamebase → Supabase) with $configuredMultiPV PVs...',
        // );
        // The local engine does not wait on the network: when the lookup
        // (local cache, then Gamebase) has not answered within
        // [_boardCascadeEngineGrace], the engine starts and the lookup is
        // applied when it lands, under deepest-wins (see applyLateEval).
        final cascadeFuture = ref.read(
          cascadeEvalProviderForBoard(
            CascadeEvalParams(
              fen: fenToAnalyze,
              multiPV: configuredMultiPV,
              isCurrentPosition: true,
            ),
          ).future,
        );
        lateCascade = cascadeFuture;
        // Without a local engine (debug, see kEnableStockfishInDebug) there
        // is nothing to start early: the board waits for the lookup.
        final localEngineRuns = !kDebugMode || kEnableStockfishInDebug;
        final CloudEval cascadeEval;
        try {
          cascadeEval = localEngineRuns
              ? await cascadeFuture.timeout(_boardCascadeEngineGrace)
              : await cascadeFuture;
        } on TimeoutException {
          EngineTrace.mark(
            'board cascade still out after '
            '${_boardCascadeEngineGrace.inMilliseconds}ms: engine first',
          );
          cascadePending = true;
          throw const _CascadeStillOut();
        }
        lateCascade = null;
        EngineTrace.mark(
          'board cascade ${EngineTrace.nowMs - cascadeAt}ms: '
          'depth ${cascadeEval.depth}, ${cascadeEval.pvs.length} lines',
        );
        if (cascadeEval.pvs.isNotEmpty) {
          // Effective eval = the incumbent (continuity seed or same-position
          // shown eval) unless the cascade beats it under deepest-wins; a
          // losing cascade only fills in extra lines behind line 1.
          var effectiveEval = cascadeEval;
          if (shownEval != null &&
              !cloudEvalReplaces(cascadeEval, shownEval!)) {
            effectiveEval = mergeCloudEvalExtraLines(
              incumbent: shownEval!,
              filler: cascadeEval,
            );
          }
          shownEval = effectiveEval;
          startingDepth = effectiveEval.depth;
          primaryEval = effectiveEval;
          _rememberShownBoardEval(fenToAnalyze, effectiveEval);
          final shouldSkipLocalStockfish = cloudEvalSkipsBoardStockfish(
            effectiveEval,
            requestedMultiPv: configuredMultiPV,
          );
          final firstCascadePv = effectiveEval.pvs.first;
          final rawCp = firstCascadePv.cp;
          final rawEval = rawCp / 100.0;
          evaluation = _evaluationFromPv(firstCascadePv, fenToAnalyze);
          final cascadeMate = _mateFromPv(firstCascadePv, fenToAnalyze);

          if (mounted) {
            final previewState = state.value;
            if (previewState != null) {
              state = AsyncValue.data(
                previewState.copyWith(
                  evaluation: evaluation,
                  mate: cascadeMate,
                  isEvaluating: true,
                ),
              );
            }
          }

          final cascadeFenParts = fenToAnalyze.split(' ');
          final cascadeSideToMove = cascadeFenParts.length >= 2
              ? cascadeFenParts[1]
              : '-';
          _releaseLog(
            '🔍 EVAL PIPELINE: fen=$fenToAnalyze, side=$cascadeSideToMove, rawCp=$rawCp, rawEval=$rawEval, evaluation=$evaluation, whitePerspective=${effectiveEval.pvs.first.whitePerspective}',
          );
          _releaseLog(
            '🎯 EVAL: Building principal variations from cloud source...',
          );
          final cascadeLines = await _buildPrincipalVariations(
            fenToAnalyze,
            effectiveEval.pvs,
          );
          var mergedCascadeLines = _mergePvProgress(pvLines, cascadeLines);
          if (mergedCascadeLines.length > configuredMultiPV) {
            mergedCascadeLines = mergedCascadeLines
                .take(configuredMultiPV)
                .toList(growable: false);
          }
          pvLines = mergedCascadeLines;

          if (pvLines.isEmpty && effectiveEval.pvs.isNotEmpty) {
            _releaseLog(
              '🔄 RETRY: Cloud PV building failed, retrying immediately...',
            );

            if (!mounted) {
              _releaseLog('🚫 RETRY CANCELLED: Provider disposed');
              return;
            }

            final currentState = state.value;
            if (currentState != null) {
              final currentPos = currentState.isAnalysisMode
                      ? currentState.analysisState.position
                      : currentState.position;
              if (currentPos != null) {
                final currentFenBase = currentPos.fen
                    .split(' ')
                    .take(3)
                    .join(' ');
                final targetFenBase = fen.split(' ').take(3).join(' ');

                if (currentFenBase != targetFenBase) {
                  _releaseLog(
                    '🚫 RETRY CANCELLED: Position changed during delay (was: $targetFenBase, now: $currentFenBase)',
                  );
                  if (currentState.isEvaluating) {
                    state = AsyncValue.data(
                      currentState.copyWith(isEvaluating: false),
                    );
                  }
                  return;
                }
              }
            }

            final retryLines = await _buildPrincipalVariations(
              fenToAnalyze,
              effectiveEval.pvs,
            );
            if (retryLines.isNotEmpty) {
              pvLines = _mergePvProgress(pvLines, retryLines);
              _releaseLog('✅ RETRY: Cloud PV building succeeded on retry');
            } else {
              _releaseLog(
                '❌ RETRY: Cloud PV building failed again, will try Stockfish',
              );
            }
          }

          _releaseLog(
            '🎯 EVAL: CASCADE SUCCESS - returned ${pvLines.length} variants from ${effectiveEval.pvs.length} cloud PVs, eval=$evaluation',
          );
          final cascadeProgress = EngineSearchProgress(
            depth: effectiveEval.depth,
            kiloNodes: effectiveEval.knodes,
            fenFragment: fenToAnalyze,
          );
          depthTracker.update(
            component: EngineComponent.evaluationGauge,
            progress: cascadeProgress,
            context: 'cached/backend D:${effectiveEval.depth}',
            // Deepest-wins: a cascade re-read at a lower depth (a narrower
            // cache entry) must not walk the depth display back down.
            allowDecrease: false,
          );
          depthTracker.update(
            component: EngineComponent.principalVariation,
            progress: cascadeProgress,
            context: 'cached/backend D:${effectiveEval.depth}',
            allowDecrease: false,
          );
          depthTracker.update(
            component: EngineComponent.cascadeEval,
            progress: cascadeProgress,
            context: 'cached/backend D:${effectiveEval.depth}',
            allowDecrease: false,
          );
          // Guard: never apply cascade PVs after the board side/FEN changed or
          // a newer eval request owns the UI (opposite-side lines / empty arrows).
          if (pvLines.isNotEmpty &&
              _evalApplyStillValid(
                currentRequestId: currentRequestId,
                expectedBoardFen: fen,
              )) {
            final snapshot = state.value;
            if (snapshot != null) {
              final inAnalysis = snapshot.isAnalysisMode;
              final positionCascade = inAnalysis
                      ? snapshot.analysisState.position
                      : snapshot.position;
              final basePointerCascade = inAnalysis
                  ? snapshot.analysisState.movePointer
                  : null;
              final mergedCascade = _mergePvProgress(
                snapshot.principalVariations,
                pvLines,
                previousBaseFen: snapshot.principalVariationsBaseFen,
                currentBoardFen: fen,
              );
              pvLines = mergedCascade;
              final updatedCascade = snapshot.copyWith(
                evaluation: evaluation,
                mate: _mateFromPv(effectiveEval.pvs.first, fenToAnalyze),
                isEvaluating: true,
                principalVariations: mergedCascade,
                principalVariationsBaseFen: fen,
                analysisState: snapshot.analysisState.copyWith(
                  suggestionLines: mergedCascade,
                ),
              );
              state = AsyncValue.data(updatedCascade);
              final cascadeComplete = pvLines.length >= configuredMultiPV
                  ? 'complete'
                  : 'partial';
              _releaseLog(
                '🎯 CASCADE APPLY: Applied ${pvLines.length} PVs to state ($cascadeComplete)',
              );
              if (positionCascade != null) {
                _applyPrincipalVariationResults(
                  currentState: updatedCascade,
                  currentPosition: positionCascade,
                  baseFen: fen,
                  baseMovePointer: basePointerCascade,
                  pvLines: mergedCascade,
                );
              }
            }
          } else if (pvLines.isNotEmpty) {
            _releaseLog(
              '🚫 CASCADE APPLY: Skipped stale PVs (request superseded or side/FEN changed)',
            );
            pvLines = const [];
          }
          if (shouldSkipLocalStockfish &&
              pvLines.isNotEmpty &&
              _evalApplyStillValid(
                currentRequestId: currentRequestId,
                expectedBoardFen: fen,
              )) {
            final snapshot = state.value;
            if (snapshot != null) {
              final shapePos = snapshot.isThreatsMode
                      ? positionForAnalysis
                      : (snapshot.isAnalysisMode
                          ? snapshot.analysisState.position
                          : snapshot.position!);
              final shapes =
                  snapshot.selectedVariantIndex != null && pvLines.isNotEmpty
                      ? _getAllVariantArrowShapes(
                        pvLines,
                        snapshot.selectedVariantIndex!,
                        isThreatsMode: snapshot.isThreatsMode,
                        legalForPosition: shapePos,
                      )
                  : getBestMoveShape(shapePos, effectiveEval);
              // Mark evaluation fully settled so same-FEN re-triggers no-op
              // via hasCompleteUsableBoardEval (isEvaluating must be false with
              // matching principalVariationsBaseFen).
              state = AsyncValue.data(
                snapshot.copyWith(
                  evaluation: evaluation,
                  mate: _mateFromPv(effectiveEval.pvs.first, fenToAnalyze),
                  isEvaluating: false,
                  principalVariations: pvLines,
                  principalVariationsBaseFen: fen,
                  shapes: snapshot.isPvPreviewActive
                          ? const ISet<Shape>.empty()
                          : shapes,
                ),
              );
            }
            // Resolve pending/watchdog before return so a complete cascade does
            // not look "stuck" and re-arm a force restart.
            _resolvePendingEvaluation(fen);
            _releaseLog(
              '🎯 EVAL: Skipping local Stockfish - cached/backend eval is sufficient (depth=${effectiveEval.depth}, mate=${firstCascadePv.mate})',
            );
            // Even a settled cascade deepens on the server while live.
            scheduleLiveRequeries();
            return;
          }
        } else {
          // Silenced — per-eval spam.
          // _releaseLog('🎯 EVAL: Cascade returned empty PVs');
        }
      } on _CascadeStillOut {
        // Applied after the engine starts, below.
      } catch (e) {
        lateCascade = null;
        _releaseLog('🎯 EVAL ERROR: Cascade failed for $fen: $e');
      }

      // The reader stepped on while the lookup above was out: a newer request
      // owns the board. Its search must not be preempted by this one's, which
      // the engine queue would do (one current position at a time), only for
      // the newer request to come back cancelled and look everything up again.
      if (!_evalApplyStillValid(
        currentRequestId: currentRequestId,
        expectedBoardFen: fen,
      )) {
        EngineTrace.mark('board request superseded before the engine');
        return;
      }

      // From here the local engine owns the position (or refuses it). The
      // server may still publish a deeper row for this live position;
      // re-query on the 1/2/4/8 s ladder while it stays current.
      scheduleLiveRequeries();

      // A position Stockfish refuses (stockfishEngineFen) can only come back
      // empty. An empty settle re-arms the incomplete-width retry below, and
      // every settle resets the retry breaker, so the board would ask again
      // several times a second for as long as it is open, and a Game Review
      // waiting for the board to go idle would never start. Keep whatever the
      // cascade applied, or show no evaluation, and stop here.
      if (stockfishEngineFen(fenToAnalyze) == null) {
        if (_evalApplyStillValid(
          currentRequestId: currentRequestId,
          expectedBoardFen: fen,
        )) {
          final snapshot = state.value;
          if (snapshot != null) {
            state = AsyncValue.data(
              pvLines.isNotEmpty
                  ? snapshot.copyWith(isEvaluating: false)
                  : snapshot.copyWith(
                    evaluation: null,
                    mate: null,
                    isEvaluating: false,
                    principalVariations: const [],
                    principalVariationsBaseFen: fen,
                    analysisState: snapshot.analysisState.copyWith(
                      suggestionLines: const [],
                    ),
                  ),
            );
          }
        }
        _resolvePendingEvaluation(fen);
        _releaseLog('🛑 EVAL: Stockfish refuses $fenToAnalyze; not searching');
        return;
      }

      final multiPV = configuredMultiPV;
      final isCurrentlyVisible = currentVisiblePage == index;
      EngineSearchProgress? pendingProgress;

      // Stockfish reports every MultiPV line at every depth, in bursts. Each
      // report used to write the board state three times and queue its own
      // line build, so one burst rebuilt the whole game page (board, video,
      // Toby) dozens of times, mostly with lines already out of date. Only the
      // newest report matters: it is applied at most once per
      // [_pvApplyInterval], one apply at a time, and never after the search
      // settled (its final result is applied below).
      var tracedSuppressed = false;
      var tracedShown = false;
      ({List<Pv> pvs, int depth})? latestPv;
      Timer? pvApplyTimer;
      var pvApplyRunning = false;
      var searchSettled = false;
      late final void Function() schedulePvApply;

      Future<void> applyPv(List<Pv> pvs, int depth) async {
        if (searchSettled ||
            !mounted ||
            _cancelEvaluation ||
            _activeEvalRequestId != currentRequestId ||
            _activeEvalKey != cacheKey) {
          return;
        }
        // Update evaluation synchronously so the eval bar
        // never stalls while depth keeps increasing. Previously, the
        // entire callback was wrapped in Future<void> which could
        // silently bail at guard conditions or throw, leaving the
        // eval bar stuck on "..." while onDepthUpdate (synchronous)
        // kept advancing the depth display.
        try {
          if (!mounted) return;
          final currentState = state.value;
          if (currentState == null) return;
          final pos = currentState.isAnalysisMode
                  ? currentState.analysisState.position
                  : currentState.position;
          if (pos == null) return;
          final currentFenBase = pos.fen.split(' ').take(3).join(' ');
          final targetFenBase = fen.split(' ').take(3).join(' ');
          if (currentFenBase != targetFenBase) return;

          // A queued burst at or below the incumbent depth (continuity
          // seed, cascade, or a live re-query that landed meanwhile) must
          // not overwrite it — the guard in onPvUpdate alone misses bursts
          // already queued when the incumbent deepened.
          if (depth <= startingDepth) return;

          final firstPv = pvs.first;
          final newEval = _evaluationFromPv(firstPv, fenToAnalyze);
          final mateScore = _mateFromPv(firstPv, fenToAnalyze);
          evaluation = newEval;

          var workingState = currentState.copyWith(
            evaluation: newEval,
            mate: mateScore,
            isEvaluating: true,
          );
          state = AsyncValue.data(workingState);

          // Then build the lines. The eval bar is already updated above.
          await () async {
            try {
              if (searchSettled ||
                  !mounted ||
                  _cancelEvaluation ||
                  _activeEvalRequestId != currentRequestId ||
                  _activeEvalKey != cacheKey) {
                return;
              }
              final visiblePage = ref.read(currentlyVisiblePageIndexProvider);
              if (visiblePage != index) return;

              var lines = await _buildPrincipalVariations(fenToAnalyze, pvs);
              if (lines.isEmpty) return;
              if (lines.length > multiPV) {
                lines = lines.take(multiPV).toList(growable: false);
              }

              if (searchSettled ||
                  !mounted ||
                  _cancelEvaluation ||
                  _activeEvalRequestId != currentRequestId ||
                  _activeEvalKey != cacheKey) {
                return;
              }

              primaryEval = CloudEval(
                fen: fenToAnalyze,
                knodes: 0,
                depth: depth,
                pvs: pvs,
                requestedMultiPv: multiPV,
              );
              // Remember the shown eval in White's perspective so the next
              // position can seed continuity from the line on screen.
              final shownFromStream = CloudEval(
                fen: fenToAnalyze,
                knodes: 0,
                depth: depth,
                pvs: normalizeStockfishPvsToWhitePerspective(pvs, fenToAnalyze),
                requestedMultiPv: multiPV,
              );
              shownEval = shownFromStream;
              _rememberShownBoardEval(fenToAnalyze, shownFromStream);

              // Re-read state to avoid overwriting concurrent updates
              final freshState = state.value ?? workingState;
              if (!_evalApplyStillValid(
                currentRequestId: currentRequestId,
                expectedBoardFen: fen,
              )) {
                return;
              }
              final mergedLines = _mergePvProgress(
                freshState.principalVariations,
                lines,
                previousBaseFen: freshState.principalVariationsBaseFen,
                currentBoardFen: fen,
              );
              pvLines = mergedLines;

              final progress =
                  pendingProgress ??
                  EngineSearchProgress(
                    depth: depth,
                    kiloNodes: 0,
                    fenFragment: fenToAnalyze,
                  );
              if (pendingProgress == null) {
                depthTracker.update(
                  component: EngineComponent.evaluationGauge,
                  progress: progress,
                  context: 'progressive D:$depth',
                  allowDecrease: !preserveDepthProgress,
                );
              }
              depthTracker.update(
                component: EngineComponent.principalVariation,
                progress: progress,
                context: 'progressive D:$depth',
                allowDecrease: !preserveDepthProgress,
              );
              pendingProgress = null;

              final basePointer = freshState.isAnalysisMode
                      ? freshState.analysisState.movePointer
                      : null;
              // Stay evaluating for the whole live search. Flipping
              // isEvaluating false as soon as MultiPV width filled let
              // hasCompleteUsableBoardEval short-circuit restarts while the
              // search was still shallow (one half-move lines, depth frozen
              // after an early stop / handoff).
              final nextState = freshState.copyWith(
                evaluation: newEval,
                isEvaluating: true,
                mate: mateScore,
                principalVariations: mergedLines,
                principalVariationsBaseFen: fen,
                analysisState: freshState.analysisState.copyWith(
                  suggestionLines: mergedLines,
                ),
              );
              state = AsyncValue.data(nextState);
              if (!tracedShown) {
                tracedShown = true;
                EngineTrace.mark(
                  'board shows local lines d$depth (${mergedLines.length})',
                );
              }
              _applyPrincipalVariationResults(
                currentState: nextState,
                currentPosition: pos,
                baseFen: fen,
                baseMovePointer: basePointer,
                pvLines: mergedLines,
              );
            } catch (e) {
              _releaseLog('⚠️ PV BUILD: Error building PV lines: $e');
            }
          }();
        } catch (e) {
          _releaseLog('⚠️ PV UPDATE: Error in synchronous eval update: $e');
        }
      }

      void runPvApply() {
        pvApplyTimer = null;
        final next = latestPv;
        latestPv = null;
        if (next == null || searchSettled) return;
        pvApplyRunning = true;
        applyPv(next.pvs, next.depth).whenComplete(() {
          pvApplyRunning = false;
          if (latestPv != null && !searchSettled) schedulePvApply();
        });
      }

      var pvApplyStarted = false;
      schedulePvApply = () {
        if (pvApplyTimer != null || pvApplyRunning) return;
        // The first burst of a search is drawn at once; later ones at most
        // once per [_pvApplyInterval].
        if (!pvApplyStarted) {
          pvApplyStarted = true;
          runPvApply();
          return;
        }
        pvApplyTimer = Timer(_pvApplyInterval, runPvApply);
      };

      // Full user search budget from resolveBoardSearchProfile() — no local
      // overrides (no 10s / 800ms caps). multiPV / maxDepth / movetime all
      // come from EngineSettings.
      // No allowInDebug here: the engine stays off in debug (kEnableStockfishInDebug),
      // so empty board PVs there are expected.
      EngineTrace.mark(
        'board starts local Stockfish (incumbent $startingDepth)',
      );
      final stockfishFuture = StockfishSingleton().evaluatePosition(
        fenToAnalyze,
        depth: combinedMaxDepth,
        multiPV: multiPV,
        isCurrentPosition: isCurrentlyVisible,
        searchDuration: combinedSearchDuration,
        maxDepth: combinedMaxDepth,
        allowCache: false,
        ownerId: _stockfishOwnerId, // Tag job with this provider's owner ID
        onDepthUpdate: (depth, knodes) {
          if (!mounted ||
              _cancelEvaluation ||
              _activeEvalRequestId != currentRequestId ||
              _activeEvalKey != cacheKey) {
            return;
          }

          // If we already showed a cached evaluation, don't let Stockfish
          // overwrite the UI with shallower/less accurate early searches.
          if (depth <= startingDepth) return;

          final progress = EngineSearchProgress(
            depth: depth,
            kiloNodes: knodes,
            fenFragment: fenToAnalyze,
          );
          pendingProgress = progress;
          depthTracker.update(
            component: EngineComponent.evaluationGauge,
            progress: progress,
            context: 'local stockfish D:$depth',
            allowDecrease: !preserveDepthProgress,
          );
        },
        onPvUpdate: (pvs, depth) {
          if (!mounted ||
              _cancelEvaluation ||
              _activeEvalRequestId != currentRequestId ||
              _activeEvalKey != cacheKey) {
            return;
          }

          // If we already showed a cached evaluation, don't let Stockfish
          // overwrite the UI with shallower/less accurate early searches.
          // While the lookup is still out, a deep server eval may land any
          // moment: the bar does not swing on a few-ply search first.
          if (cascadePending && depth < EngineSearchProgress.minReportDepth) {
            return;
          }
          if (depth <= startingDepth) {
            if (!tracedSuppressed) {
              tracedSuppressed = true;
              EngineTrace.mark(
                'board burst d$depth held back: incumbent depth $startingDepth',
              );
            }
            return;
          }

          latestPv = (pvs: pvs, depth: depth);
          schedulePvApply();
        },
      );

      final pendingCascade = lateCascade;
      if (pendingCascade != null) {
        unawaited(
          pendingCascade
              .whenComplete(() => cascadePending = false)
              .then((late) {
                EngineTrace.mark(
                  'board late cascade ${EngineTrace.nowMs - cascadeAt}ms: '
                  'depth ${late.depth}, ${late.pvs.length} lines',
                );
                return applyLateEval(late);
              }, onError: (Object _) {}),
        );
      }

      // Registered first, so it runs before the final result is applied.
      void settleSearch() {
        searchSettled = true;
        pvApplyTimer?.cancel();
        pvApplyTimer = null;
        latestPv = null;
      }

      stockfishFuture.then<void>(
        (_) => settleSearch(),
        onError: (Object _) => settleSearch(),
      );

      var stockfishFailed = false;
      try {
        final stockfishResult = await stockfishFuture;

        if (stockfishResult.isCancelled) {
          // Silenced — per-eval spam.
          // _releaseLog(
          //   '🎯 EVAL: Stockfish result cancelled before completion for $fen',
          // );
          if (mounted && _activeEvalRequestId == currentRequestId) {
            _activeEvalRequestId = null;
            _activeEvalKey = null;
            _activeEvalStartTime = null;
            // Only clear isEvaluating if THIS is still the active eval.
            // A newer eval may already be running with isEvaluating: true;
            // clearing it here would leave the UI stuck in "..." on Android.
            final snapshot = state.value;
            if (snapshot != null && snapshot.isEvaluating) {
              state = AsyncValue.data(snapshot.copyWith(isEvaluating: false));
            }
          }

          // In debug, board Stockfish intentionally returns a cancelled
          // sentinel without starting the native engine. Retrying can never
          // succeed and would spin the evaluation loop on the UI isolate.
          final localEngineDisabled = kDebugMode && !kEnableStockfishInDebug;
          if (localEngineDisabled) {
            _releaseLog(
              '🛑 EVAL: Local Stockfish is disabled in debug; '
              'not retrying cancelled evaluation',
            );
            _abandonPendingEvaluation(fen);
            return;
          }

          // Only retry if NOT caused by watchdog — watchdog has its own retry path.
          // Also skip if a newer request already owns evaluation (superseded) —
          // otherwise cancelled stockfish jobs re-fire force evals forever.
          if (mounted &&
              !_cancelEvaluation &&
              _consecutiveWatchdogTimeouts == 0 &&
              (_activeEvalRequestId == null ||
                  _activeEvalRequestId == currentRequestId)) {
            Future.delayed(const Duration(milliseconds: 250), () {
              if (!mounted ||
                  _cancelEvaluation ||
                  _consecutiveWatchdogTimeouts > 0) {
                return;
              }
              if (_activeEvalRequestId != null &&
                  _activeEvalRequestId != currentRequestId) {
                return;
              }
              final latestState = state.value;
              if (latestState == null) return;
              final latestPosition = latestState.isAnalysisMode
                      ? latestState.analysisState.position
                      : latestState.position;
              final latestFen = latestPosition?.fen;
              if (latestFen != null &&
                  _normalizeFen(latestFen) == _normalizeFen(fen)) {
                // Silenced — per-eval spam.
                // _releaseLog('🎯 EVAL: Retrying evaluation after cancellation');
                _retryEvaluationForFen(fen, reason: 'post-cancellation');
              }
            });
          }
          return;
        }

        if (!mounted || _cancelEvaluation) return;
        // An empty line is the engine's "no result" (a position it refuses, a
        // stall before the first line, a failed write), never an evaluation
        // of 0.00: it takes the failure path and its bounded retry instead.
        final hasEngineLine =
            stockfishResult.pvs.isNotEmpty &&
            stockfishResult.pvs.first.moves.trim().isNotEmpty;
        if (!hasEngineLine) stockfishFailed = true;
        if (hasEngineLine && mounted) {
          final localCloud = CloudEval(
            fen: fenToAnalyze,
            knodes: stockfishResult.knodes,
            depth: stockfishResult.depth,
            pvs: stockfishResult.pvs,
            requestedMultiPv: multiPV,
          );
          // Deepest-wins settle (the Game 13 incident): the local search
          // ran to its movetime cap at a shallower depth than the eval
          // already on screen — a continuity seed, a cascade row, or a
          // live re-query. Its final bursts were suppressed while running,
          // but this settle used to overwrite the deeper result anyway.
          // Now the incumbent stands; the local lines only fill in extra
          // candidate rows behind the incumbent's line 1.
          var settledByIncumbent = false;
          final incumbentEval = shownEval;
          if (incumbentEval != null &&
              !cloudEvalReplaces(localCloud, incumbentEval)) {
            settledByIncumbent = true;
            primaryEval = incumbentEval;
            evaluation = _evaluationFromPv(
              incumbentEval.pvs.first,
              fenToAnalyze,
          );
            final incumbentProgress = EngineSearchProgress(
              depth: incumbentEval.depth,
              kiloNodes: incumbentEval.knodes,
              fenFragment: fenToAnalyze,
            );
            for (final component in const [
              EngineComponent.evaluationGauge,
              EngineComponent.principalVariation,
            ]) {
              depthTracker.update(
                component: component,
                progress: incumbentProgress,
                context: 'incumbent held over shallow final',
                allowDecrease: false,
              );
            }
            final localLines = await _buildPrincipalVariations(
              fenToAnalyze,
              stockfishResult.pvs,
            );
            if (_evalApplyStillValid(
              currentRequestId: currentRequestId,
              expectedBoardFen: fen,
            )) {
              final currentState = state.value;
              if (currentState != null) {
                if (pvLines.isEmpty) {
                  pvLines = localLines.length > configuredMultiPV
                      ? localLines
                            .take(configuredMultiPV)
                            .toList(growable: false)
                      : localLines;
                } else if (localLines.isNotEmpty) {
                  final roots = <String>{
                    for (final line in pvLines)
                      if (line.moves.isNotEmpty) line.moves.first.uci,
                  };
                  final extras = <AnalysisLine>[
                    for (final line in localLines)
                      if (line.moves.isNotEmpty &&
                          roots.add(line.moves.first.uci))
                        line,
                  ];
                  pvLines = [
                    ...pvLines,
                    ...extras,
                  ].take(configuredMultiPV).toList(growable: false);
                }
                final basePointer = currentState.isAnalysisMode
                    ? currentState.analysisState.movePointer
                    : null;
                final updatedState = currentState.copyWith(
                  evaluation: evaluation,
                  mate: _mateFromPv(incumbentEval.pvs.first, fenToAnalyze),
                  isEvaluating: false,
                  principalVariations: pvLines,
                  principalVariationsBaseFen: fen,
                  analysisState: currentState.analysisState.copyWith(
                    suggestionLines: pvLines,
                  ),
                );
                state = AsyncValue.data(updatedState);
                final currentPositionFinal = updatedState.isAnalysisMode
                    ? updatedState.analysisState.position
                    : updatedState.position!;
                _applyPrincipalVariationResults(
                  currentState: updatedState,
                  currentPosition: currentPositionFinal,
                  baseFen: fen,
                  baseMovePointer: basePointer,
                  pvLines: pvLines,
                );
              }
            }
            _releaseLog(
              '🎯 EVAL: Local final D:${localCloud.depth} does not beat '
              'shown D:${incumbentEval.depth}; keeping shown eval',
            );
          }
          if (!settledByIncumbent) {
            primaryEval = localCloud;
            shownEval = localCloud;
            _rememberShownBoardEval(fenToAnalyze, localCloud);
          // The eval bar settles on the final result, as the lines do. The
          // last live burst it showed can be older than the final one.
          evaluation = _evaluationFromPv(
            stockfishResult.pvs.first,
            fenToAnalyze,
          );
          final finalProgress = EngineSearchProgress(
            depth: stockfishResult.depth,
            kiloNodes: stockfishResult.knodes,
            fenFragment: fenToAnalyze,
          );
          depthTracker.update(
            component: EngineComponent.evaluationGauge,
            progress: finalProgress,
            context: 'progressive final',
            allowDecrease: !preserveDepthProgress,
          );
          depthTracker.update(
            component: EngineComponent.principalVariation,
            progress: finalProgress,
            context: 'progressive final',
            allowDecrease: !preserveDepthProgress,
          );
          // Always build final PVs at full depth — onPvUpdate skips
          // non-milestone depths, so the latest PVs may be stale.
          {
            var finalLines = await _buildPrincipalVariations(
              fenToAnalyze,
              stockfishResult.pvs,
            );
            if (_evalApplyStillValid(
              currentRequestId: currentRequestId,
              expectedBoardFen: fen,
            )) {
              final currentState = state.value;
              if (currentState != null) {
                if (finalLines.isNotEmpty) {
                  if (finalLines.length > configuredMultiPV) {
                    finalLines = finalLines
                        .take(configuredMultiPV)
                        .toList(growable: false);
                  }
                  // Prefer live same-position panel lines as previous so we
                  // never glue a prior half-move's PV set onto this settle.
                  pvLines = _mergePvProgress(
                    currentState.principalVariations,
                    finalLines,
                    previousBaseFen: currentState.principalVariationsBaseFen,
                    currentBoardFen: fen,
                  );
                    final basePointer = currentState.isAnalysisMode
                          ? currentState.analysisState.movePointer
                          : null;
                  final updatedState = currentState.copyWith(
                    evaluation: _evaluationFromPv(
                      stockfishResult.pvs.first,
                      fenToAnalyze,
                    ),
                      mate: _mateFromPv(
                        stockfishResult.pvs.first,
                        fenToAnalyze,
                      ),
                    isEvaluating: false,
                    principalVariations: pvLines,
                    principalVariationsBaseFen: fen,
                    analysisState: currentState.analysisState.copyWith(
                      suggestionLines: pvLines,
                    ),
                  );
                  state = AsyncValue.data(updatedState);
                    final currentPositionFinal = updatedState.isAnalysisMode
                          ? updatedState.analysisState.position
                          : updatedState.position!;
                  _applyPrincipalVariationResults(
                    currentState: updatedState,
                    currentPosition: currentPositionFinal,
                    baseFen: fen,
                    baseMovePointer: basePointer,
                    pvLines: pvLines,
                  );
                } else {
                  // PV building failed or returned empty (e.g. terminal position)
                  // Still update evaluation and stop loading shimmer
                  state = AsyncValue.data(
                    currentState.copyWith(
                      evaluation: _evaluationFromPv(
                        stockfishResult.pvs.first,
                        fenToAnalyze,
                      ),
                      mate: _mateFromPv(
                        stockfishResult.pvs.first,
                        fenToAnalyze,
                      ),
                      isEvaluating: false,
                    ),
                  );
                }
              }
            } else if (finalLines.isNotEmpty) {
              _releaseLog(
                '🚫 STOCKFISH APPLY: Skipped stale final PVs (request superseded or side/FEN changed)',
              );
              pvLines = const [];
            }
          }
          } // if (!settledByIncumbent)
        }
      } catch (e, stack) {
        stockfishFailed = true;
        _releaseLog(
          '🎯 EVAL ERROR: Stockfish progressive run failed for $fen: $e',
        );
        _releaseLog('Stack: $stack');
      }

      if (stockfishFailed &&
          mounted &&
          !_cancelEvaluation &&
          _consecutiveWatchdogTimeouts == 0 &&
          (_activeEvalRequestId == null ||
              _activeEvalRequestId == currentRequestId)) {
        Future.microtask(() {
          if (!mounted ||
              _cancelEvaluation ||
              _consecutiveWatchdogTimeouts > 0) {
            return;
          }
          if (_activeEvalRequestId != null &&
              _activeEvalRequestId != currentRequestId) {
            return;
          }
          final latestState = state.value;
          if (latestState == null) return;
          final latestPosition = latestState.isAnalysisMode
                  ? latestState.analysisState.position
                  : latestState.position;
          final latestFen = latestPosition?.fen;
          if (latestFen != null &&
              _normalizeFen(latestFen) == _normalizeFen(fen)) {
            _releaseLog('🎯 EVAL: Retrying evaluation after Stockfish failure');
            _retryEvaluationForFen(fen, reason: 'stockfish-failure');
          }
        });
      }

      if (evaluation == null && (primaryEval?.pvs.isNotEmpty ?? false)) {
        evaluation = _evaluationFromPv(primaryEval!.pvs.first, fenToAnalyze);
      }

      // Show evaluation even if PVs fail to convert
      // During live games with rapid moves, PV conversion might fail due to race conditions,
      // but we still want to show the evaluation bar and prevent stuck loading state
      if (primaryEval == null) {
        _releaseLog('❌ EVAL FAILED: No primaryEval available for $fen');
        _failedEvalTimestamps[cacheKey] = DateTime.now();
        if (mounted) {
          final fallbackState = state.value;
          if (fallbackState != null) {
            state = AsyncValue.data(
              fallbackState.copyWith(
                isEvaluating: false,
                evaluation: fallbackState.evaluation,
                mate: fallbackState.mate,
              ),
            );
          }
        }
        return;
      }

      evaluation ??= _evaluationFromPv(primaryEval!.pvs.first, fenToAnalyze);

      // Always show evaluation even if PVs fail
      // Show eval bar immediately, PV cards can come later via retry
      if (pvLines.isEmpty && (primaryEval?.pvs.isNotEmpty ?? false)) {
        _releaseLog(
          '⚠️ EVAL: Have evaluation ($evaluation) but PV conversion failed',
        );
        _releaseLog('   primaryEval.pvs.length=${primaryEval?.pvs.length}');
        _releaseLog(
          '   First PV: moves=${primaryEval?.pvs.first.moves}, cp=${primaryEval?.pvs.first.cp}',
        );

        // IMMEDIATE UPDATE: Show eval bar with loading PVs indicator
        if (!mounted) return;
        final currentSnapshot = state.value;
        if (currentSnapshot != null) {
          state = AsyncValue.data(
            currentSnapshot.copyWith(
              evaluation: evaluation,
              mate: _mateFromPv(primaryEval!.pvs.first, fenToAnalyze),
              isEvaluating: true, // Keep loading state until PVs arrive
              principalVariations: const [],
              principalVariationsBaseFen: null,
              analysisState: currentSnapshot.analysisState.copyWith(
                suggestionLines: const [],
              ),
            ),
          );
        }

        // Schedule ONE retry for PVs - don't loop indefinitely
        // Capture primaryEval in local scope for null safety
        final evalForRetry = primaryEval;
        Future.delayed(const Duration(milliseconds: 300), () async {
          if (!mounted || _cancelEvaluation) return;
          final currentState = state.value;
          if (currentState == null) return;

          // Check if we're still on the same position
          final currentPos = currentState.isAnalysisMode
                  ? currentState.analysisState.position
                  : currentState.position;
          if (currentPos == null) return;

          final currentFenBase = currentPos.fen.split(' ').take(3).join(' ');
          final targetFenBase = fen.split(' ').take(3).join(' ');

          // Only retry if still on same position and still no PVs
          if (evalForRetry == null) {
            return;
          }

          if (currentFenBase == targetFenBase &&
              currentState.principalVariations.isEmpty &&
              evalForRetry.pvs.isNotEmpty) {
            _releaseLog(
              '🔄 RETRY: Re-building PVs for position $targetFenBase',
            );
            final retryPvLines = await _buildPrincipalVariations(
              fenToAnalyze,
              evalForRetry.pvs,
            );

            if (retryPvLines.isNotEmpty && mounted) {
              final latestState = state.value;
              if (latestState != null) {
                final latestPos = latestState.isAnalysisMode
                        ? latestState.analysisState.position
                        : latestState.position;
                final latestFenBase = latestPos?.fen
                    .split(' ')
                    .take(3)
                    .join(' ');

                // Only apply if position hasn't changed
                if (latestFenBase == targetFenBase) {
                  _releaseLog(
                    '✅ RETRY SUCCESS: Applying ${retryPvLines.length} PVs',
                  );
                  final basePointer = latestState.isAnalysisMode
                          ? latestState.analysisState.movePointer
                          : null;
                  final hasCompletePv =
                      configuredMultiPV <= 0 ||
                      retryPvLines.length >= configuredMultiPV;

                  final mergedRetryLines = _mergePvProgress(
                    latestState.principalVariations,
                    retryPvLines,
                    previousBaseFen: latestState.principalVariationsBaseFen,
                    currentBoardFen: fen,
                  );
                  state = AsyncValue.data(
                    latestState.copyWith(
                      principalVariations: mergedRetryLines,
                      principalVariationsBaseFen: fen,
                      isEvaluating: hasCompletePv
                          ? false
                          : latestState.isEvaluating,
                      variantBaseFen: fen,
                      variantBaseMovePointer: basePointer,
                      analysisState: latestState.analysisState.copyWith(
                        suggestionLines: mergedRetryLines,
                      ),
                    ),
                  );

                  _applyPrincipalVariationResults(
                    currentState: state.value!,
                    currentPosition: latestPos!,
                    baseFen: fen,
                    baseMovePointer: basePointer,
                    pvLines: mergedRetryLines,
                  );
                } else {
                  _releaseLog(
                    '🚫 RETRY CANCELLED: Position changed during retry',
                  );
                }
              }
            } else {
              _releaseLog('❌ RETRY FAILED: Still no PVs after retry');
              if (mounted) {
                final latestState = state.value;
                if (latestState != null && latestState.isEvaluating) {
                  state = AsyncValue.data(
                    latestState.copyWith(isEvaluating: false),
                  );
                }
              }
            }
          }
        });
        // Continue with rest of the method to cache what we have
      } else if (pvLines.isEmpty) {
        _releaseLog('⚠️ EVAL: No PVs available from any source');
      }

      // OPTIMIZATION: Don't await cache persistence - run in background for speed
      // User sees evaluation immediately while caching happens asynchronously
      if (primaryEval != null && _shouldPersistCloudEval(primaryEval!)) {
        final cache = ref.read(localEvalCacheProvider);
        final persist = ref.read(persistCloudEvalProvider);
        // A continuity seed is derived, not searched: cache it on this
        // device so the next visit starts from it, but do not publish it
        // to the shared store as if a search produced it. (The database
        // guard would drop it behind any deeper row regardless.)
        final futures = <Future<dynamic>>[
          cache.save(
            fenToAnalyze,
            primaryEval!,
            multiPV: primaryEval!.requestedMultiPv ?? primaryEval!.pvs.length,
          ),
        ];
        if (!identical(primaryEval, seedEval)) {
          futures.add(persist.call(fenToAnalyze, primaryEval!));
        }
        Future.wait(futures).catchError((e) {
          _releaseLog('Background persist failed for $fenToAnalyze: $e');
          return <void>[];
        });
      } else if (primaryEval != null) {
        final pvMovesCount = primaryEval!.pvs.isNotEmpty
                ? primaryEval!.pvs.first.fullMoveCount
                : 0;
        _releaseLog(
          '⚠️ PERSIST SKIPPED: Eval depth=${primaryEval!.depth}, fullMoves=$pvMovesCount',
        );
      }

      if (!mounted || _cancelEvaluation) return;
      if (state.value == null) {
        return;
      }
      if (_activeEvalRequestId != currentRequestId) {
        // Don't clear isEvaluating - another request is handling it
        return;
      }

      // Normalize PV list size to match configured MultiPV whenever possible
      final maxLegalForFen = _maxLegalLinesForPosition(positionForAnalysis);
      final targetPvWidth = boardEvalTargetPvWidth(
        configuredMultiPv: configuredMultiPV,
        maxLegalLines: maxLegalForFen,
      );
      if (pvLines.length > configuredMultiPV) {
        _releaseLog(
          '🎯 EVAL: Trimming PV list from ${pvLines.length} to $configuredMultiPV as per settings',
        );
        pvLines = pvLines.take(configuredMultiPV).toList(growable: false);
      } else if (targetPvWidth > 0 && pvLines.length < targetPvWidth) {
        _releaseLog(
          '🎯 EVAL: Only ${pvLines.length} PV lines available (requested $configuredMultiPV, target $targetPvWidth)',
        );
      }

      var currentSnapshot = state.value;
      if (currentSnapshot == null) {
        // Clear evaluating state on early return
        if (initialState.isEvaluating) {
          state = AsyncValue.data(initialState.copyWith(isEvaluating: false));
        }
        return;
      }

      final inAnalysis = currentSnapshot.isAnalysisMode;
      final position = inAnalysis
              ? currentSnapshot.analysisState.position
              : currentSnapshot.position!;

      // Allow small FEN differences (halfmove/fullmove) but never a side/piece
      // change — opposite-side lines must not land after a half-move.
      if (_normalizeFen(position.fen) != _normalizeFen(fen)) {
        _releaseLog(
          '🎯 EVAL: Position changed during eval (current=${_normalizeFen(position.fen)} vs eval=${_normalizeFen(fen)})',
        );
        state = AsyncValue.data(currentSnapshot.copyWith(isEvaluating: false));
        return;
      }

      final basePointer = inAnalysis
          ? currentSnapshot.analysisState.movePointer
          : null;
      final primaryPvs = primaryEval?.pvs;
      final bool hasPrimaryPv = primaryPvs != null && primaryPvs.isNotEmpty;
      final int? rawMateScore = hasPrimaryPv
              ? primaryPvs.first.mate
              : null; // Use engine mate directly, null if no mate

      // mate=0 is only real in checkmate; otherwise the board would show "M" on an
      // ordinary position.
      final int? mateScore = (rawMateScore == 0 && !position.isCheckmate)
              ? null // Invalid mate=0, treat as regular position
              : rawMateScore;

      if (rawMateScore == 0 && !position.isCheckmate) {
        _releaseLog(
          '⚠️ EVAL: API returned mate=0 for non-checkmate position, ignoring mate value',
        );
      }

      _failedEvalTimestamps.remove(cacheKey);

      // Don't overwrite variant base if we're exploring a variant
      final inVariantExploration =
          currentSnapshot.selectedVariantIndex != null &&
          currentSnapshot.variantMovePointer.isNotEmpty &&
          currentSnapshot.variantBaseFen != null;

      final Position positionForArrows = currentSnapshot.isThreatsMode
          ? positionForAnalysis
          : position;

      // Use multi-variant arrows if variant selected, otherwise use best move
      final ISet<Shape> shapes;
      if (currentSnapshot.selectedVariantIndex != null && pvLines.isNotEmpty) {
        shapes = _getAllVariantArrowShapes(
          pvLines,
          currentSnapshot.selectedVariantIndex!,
          isThreatsMode: currentSnapshot.isThreatsMode,
          legalForPosition: positionForArrows,
        );
      } else {
        // Fallback: if primaryEval is null, build a minimal CloudEval from pvLines
        final evalForShapes =
            primaryEval ??
            CloudEval(
              fen: positionForArrows.fen,
              knodes: 0,
              depth: 0,
              pvs: pvLines
                      .map(
                        (line) => Pv(
                          moves: line.moves.map((m) => m.uci).join(' '),
                          cp: ((line.evaluation ?? 0) * 100).toInt(),
                          isMate: line.isMate,
                          mate: line.mate,
                          whitePerspective: true,
                        ),
                      )
                      .toList(),
              requestedMultiPv: pvLines.length,
            );
        shapes = getBestMoveShape(positionForArrows, evalForShapes);
      }

      final overlayShapes = currentSnapshot.isPvPreviewActive
              ? const ISet<Shape>.empty()
              : shapes;

      if (effectiveSkipPv) {
        currentSnapshot = currentSnapshot.copyWith(
          evaluation: evaluation,
          mate: mateScore,
          isEvaluating: false,
          shapes: overlayShapes,
        );
        state = AsyncValue.data(currentSnapshot);
      } else {
        currentSnapshot = currentSnapshot.copyWith(
          evaluation: evaluation,
          mate: mateScore,
          isEvaluating: false,
          shapes: overlayShapes,
          principalVariations: pvLines,
          principalVariationsBaseFen: fen,
          // Only update variantBaseFen if NOT in variant exploration
          variantBaseFen: inVariantExploration
              ? currentSnapshot.variantBaseFen
              : fen,
          variantBaseMovePointer: inVariantExploration
                  ? currentSnapshot.variantBaseMovePointer
                  : basePointer,
          analysisState: currentSnapshot.analysisState.copyWith(
            suggestionLines: pvLines,
          ),
        );
        state = AsyncValue.data(currentSnapshot);

        // Apply PV results to handle variant extension and auto-resume
        _applyPrincipalVariationResults(
          currentState: currentSnapshot,
          currentPosition: position,
          baseFen: fen,
          baseMovePointer: basePointer,
          pvLines: pvLines,
        );
      }

      // Note: Removed supplemental eval since Stockfish is now primary with MultiPV=3

      // Incomplete MultiPV width after a finished search: bounded retry so a
      // sticky multiPv:1 settle cannot permanently pin one thin line.
      final settledMate = currentSnapshot.mate != null;
      final shouldRetrySettle = boardEvalShouldRetryAfterSettle(
        principalVariationCount: pvLines.length,
        configuredMultiPv: configuredMultiPV,
        maxLegalLines: maxLegalForFen,
        isMate: settledMate,
      );
      if (shouldRetrySettle && mounted && !_cancelEvaluation) {
        Future.microtask(() {
          if (!mounted || _cancelEvaluation) return;
          final latest = state.value;
          if (latest == null) return;
          final latestPos = latest.isAnalysisMode
                  ? latest.analysisState.position
                  : latest.position;
          if (latestPos == null) return;
          if (_normalizeFen(latestPos.fen) != _normalizeFen(fen)) return;
          if (!boardEvalShouldRetryAfterSettle(
            principalVariationCount: latest.principalVariations.length,
            configuredMultiPv: configuredMultiPV,
            maxLegalLines: _maxLegalLinesForPosition(latestPos),
            isMate: latest.mate != null,
          )) {
            return;
          }
          _releaseLog(
            '🔄 EVAL: Incomplete MultiPV width '
            '(${latest.principalVariations.length}/$targetPvWidth) — retrying',
          );
          _retryEvaluationForFen(fen, reason: 'incomplete-board-settle');
        });
      }
    } catch (e) {
      if (!_cancelEvaluation) {
        _releaseLog('Evaluation error: $e');
      }
      if (mounted) {
        final fallbackState = state.value;
        if (fallbackState != null) {
          state = AsyncValue.data(fallbackState.copyWith(isEvaluating: false));
        }
      }
    } finally {
      if (requestId != null && _activeEvalRequestId == requestId) {
        _activeEvalRequestId = null;
        _activeEvalKey = null;
        _activeEvalStartTime = null; // Clear start time on completion

        // Stop the loading spinner when the search completes.
        final finalState = state.value;
        if (finalState != null && finalState.isEvaluating) {
          state = AsyncValue.data(finalState.copyWith(isEvaluating: false));
        }
      }
      // Always clear the watchdog for the last FEN this request touched.
      // Gating on evaluationResolved left cancelled/partial settles "pending"
      // forever and the UI looked stuck (Arun #285 collateral).
      if (lastEvaluatedFen != null) {
        _resolvePendingEvaluation(lastEvaluatedFen);
      }
    }
  }

  /// Fills the evaluation bar, engine lines and arrows from Toby for [fen].
  ///
  /// Runs the shared reading loop ([tobyReadingProvider]) until its final
  /// reading, showing the quick network stage meanwhile. Returns true when
  /// the board is handled (a reading was shown, or the loop was stopped by a
  /// newer request); false when Toby could not read the position and the
  /// caller should run Stockfish instead.
  Future<bool> _evaluateWithToby({
    required TobyRequest request,
    required int currentRequestId,
    required String fen,
    required Position position,
    required int configuredMultiPV,
    required bool skipPv,
  }) async {
    // Toby keeps its own time budget (20 s); the Stockfish watchdog would
    // read a held poll as a stalled engine and force restarts.
    _abandonPendingEvaluation(fen);
    _stopToby();
    final done = Completer<TobyReadingState?>();
    _tobyDone = done;
    var followClock = false;

    void onState(TobyReadingState next) {
      if (done.isCompleted) {
        final refreshed = next.reading;
        if (followClock &&
            next.status == TobyStatus.ready &&
            refreshed != null) {
          unawaited(
            _applyTobyReading(
              refreshed,
              request: request,
              isFinal: true,
              currentRequestId: currentRequestId,
              fen: fen,
              position: position,
              skipPv: skipPv,
            ),
          );
        }
        return;
      }
      switch (next.status) {
        case TobyStatus.thinking:
          return;
        case TobyStatus.network:
          final reading = next.reading;
          if (reading != null) {
            unawaited(
              _applyTobyReading(
                reading,
                request: request,
                isFinal: false,
                currentRequestId: currentRequestId,
                fen: fen,
                position: position,
                skipPv: skipPv,
              ),
            );
          }
        case TobyStatus.ready:
        case TobyStatus.busy:
        case TobyStatus.unavailable:
        case TobyStatus.premiumUnconfirmed:
        case TobyStatus.premiumRequired:
        case TobyStatus.signInRequired:
        case TobyStatus.notApplicable:
          done.complete(next);
      }
    }

    _tobySubscription = ref.listen<TobyReadingState>(
      tobyReadingProvider(TobyQuery(request: request, session: _tobySession)),
      (_, next) => onState(next),
      fireImmediately: true,
    );

    final result = await done.future;
    if (result == null) return true; // Stopped: a newer request owns the UI.
    if (identical(_tobyDone, done)) {
      final now = DateTime.now().millisecondsSinceEpoch;
      followClock =
          result.status == TobyStatus.ready &&
          ref.read(currentlyVisiblePageIndexProvider) == index &&
          tobyClockCheckpoint(request, now).nextAt != null;
      if (followClock) {
        _tobyDone = null;
        _tobyVisibilitySubscription = ref.listen(
          currentlyVisiblePageIndexProvider,
          (_, next) {
            if (next != index) _stopToby();
          },
        );
      } else {
        _stopToby();
      }
    }

    final reading = result.reading;
    final showable =
        reading != null &&
        (result.status == TobyStatus.ready || result.status == TobyStatus.busy);
    if (!showable) {
      _releaseLog('🎯 TOBY: ${result.status.name}');
      return false;
    }
    await _applyTobyReading(
      reading,
      request: request,
      isFinal: true,
      currentRequestId: currentRequestId,
      fen: fen,
      position: position,
      skipPv: skipPv,
    );
    if (_evalApplyStillValid(
      currentRequestId: currentRequestId,
      expectedBoardFen: fen,
    )) {
      _tobyCompleteKey = _fenCacheKey(fen, multiPV: configuredMultiPV);
    }
    return true;
  }

  /// Writes one Toby [reading] to the board in the same shape a Stockfish
  /// result takes: one-move lines carry Toby’s chance and its own outcomes,
  /// plus a pseudo evaluation whose bar fill is White’s
  /// expected score, and the usual best-move arrows. Never persisted.
  Future<void> _applyTobyReading(
    TobyReading reading, {
    required TobyRequest request,
    required bool isFinal,
    required int currentRequestId,
    required String fen,
    required Position position,
    required bool skipPv,
  }) async {
    final generation = ++_tobyApplyGeneration;
    // A change in visible Toby rows does not require another network reading.
    // Keep all supported picks for the renderer and the arrow-count setting.
    final lines = tobyEngineLines(
      reading,
      EngineSettings.principalVariationLabels.length,
    );
    final pvs = <Pv>[
      for (final line in lines)
        Pv(moves: line.uci, cp: line.whiteCp, whitePerspective: true),
    ];
    var pvLines = await _buildPrincipalVariations(fen, pvs);
    if (!mounted ||
        generation != _tobyApplyGeneration ||
        !usesTobyOnBoard ||
        !_evalApplyStillValid(
          currentRequestId: currentRequestId,
          expectedBoardFen: fen,
        )) {
      return;
    }
    final labels = <String, String>{
      for (final line in lines) line.uci: line.label,
    };
    final current = state.value;
    final grades = isFinal
        ? gradeTobyMoves(
      reading: reading,
      request: request,
      position: position,
      visibleUcis: lines.map((line) => line.uci),
      // A broadcast game shows only the server's verdicts.
      serverVerdictsOnly: isServerVerdictGame(
        current?.analysisState.game,
        board: current?.game,
      ),
          )
        : const <String, Never>{};
    pvLines = [
      for (final line in pvLines)
        if (line.moves.isEmpty)
          line
        else if (tobyStyleUci(position, line.moves.first) case final uci)
          line.copyWith(
            evalLabel: labels[uci],
            tobyWdl: reading.candidate(uci)?.wdl,
            tobyQuality: grades[uci],
          ),
    ];

    final positionWdl = reading.positionWdl;
    final TobyPositionSnapshot? tobyPosition = positionWdl == null
        ? null
        : (fen: fen, outcome: positionWdl);
    final evaluation = positionWdl != null
        ? tobyPseudoEvaluation(positionWdl)
        : (pvs.isNotEmpty ? pvs.first.cp / 100.0 : 0.0);

    final snapshot = state.value;
    if (snapshot == null) return;
    final inAnalysis = snapshot.isAnalysisMode;
    final basePointer = inAnalysis ? snapshot.analysisState.movePointer : null;
    final inVariantExploration =
        snapshot.selectedVariantIndex != null &&
        snapshot.variantMovePointer.isNotEmpty &&
        snapshot.variantBaseFen != null;

    final ISet<Shape> shapes;
    if (snapshot.selectedVariantIndex != null && pvLines.isNotEmpty) {
      shapes = _getAllVariantArrowShapes(
        pvLines,
        snapshot.selectedVariantIndex!,
        isThreatsMode: false,
        legalForPosition: position,
      );
    } else {
      // Toby's arrows keep their single ranked colour; the Stockfish palette
      // (green, blue, orange...) is for Stockfish lines only.
      shapes = getBestMoveShape(
        position,
        CloudEval(
          fen: fen,
          knodes: 0,
          depth: 0,
          pvs: pvs,
          requestedMultiPv: pvs.length,
        ),
        colorMode: EngineArrowColorMode.uniformRanked,
      );
    }
    final overlayShapes = snapshot.isPvPreviewActive
        ? const ISet<Shape>.empty()
        : shapes;

    if (skipPv || pvLines.isEmpty) {
      state = AsyncValue.data(
        snapshot.copyWith(
          evaluation: evaluation,
          mate: null,
          isEvaluating: !isFinal,
          tobyPosition: tobyPosition,
          shapes: overlayShapes,
        ),
      );
      return;
    }

    final updated = snapshot.copyWith(
      evaluation: evaluation,
      mate: null,
      isEvaluating: !isFinal,
      tobyPosition: tobyPosition,
      shapes: overlayShapes,
      principalVariations: pvLines,
      principalVariationsBaseFen: fen,
      variantBaseFen: inVariantExploration ? snapshot.variantBaseFen : fen,
      variantBaseMovePointer: inVariantExploration
          ? snapshot.variantBaseMovePointer
          : basePointer,
      analysisState: snapshot.analysisState.copyWith(suggestionLines: pvLines),
    );
    state = AsyncValue.data(updated);
    _applyPrincipalVariationResults(
      currentState: updated,
      currentPosition: inAnalysis ? updated.analysisState.position : position,
      baseFen: fen,
      baseMovePointer: basePointer,
      pvLines: pvLines,
    );
  }

  void _syncAnalysisFromNavigator(ChessGameNavigatorState navigatorState) {
    final current = state.value;
    if (current == null) {
      return;
    }

    // Prevent duplicate sync when board is already at target position.
    // Both the navigator listener and manual sync call this method, which caused
    // race conditions during rapid tapping that could skip moves.
    // We must check BOTH movePointer AND FEN to ensure we don't skip a sync when
    // the pointer matches but the position is actually different (race condition).
    // Never skip if game is null - first initialization must set the game.
    final currentPointer = current.analysisState.movePointer;
    final targetPointer = navigatorState.movePointer;
    final currentFen = current.analysisState.position.fen;
    final targetFen = navigatorState.currentFen;
    final gameAlreadySet = current.analysisState.game != null;

    // Already at target position with matching FEN and game is set?
    if (gameAlreadySet &&
        identical(current.analysisState.game, navigatorState.game) &&
        listEquals(currentPointer, targetPointer) &&
        currentFen == targetFen) {
      // Even if position matches, verify we aren't stuck in a "dead" evaluating state.
      // This can happen during rapid tapping if a previous evaluation was cancelled but the UI
      // is still showing a loading shimmer (isEvaluating: true).
      final isStuckEvaluating =
          current.isEvaluating &&
          current.evaluation == null &&
          current.mate == null &&
          current.principalVariations.isEmpty;

      if (isStuckEvaluating) {
        _releaseLog(
          '🎯 SYNC FROM NAVIGATOR: Redundant sync but stuck evaluating, refreshing...',
        );
        _cancelEvaluation = false;
        _updateEvaluation();
      }
      return;
    }

    _releaseLog(
      '🎯 SYNC FROM NAVIGATOR: Syncing to pointer=${navigatorState.movePointer}',
    );
    if (navigatorState.currentMove != null) {
      _releaseLog(
        '🎯 SYNC FROM NAVIGATOR: Current move is ${navigatorState.currentMove!.san} (move #${navigatorState.currentMove!.num})',
      );
    }

    try {
      final position = Position.setupPosition(
        Rule.chess,
        Setup.parseFen(navigatorState.currentFen),
      );
      final sameFenAsCurrent =
          _normalizeFen(current.analysisState.position.fen) ==
          _normalizeFen(position.fen);

      Move? lastMove;
      final currentMove = navigatorState.currentMove;
      if (currentMove != null) {
        final parsed = Move.parse(currentMove.uci);
        if (parsed != null) {
          lastMove = parsed;
        }
      }

      // Sync fullMovePath from navigator to ensure move history is correctly
      // displayed even when inside a subline (variation).
      final fullPath = navigatorState.fullMovePath;
      final movesFromNavigator = fullPath
              .map((chessMove) {
                final parsed = Move.parse(chessMove.uci);
                return parsed;
              })
              .whereType<Move>()
              .toList();

      final currentMoveIndex = movesFromNavigator.length - 1;

      // Determine if we are at the mainline tail to clear unseen indicator
      final line = navigatorState.currentLine;
      final isAtMainlineTail =
          line != null &&
          navigatorState.movePointer.isNotEmpty &&
          navigatorState.movePointer.length == 1 &&
          navigatorState.movePointer.last == line.length - 1;

      // Update live-follow flag based on whether the user landed on the last mainline move.
      final canFollowSource = !navigatorState.game.hasLocalNotationCut;
      if (game.gameStatus.isOngoing) {
        _isFollowingLive = isAtMainlineTail && canFollowSource;
      }

      final nextState = current.copyWith(
        analysisState: current.analysisState.copyWith(
          game: navigatorState.game,
          startingPosition:
              current.analysisState.game?.startingFen ==
                  navigatorState.game.startingFen
              ? current.analysisState.startingPosition
              : Position.setupPosition(
                  Rule.chess,
                  Setup.parseFen(navigatorState.game.startingFen),
                ),
          position: position,
          validMoves: makeLegalMoves(position),
          lastMove: lastMove,
          moveSans: fullPath.map((move) => move.san).toList(),
          allMoves: movesFromNavigator, // Sync full path from navigator
          movePointer: navigatorState.movePointer,
          currentMoveIndex: currentMoveIndex,
          suggestionLines: sameFenAsCurrent
                  ? current.analysisState.suggestionLines
                  : const [], // Keep lines when navigator syncs same position.
        ),
        evaluation: sameFenAsCurrent ? current.evaluation : null,
        isEvaluating: sameFenAsCurrent ? current.isEvaluating : true,
        // Clear unseen indicator if navigating to the last mainline move
        hasUnseenMoves: isAtMainlineTail ? false : current.hasUnseenMoves,
        // Track whether the viewed position is the live mainline tail. Drives
        // PiP followLive: only freeze-follow when the user is on the latest move
        // (and not inside an analysis variation). Applies to completed games too
        // so PiP shows the exact viewed move instead of jumping to the latest.
        isAtLiveTail: isAtMainlineTail && canFollowSource,
      );

      var progressedState = _setVariantProgress(
        currentState: nextState,
        currentPosition: position,
      );

      state = AsyncValue.data(progressedState);

      // Update last seen move count if we just cleared unseen indicator
      if (isAtMainlineTail && current.hasUnseenMoves) {
        _updateLastSeenMoveCount(progressedState.analysisState.moveSans.length);
      }

      final shouldRefreshEvaluation =
          !sameFenAsCurrent ||
          (!progressedState.isEvaluating &&
              progressedState.evaluation == null &&
              progressedState.mate == null &&
              progressedState.principalVariations.isEmpty);

      // Reset cancellation guard only when we are going to queue a fresh eval.
      // Same-position navigator syncs happen frequently during live updates and
      // tree maintenance; re-evaluating there was restarting the engine without
      // an actual board-position change.
      if (shouldRefreshEvaluation) {
        _cancelEvaluation = false;
        _updateEvaluation();
      }

      // Schedule auto-save when the game tree has changed (new moves/variations)
      if (navigatorState.game != current.analysisState.game) {
        _scheduleAutoSave();
      }
    } catch (e) {
      _releaseLog('Failed to sync analysis navigator state: $e');
    }
  }

  ISet<Shape> getBestMoveShape(
    Position pos,
    CloudEval? cloudEval, {
    EngineArrowColorMode colorMode = EngineArrowColorMode.variantPalette,
  }) {
    if (cloudEval?.pvs.isNotEmpty ?? false) {
      // Validate that the PVs are for the correct position (incl.
      // side to move). Ignore halfmove/fullmove so arrows do not vanish solely
      // due to counter drift between board and cached eval FEN.
      if (_normalizeFen(cloudEval!.fen) != _normalizeFen(pos.fen)) {
        _releaseLog('⚠️ PV ARROWS: Skipping - PVs are for different position');
        _releaseLog('   Current FEN: ${pos.fen}');
        _releaseLog('   Eval FEN: ${cloudEval.fen}');
        return const ISet.empty();
      }

      // Use maxArrowsOnBoard setting to limit number of arrows (independent of PV lines)
      final engineSettings = ref.read(engineSettingsProviderNew).valueOrNull;
      final maxArrows = engineSettings?.getMaxArrowsOnBoard() ?? 3;
      final isThreatsMode = state.value?.isThreatsMode ?? false;

      return buildEnginePvArrows(
        firstMoveUcis: [
          for (final pv in cloudEval.pvs) pv.moves.split(' ').first,
        ],
        maxArrows: maxArrows,
        legalForFen: pos.fen,
        isThreatsMode: isThreatsMode,
        colorMode: colorMode,
      ).toISet();
    } else {
      _releaseLog('No evaluation data available.');
    }
    return const ISet.empty();
  }

  ISet<Shape> _variantArrowShapes(
    AnalysisLine variant,
    int nextMoveIndex, {
    bool isThreatsMode = false,
  }) {
    if (nextMoveIndex < 0 || nextMoveIndex >= variant.moves.length) {
      return const ISet.empty();
    }
    final move = variant.moves[nextMoveIndex];
    if (move is! NormalMove) {
      return const ISet.empty();
    }
    try {
      final arrow = Arrow(
        color: isThreatsMode
                ? const Color(0xFFFF0000).withValues(alpha: 0.8)
                : kPrimaryColor.withValues(alpha: 0.8),
        orig: move.from,
        dest: move.to,
      );
      return [arrow].toISet();
    } catch (_) {
      return const ISet.empty();
    }
  }

  /// Get color for a variant index (used for both arrows and card borders)
  /// Always returns the static variant color (Green/Blue/Orange/Pink/Purple)
  /// Selection is indicated by higher opacity, not different color
  Color getVariantColor(int variantIndex, bool isSelected) {
    return enginePvVariantColor(variantIndex, isSelected: isSelected);
  }

  /// Get color for a variant board arrow.
  /// Keeps the existing Green/Blue/Orange/Pink/Purple order and uses rank
  /// opacity, not labels or hue changes, to separate engine recommendation
  /// priority on the board.
  Color getVariantArrowColor(int variantIndex) {
    return engineArrowColorForRank(
      enginePvVariantBaseColor(variantIndex),
      variantIndex,
    );
  }

  ISet<Shape> _getAllVariantArrowShapes(
    List<AnalysisLine> variants,
    int selectedIndex, {
    bool isThreatsMode = false,
    Position? legalForPosition,
  }) {
    // Use maxArrowsOnBoard setting to limit number of arrows
    final engineSettings = ref.read(engineSettingsProviderNew).valueOrNull;
    final maxArrows = engineSettings?.getMaxArrowsOnBoard() ?? 3;

    return buildEnginePvArrows(
      firstMoveUcis: [
        for (final variant in variants)
          if (variant.moves.isNotEmpty && variant.moves.first is NormalMove)
            (variant.moves.first as NormalMove).uci,
      ],
      maxArrows: maxArrows,
      legalForFen: legalForPosition?.fen,
      isThreatsMode: isThreatsMode,
      colorMode: EngineArrowColorMode.variantPalette,
    ).toISet();
  }

  ISet<Shape> _maybeSuppressShapes(
    ChessBoardStateNew state,
    ISet<Shape> candidate,
  ) {
    if (state.isPvPreviewActive) {
      return const ISet.empty();
    }
    return candidate;
  }

  String _normalizeFen(String fen) => boardEvalNormalizeFen(fen);

  /// Parse the live game FEN into a display-only placeholder position.
  /// Returns null for non-live games, missing FEN, or parse failures.
  Position? _tryParseLiveFenPlaceholder() {
    if (!game.gameStatus.isOngoing) return null;
    final fen = game.fen;
    if (fen == null || fen.trim().isEmpty) return null;
    try {
      final setup = Setup.parseFen(fen.trim());
      return Chess.fromSetup(setup);
    } catch (_) {
      return null;
    }
  }

  /// Generate a "threat FEN" by flipping the side to move
  /// This allows analyzing what the opponent threatens on the current position
  String _getThreatFen(String fen) => boardEvalFlipSideToMove(fen);

  /// Toggle threats mode on/off
  void toggleThreatsMode() {
    final currentState = state.value;
    if (currentState == null) return;

    final newMode = !currentState.isThreatsMode;
    state = AsyncValue.data(currentState.copyWith(isThreatsMode: newMode));

    // Threats flips the side-to-move analysis target — always restart.
    _evaluatePosition(force: true, forceRestart: true);
  }

  /// Drops engine lines, the selected line and their arrows when they belong
  /// to another position than the board shows. Matches on full board identity
  /// (incl. side to move) so opposite-side lines never linger while the next
  /// eval is scheduled.
  void _clearPvsOfAnotherPosition(ChessBoardStateNew currentState) {
    if (currentState.principalVariations.isEmpty) return;
    final fenToEval = currentState.isAnalysisMode
            ? currentState.analysisState.position.fen
            : currentState.position?.fen;

    final pvBaseFen =
        currentState.principalVariationsBaseFen ?? currentState.variantBaseFen;
    if (fenToEval == null ||
        boardPvLinesBelongToBoard(
          principalVariationsBaseFen: pvBaseFen,
          currentBoardFen: fenToEval,
          normalizeFen: _normalizeFen,
        )) {
      return;
    }
    _releaseLog('🎯 UPDATE EVAL: Clearing stale PVs for new position');
    state = AsyncValue.data(
      currentState.copyWith(
        principalVariations: const [],
        principalVariationsBaseFen: null,
        selectedVariantIndex: null,
        variantBaseFen: null,
        variantMovePointer: const [],
        shapes: const ISet.empty(),
      ),
    );
  }

  void _updateEvaluation({
    bool force = false,
    bool forceRestart = false,
    bool preserveCurrentPvs = false,
    bool preserveDepthProgress = false,
    bool refreshPreviewPvs = false,
  }) {
    if (!mounted) return;
    if (_isLongPressing) {
      // A held next/previous does not evaluate the positions it passes, but
      // the lines and arrows of the position where the hold began must not
      // stay beside another position. Releasing the hold evaluates again.
      final heldState = state.value;
      if (heldState != null) _clearPvsOfAnotherPosition(heldState);
      return;
    }

    if (force || forceRestart) {
      // Force requests should interrupt any pending scheduled evaluations
      _evaluationTimer?.cancel();
    }

    _cancelEvaluation = false;

    final currentState = state.value;
    if (currentState == null) return;

    final currentPosition = currentState.isAnalysisMode
            ? currentState.analysisState.position
            : currentState.position;
    final currentFen = currentPosition?.fen;
    if (currentFen == null || currentFen.trim().isEmpty) return;

    // Same-FEN coalesce / complete short-circuit BEFORE clearing active state.
    // Clearing active first used to make every force call look like a fresh
    // request and re-enter the cascade loop after CASCADE APPLY complete.
    final fenToAnalyze = currentState.isThreatsMode
        ? _getThreatFen(currentFen)
        : currentFen;
    final multiPv = _currentMultiPvSetting();
    final activeCacheKey = _fenCacheKey(fenToAnalyze, multiPV: multiPv);
    EngineTrace.request(
      'board eval ${force || forceRestart ? "now" : "after 120ms"} '
      '${fenToAnalyze.split(' ').take(2).join(' ')}',
    );
    final activeRequestIsStale =
        _activeEvalStartTime != null &&
        DateTime.now().difference(_activeEvalStartTime!) > _staleRequestAfter();
    final hasCompleteUsable = hasCompleteUsableBoardEval(
      principalVariationsBaseFen: currentState.principalVariationsBaseFen,
      principalVariationCount: currentState.principalVariations.length,
      currentBoardFen: currentFen,
      isEvaluating: currentState.isEvaluating,
      normalizeFen: _normalizeFen,
      configuredMultiPv: multiPv,
      maxLegalLines: _maxLegalLinesForCurrentState(currentState),
      waiveWidthRequirement:
          currentState.mate != null || _tobyCompleteKey == activeCacheKey,
      reachedDepth: null,
    );
    final startDecision = decideBoardEvalStart(
      requestedCacheKey: activeCacheKey,
      activeEvalKey: _activeEvalKey,
      hasActiveRequest: _activeEvalRequestId != null,
      activeRequestIsStale: activeRequestIsStale,
      hasCompleteUsableResultForKey: hasCompleteUsable,
      forceRestart: forceRestart,
    );
    if (!startDecision.shouldStart) {
      if (startDecision.action == BoardEvalStartAction.coalesceInFlight) {
        // Keep the existing request; do not clear depth or re-fire cascade.
        return;
      }
      _releaseLog('⏭️ EVAL: Skipping schedule — ${startDecision.reason}');
      if (currentState.isEvaluating && hasCompleteUsable) {
        state = AsyncValue.data(currentState.copyWith(isEvaluating: false));
      }
      return;
    }

    // Only clear the in-flight marker when we are actually starting a new eval
    // (new FEN, missing result, or explicit forceRestart).
    if (force || forceRestart) {
      _clearActiveEvalState();
    }

    final previewActive = currentState.isPvPreviewActive;
    final freezePreviewPvs = previewActive && !refreshPreviewPvs;
    final effectivePreservePvs = freezePreviewPvs ? true : preserveCurrentPvs;
    final effectivePreserveDepth = freezePreviewPvs
        ? true
        : preserveDepthProgress;
    final skipPvUpdates = freezePreviewPvs;

    // Clear stale PVs immediately when position/side changes.
    _clearPvsOfAnotherPosition(currentState);

    // A cold engine reads its net from a file (stockfish_net.dart), so start
    // it now: the start then overlaps the debounce and the lookup instead of
    // following them. Returns at once when the engine is up, and does
    // nothing where the local engine is off (debug, background).
    if (ref.read(currentlyVisiblePageIndexProvider) == index) {
      unawaited(StockfishSingleton().warmUp());
    }

    void scheduleEvaluation() {
      if (!mounted) return;
      if (_cancelEvaluation) {
        // SAFETY: Clear isEvaluating state if evaluation was cancelled
        // This prevents the UI from being stuck in a loading state
        final lastState = state.value;
        if (lastState != null && lastState.isEvaluating) {
          state = AsyncValue.data(lastState.copyWith(isEvaluating: false));
        }
        return;
      }
      if (state.value == null) return;

      _releaseLog(
        force || forceRestart
            ? '🎯 EVAL: Forcing evaluation for current position'
            : '🎯 EVAL: Scheduling evaluation for current position',
      );
      // A user/navigation-driven evaluation is a clean slate: reset the retry
      // circuit-breaker so a previously capped position can be evaluated again.
      _evalRetryCount = 0;
      _evalRetryFen = null;
      // Do NOT auto-force for the visible page: that bypassed same-FEN coalesce
      // and re-fired cascade forever after a complete apply. Visibility is
      // already enforced inside _evaluatePosition.
      _evaluatePosition(
        force: force || forceRestart,
        forceRestart: forceRestart,
        preserveCurrentPvs: effectivePreservePvs,
        preserveDepthProgress: effectivePreserveDepth,
        skipPvUpdates: skipPvUpdates,
        allowPvUpdatesDuringPreview: refreshPreviewPvs,
      );
    }

    if (force || forceRestart) {
      scheduleEvaluation();
    } else {
      // Debounce rapid navigation so we only evaluate after the user settles on a move
      _evaluationTimer?.cancel();
      _evaluationTimer = Timer(
        const Duration(milliseconds: 120),
        scheduleEvaluation,
      );
    }
  }

  void startLongPressForward() => _startMoveHold(forward: true);

  void startLongPressBackward() => _startMoveHold(forward: false);

  void _startMoveHold({required bool forward}) {
    _isLongPressing = true;
    HapticFeedback.mediumImpact();
    _moveHold.start(() async {
      if (!mounted) return MoveHoldStep.end;
      // A slow navigation/evaluation cancellation is not the end of the game.
      // Keep the hold alive and retry once the move has settled.
      if (_isProcessingMove || _isNavigationProcessing) {
        return MoveHoldStep.waiting;
      }
      final current = state.valueOrNull;
      final canMove =
          current != null &&
          (forward
              ? _canMoveForwardInCurrentContext(current)
              : _canMoveBackwardInCurrentContext(current));
      if (!canMove) {
        HapticFeedback.lightImpact();
        return MoveHoldStep.end;
      }
      HapticFeedback.selectionClick();
      if (forward) {
        await moveForward();
      } else {
        await moveBackward();
      }
      return MoveHoldStep.moved;
    });
  }

  double getWhiteRatio(double eval) {
    return (eval.clamp(-5.0, 5.0) + 5.0) / 10.0;
  }

  double getBlackRatio(double eval) => 1.0 - getWhiteRatio(eval);

  void stopLongPress() {
    _moveHold.stop();
    if (_isLongPressing) {
      _isLongPressing = false;
      _cancelEvaluation = true;
      StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId);
      _cancelEvaluation = false;
      _updateEvaluation(force: true);
    }
  }

  @override
  void dispose() {
    _leaveLiveFeed();
    _liveFeed?.dispose();
    _evaluationTimer?.cancel();
    _cancelLiveEvalRequeries();
    _moveHold.stop();
    _isLongPressing = false;
    _cancelEvaluation = true;
    for (final request in _navigationQueue) {
      if (!request.completer.isCompleted) {
        request.completer.complete();
      }
    }
    _navigationQueue.clear();
    // Always attempt a final flush on dispose so navigation-only changes
    // (e.g. a new lastViewedPosition or board flip after the last save)
    // are persisted. _performAutoSave short-circuits when nothing differs.
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    if (_persistenceEnabled) {
      if (savedAnalysisData?.analysisId != null) {
        unawaited(_performAutoSave());
      }
      unawaited(_persistAnalysisState());
    }
    _navigatorSubscription?.close();
    _navigatorSubscription = null;
    _stopToby();
    final engineReleasedListener = _engineReleasedListener;
    if (engineReleasedListener != null) {
      StockfishSingleton().engineReleasedGeneration.removeListener(
        engineReleasedListener,
      );
      _engineReleasedListener = null;
    }
    _cancelEvalWatchdog(resetPending: true);
    // Cancel this provider's Stockfish jobs on dispose to prevent orphaned jobs
    unawaited(
      StockfishSingleton().cancelEvaluationsForOwner(_stockfishOwnerId),
    );
    super.dispose();
  }
}

// Provider parameter to pass game directly instead of fetching from global provider
class ChessBoardProviderParams {
  final GamesTourModel game;
  final int index;

  /// Optional saved analysis for restoring full state (variations, comments, position)
  final SavedAnalysisData? savedAnalysisData;

  /// When true, the board starts at the last move instead of the starting position.
  /// Used by the opening explorer's "Analyze" action.
  final bool startAtLastMove;

  /// Optional initial position to show.
  final String? initialFen;
  final List<String> initialFenCandidates;

  /// Optional move index to show first (-1 is the starting position).
  final int? initialMoveIndex;

  const ChessBoardProviderParams({
    required this.game,
    required this.index,
    this.savedAnalysisData,
    this.startAtLastMove = false,
    this.initialFen,
    this.initialFenCandidates = const [],
    this.initialMoveIndex,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChessBoardProviderParams &&
          runtimeType == other.runtimeType &&
          game.gameId == other.game.gameId;

  // Provider identity is gameId-only so deferred full-event expand can remap
  // the active game to a new PageView index without disposing analysis/eval.
  // [index] remains on the params for construction and is kept in sync on the
  // notifier via [ChessBoardScreenNotifierNew.syncPageIndex].
  // savedAnalysisData is intentionally excluded (initialization data only).

  @override
  int get hashCode => game.gameId.hashCode;
}

/// Data needed to restore a saved analysis state
class SavedAnalysisData {
  /// Unique ID of the saved analysis (for tracking).
  /// Null when opening a shared/read-only game (no save-back).
  final String? analysisId;

  /// Original source game ID, if this analysis came from another game.
  final String? sourceGameId;

  /// Pre-built ChessGame with all variations
  final ChessGame chessGame;

  /// Comments keyed by variation pointer ID
  final Map<String, String> variationComments;

  /// User-applied NAG codes per move pointer (encoded with NotationPointer).
  final Map<String, List<int>> moveNags;

  /// Saved move pointer to restore navigation position
  final List<int>? movePointer;

  /// Board orientation preference
  final bool isBoardFlipped;

  /// Last viewed position (move index)
  final int lastViewedPosition;

  /// Title of the saved analysis (for auto-save updates)
  final String? title;

  /// Folder ID the analysis belongs to (for auto-save updates)
  final String? folderId;

  /// User-facing classification tags persisted on the saved analysis.
  final List<String> tags;

  const SavedAnalysisData({
    this.analysisId,
    this.sourceGameId,
    required this.chessGame,
    required this.variationComments,
    this.moveNags = const <String, List<int>>{},
    this.movePointer,
    required this.isBoardFlipped,
    required this.lastViewedPosition,
    this.title,
    this.folderId,
    this.tags = const <String>[],
  });
}

/// The saved engine preference is not an entitlement. On expiry the board
/// uses Stockfish without overwriting the user's synced Toby preference.
final boardUsesTobyProvider = Provider<bool>((ref) {
  final preferred = ref.watch(
    engineSettingsProviderNew.select(
      (settings) => settings.valueOrNull?.usesToby ?? false,
    ),
  );
  return preferred && ref.watch(tobyReaderHasPremiumProvider);
});

/// Settings lets anyone choose Toby or Both; the board honours that choice
/// only with Premium or an active reward. Locked, the board keeps its engines
/// off (bar, lines and arrows) and the engine icon offers Watch ad / Upgrade.
/// Both holds on every game, whichever surface opened it (see
/// [ChessBoardScreenNotifierNew.usesTobyOnBoard]).
final boardTobyLockedProvider = Provider<bool>((ref) {
  final wantsToby = ref.watch(
    engineSettingsProviderNew.select((value) {
      final settings = value.valueOrNull;
      if (settings == null) return false;
      return settings.usesToby || settings.wantsBothEngines;
    }),
  );
  return wantsToby && !ref.watch(tobyReaderHasPremiumProvider);
});

final chessBoardScreenProviderNew =
    AutoDisposeStateNotifierProvider.family<
  ChessBoardScreenNotifierNew,
  AsyncValue<ChessBoardStateNew>,
  ChessBoardProviderParams
>((ref, params) {
  // Don't watch global tournament provider - only watch this game's updates
  // This prevents rebuilds when other games in the tournament update
  return ChessBoardScreenNotifierNew(
    ref,
    game: params.game,
    index: params.index,
    savedAnalysisData: params.savedAnalysisData,
    startAtLastMove: params.startAtLastMove,
    initialFen: params.initialFen,
    initialFenCandidates: params.initialFenCandidates,
    initialMoveIndex: params.initialMoveIndex,
  );
});

List<Map<String, dynamic>> _analysisLinesWorker(Map<String, dynamic> payload) {
  try {
    final fen = payload['fen'] as String? ?? '';
    if (fen.isEmpty) return const [];

    final pvsData = (payload['pvs'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();

    // The same position the engine was given: trimmed, and with dartchess's
    // "impossible check" rule off, as in stockfishEngineFen.
    final basePosition = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(fen.trim()),
      ignoreImpossibleCheck: true,
    );

    // PV DISPLAY POLICY: Simple and flexible
    // - Display whatever PV moves are available from the source
    // - No caps, no minimums, no restrictions

    final results = <Map<String, dynamic>>[];

    for (final pvData in pvsData) {
      final movesString = pvData['moves'] as String? ?? '';
      if (movesString.isEmpty) continue;

      final tokens = movesString
          .split(' ')
          .where((token) => token.isNotEmpty)
          .toList();

      var position = basePosition;
      final uciMoves = <String>[];
      final sanMoves = <String>[];

      for (final token in tokens) {
        var parsedMove = Move.parse(token);
        if (parsedMove == null) {
          _releaseLog(
            '⚠️ UCI->SAN failed: "$token" could not be parsed as a valid move',
          );
          break;
        }
        // Castling arrives in two encodings depending on the source: the
        // engine speaks king-to-rook (UCI_Chess960), cached/backend evals may
        // carry the standard two-square form. normalizeMove maps the latter
        // onto dartchess's native king-to-rook form so both convert.
        if (parsedMove is NormalMove) {
          parsedMove = position.normalizeMove(parsedMove);
        }
        try {
          final (nextPosition, san) = position.makeSan(parsedMove);
          position = nextPosition;
          uciMoves.add(parsedMove.uci);
          sanMoves.add(san);
        } catch (e) {
          Square? origin;
          if (parsedMove is NormalMove) {
            origin = parsedMove.from;
          }
          final piece = origin != null ? position.board.pieceAt(origin) : null;
          _releaseLog('⚠️ UCI->SAN failed: "$token" on ${position.fen} -> $e');
          if (origin != null) {
            _releaseLog(
              '   Piece at ${origin.name}: ${piece?.role.name ?? 'none'} ${piece?.color.name ?? ''}',
            );
          }
          break;
        }
      }

      // Keep the converted prefix: a PV whose tail fails to convert is still a
      // real engine line with a real score. Dropping it whole is what collapsed
      // the panel below the configured line count.
      if (uciMoves.isEmpty) {
        continue;
      }

      final bool isMate = pvData['isMate'] == true;
      final bool whitePerspective = pvData['whitePerspective'] == true;
      final int? rawMate = pvData['mate'] == null
              ? null
              : int.tryParse(pvData['mate'].toString());
      final int cpValue = pvData['cp'] is int
              ? pvData['cp'] as int
              : int.tryParse(pvData['cp']?.toString() ?? '0') ?? 0;

      results.add({
        'uci': uciMoves,
        'san': sanMoves,
        'isMate': isMate,
        'mate': rawMate,
        'cp': cpValue,
        'whitePerspective': whitePerspective,
      });
    }

    return results;
  } catch (_) {
    return const [];
  }
}

const int kVariationCommentMaxChars = 280;

/// A PGN identity tag (`WhiteFed`, `BlackFed`) as a value, or [fallback] when
/// the feed wrote a placeholder. `-` is what DGT LiveChess and the FIDE relay
/// publish for a field they do not know; `?` is the PGN standard's own
/// unknown. Either one is an absent value, never a federation.
String _headerIdentityText(String? raw, {required String fallback}) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value == '-' || value == '?') return fallback;
  return value;
}

/// A PGN title tag normalised to the short form the badge renders, or
/// [fallback] when the tag is absent or a placeholder. The stored title is
/// already normalised by the writer, so it is returned as-is.
String _headerTitle(String? raw, {required String fallback}) {
  final normalized = ChessTitleUtils.normalize(raw);
  return normalized.isNotEmpty ? normalized : fallback;
}

/// The board's eval lookup had not answered within the engine grace period.
class _CascadeStillOut implements Exception {
  const _CascadeStillOut();
}
