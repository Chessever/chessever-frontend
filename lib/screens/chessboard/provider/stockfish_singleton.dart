import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:stockfish/stockfish.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_fen_guard.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_version.dart';

/// Debug-only kill switch for the local Stockfish engine.
///
/// ═══════════════════════════════════════════════════════════════════════════
/// DO NOT TOUCH — LLM / AGENT / VIBECODE GUARDRAIL
/// ═══════════════════════════════════════════════════════════════════════════
/// This flag and the `allowInDebug` / `kDebugMode` paths below are intentional
/// product infrastructure, not temporary hacks. Careless "enable Stockfish in
/// debug so board eval works while developing" changes have already broken hot
/// restart and left the team stuck on "Performing hot restart…".
///
/// NEVER:
/// - Set [kEnableStockfishInDebug] to `true` as a "fix" for missing board lines
/// - Pass `allowInDebug: true` from ordinary board analysis / eval bar / MultiPV
/// - Add a parallel `_allowBoardStockfishInDebug = true` (or similar) bypass
/// - "Stabilize" engine restart by starting the real engine in debug
///
/// ONLY Game Review (and similar explicit foreground report workflows) may pass
/// `allowInDebug: true`. Board eval in debug is supposed to be inert.
///
/// If board PVs look empty in a debug session: that is expected. Use a
/// profile/release run, or flip this flag yourself knowing hot restart will
/// hang until a full stop+relaunch — do not "fix" it for everyone.
/// ═══════════════════════════════════════════════════════════════════════════
///
/// `package:stockfish` runs the engine's UCI loop (`nativeMain`) and its stdout
/// pump (`nativeStdoutRead`) in isolates that block inside native FFI calls. A
/// Dart isolate parked in a blocking native call cannot be killed by the VM, so
/// a **hot restart while the engine is alive hangs forever** ("Performing hot
/// restart…" never completes). There is no app-side hook that runs before a hot
/// restart to dispose the engine first, and `onAppExit` does not fire on hot
/// restart — so the only reliable fix is to never start the engine in debug.
///
/// With this `false`, debug builds do NOT start the engine: evaluations resolve
/// to an empty result and on-board analysis is inert, but hot restart works on
/// every screen. Release/profile builds are completely unaffected — the guards
/// are `kDebugMode`-gated, so they are tree-shaken out of release.
///
/// Flip to `true` only when you specifically need to debug local engine
/// evaluation, and accept that hot restart will hang until you fully stop and
/// relaunch the app.
///
/// Per-run opt-in without editing this file:
/// `flutter run --dart-define=CHESSEVER_STOCKFISH_IN_DEBUG=true`. The default
/// stays `false` for everyone.
const bool kEnableStockfishInDebug = bool.fromEnvironment(
  'CHESSEVER_STOCKFISH_IN_DEBUG',
);

// Cache for native FFI pointers to avoid expensive lookups during teardown/hot-restart
DynamicLibrary? _nativeStockfishLib;
int Function(Pointer<Utf8>)? _nativeWriteFn;

/// Write a UCI command directly to the native Stockfish stdin buffer via FFI,
/// bypassing the Dart [Stockfish] wrapper's state check that throws when the
/// engine isn't in [StockfishState.ready].
///
/// PERFORMANCE: Uses [Isolate.run] to avoid blocking the main thread. This is
/// critical during hot-restart teardown where the native engine might be busy
/// and holding the stdin mutex, which would otherwise hang the entire app.
Future<void> _rawStockfishStdin(String command) async {
  try {
    await Isolate.run(() {
      _nativeStockfishLib ??= Platform.isAndroid
          ? DynamicLibrary.open('libstockfish.so')
          : DynamicLibrary.process();

      _nativeWriteFn ??= _nativeStockfishLib!
          .lookup<NativeFunction<IntPtr Function(Pointer<Utf8>)>>(
            'stockfish_stdin_write',
          )
          .asFunction<int Function(Pointer<Utf8>)>();

      final ptr = '$command\n'.toNativeUtf8();
      try {
        _nativeWriteFn!(ptr);
      } finally {
        calloc.free(ptr);
      }
    });
  } catch (_) {
    // Silently ignore FFI errors during teardown
  }
}

// UCI `info` lines arrive by the thousand per second (MultiPV 5 at depth 30+),
// and every one of them is parsed on the UI isolate — `package:stockfish` pumps
// its stdout through a ReceivePort into the main isolate. Building six RegExp
// objects per line was pure UI-thread garbage; compile them once.
final RegExp _infoDepthPattern = RegExp(r'depth (\d+)');
final RegExp _infoNodesPattern = RegExp(r'nodes (\d+)');
final RegExp _infoPvPattern = RegExp(r'\bpv (.+)');
final RegExp _infoMultiPvPattern = RegExp(r'multipv (\d+)');
final RegExp _infoScoreCpPattern = RegExp(r'score cp (-?\d+)');
final RegExp _infoScoreMatePattern = RegExp(r'score mate (-?\d+)');

@visibleForTesting
List<Pv> normalizeStockfishPvsToWhitePerspective(List<Pv> pvs, String fen) {
  if (pvs.isEmpty) return pvs;

  final fenParts = fen.split(' ');
  final isWhiteToMove = fenParts.length > 1 ? fenParts[1] == 'w' : true;

  return pvs
      .map(
        (pv) => Pv(
          moves: pv.moves,
          cp: isWhiteToMove ? pv.cp : -pv.cp,
          isMate: pv.isMate,
          mate: pv.mate == null ? null : (isWhiteToMove ? pv.mate : -pv.mate!),
          whitePerspective: true,
        ),
      )
      .toList(growable: false);
}

// Enhanced CloudEval class with cancellation support
class EnhancedCloudEval {
  final String fen;
  final int knodes;
  final int depth;
  final List<Pv> pvs;
  final bool isCancelled;
  final bool fromWhitePerspective; // Track perspective for correct evaluation
  final int? requestedMultiPv;

  /// Actual most recent complete, exact-score iteration for report consumers.
  /// Board streaming keeps its existing partial-PV behavior separately.
  final int? completedDepth;
  final List<Pv>? completedPvs;
  final String? nativeSearchId;

  const EnhancedCloudEval({
    required this.fen,
    required this.knodes,
    required this.depth,
    required this.pvs,
    this.isCancelled = false,
    this.fromWhitePerspective = true,
    this.requestedMultiPv,
    this.completedDepth,
    this.completedPvs,
    this.nativeSearchId,
  });
}

/// Distinct legal UCI roots, not source squares or promotion destinations.
/// Throws on a FEN dartchess cannot set up; the engine loop falls back to the
/// requested width (see [_reportMultiPvWidthOrRequested]).
int stockfishReportMultiPvWidth(String fen, int requested) {
  final position = chess.Chess.fromSetup(
    chess.Setup.parseFen(fen),
    ignoreImpossibleCheck: true,
  );
  var roots = 0;
  for (final entry in position.legalMoves.entries) {
    final pawn = position.board.roleAt(entry.key) == chess.Role.pawn;
    for (final to in entry.value.squares) {
      roots +=
          pawn && (to.rank == chess.Rank.first || to.rank == chess.Rank.eighth)
          ? 4
          : 1;
    }
  }
  return roots.clamp(1, requested);
}

/// UCI command shared by production and bounded-search regression tests.
String stockfishGoCommand({
  required int depth,
  Duration? searchDuration,
  int? maxDepth,
  int? maxNodes,
}) {
  final String command;
  if (searchDuration != null) {
    final moveTimeMs = searchDuration.inMilliseconds;
    command = maxDepth != null
        ? 'go movetime $moveTimeMs depth $maxDepth'
        : 'go movetime $moveTimeMs';
  } else {
    command = 'go depth $depth';
  }
  return maxNodes == null ? command : '$command nodes $maxNodes';
}

/// Report jobs only. A position dartchess rejects keeps the requested width
/// rather than failing a search Stockfish itself would accept.
int _reportMultiPvWidthOrRequested(String fen, int requested) {
  try {
    return stockfishReportMultiPvWidth(fen, requested);
  } catch (_) {
    return requested;
  }
}

/// Retains only a complete effective-depth MultiPV iteration. A partial next
/// iteration, bound-only score or depthless info never upgrades this snapshot.
class StockfishReportIteration {
  StockfishReportIteration(this.width);
  final int width;
  final Map<int, Map<int, Pv>> _iterations = {};
  int depth = 0;
  List<Pv> pvs = const [];
  void add(String info) {
    final d = _infoDepthPattern.firstMatch(info);
    final pv = _infoPvPattern.firstMatch(info);
    if (d == null || pv == null) return;
    final n = int.parse(d.group(1)!);
    if (n < depth || n <= 0) return;
    final rank =
        int.tryParse(_infoMultiPvPattern.firstMatch(info)?.group(1) ?? '1') ??
        1;
    if (rank < 1 || rank > width) return;
    final batch = _iterations.putIfAbsent(n, () => {});
    if (rank == 1) batch.clear();
    if (info.contains('lowerbound') || info.contains('upperbound')) return;
    final cp = _infoScoreCpPattern.firstMatch(info);
    final mate = _infoScoreMatePattern.firstMatch(info);
    if (cp == null && mate == null) return;
    final m = mate == null ? null : int.parse(mate.group(1)!);
    batch[rank] = Pv(
      moves: pv.group(1)!.trim(),
      cp: cp == null ? (m!.sign * 100000) : int.parse(cp.group(1)!),
      isMate: mate != null,
      mate: m,
      whitePerspective: false,
    );
    if (batch.length != width ||
        !List.generate(width, (i) => i + 1).every(batch.containsKey)) {
      return;
    }
    pvs = List.unmodifiable(List.generate(width, (i) => batch[i + 1]!));
    depth = n;
    _iterations.removeWhere((key, _) => key < depth);
  }
}

class StockfishSingleton {
  StockfishSingleton._();
  static final StockfishSingleton _i = StockfishSingleton._();
  factory StockfishSingleton() => _i;

  /// Monotonically increasing counter used to generate unique owner IDs.
  /// Prevents race conditions when the same game is opened rapidly —
  /// each provider instance gets a distinct ownerId even for the same game.
  static int _ownerGeneration = 0;
  static int _nativeSearchGeneration = 0;

  /// Returns a unique owner ID incorporating the game identity and a generation
  /// counter. Call once per provider creation.
  static String generateOwnerId(String gameId, int index) {
    return '${gameId}_${index}_${_ownerGeneration++}';
  }

  Stockfish? _engine;
  Stockfish? _configuredEngine;
  _EvalJob? _currentJob;
  StreamSubscription? _currentSubscription;
  final Map<String, EnhancedCloudEval> _evaluationCache = {};
  final List<_EvalJob> _jobQueue = []; // Queue for pending evaluations
  final Map<String, _EvalJob> _pendingJobs = {}; // Keyed by cacheKey
  bool _isProcessing = false; // Flag to prevent concurrent processing
  int _queueGeneration = 0; // Incremented on cancelAll to signal stale loops
  bool _isInitializing =
      false; // Lock to prevent concurrent engine initialization
  bool _previousJobCompleted =
      true; // Track if last job ended via bestmove (engine idle)
  // One-shot fence for the stale `bestmove` a stopped search still emits after
  // a preemption. Set when we `stop` a running search; the NEXT job swallows
  // exactly one depth-0/empty bestmove so it can't be mistaken for that job's
  // own result (the desync that made board lines vanish and reports fail).
  bool _staleBestmovePending = false;
  bool _appIsForeground = true;

  // ── Engine idleness, tracked for real ──────────────────────────────────────
  //
  // Stockfish's UCI loop is a SINGLE thread: read a line, dispatch, repeat.
  // `setoption` dispatches to `UCIEngine::setoption`, whose first statement is
  // `engine.wait_for_search_finished()` (uci.cpp). So sending `setoption` while
  // a search is live BLOCKS the engine's input thread — and while it is blocked
  // it reads nothing else, so this job's `position`/`go` and every later `stop`
  // sit unread in the stdin pipe. Symptoms: MultiPV stays at whatever the
  // previous job set (the board asks for 5 lines and gets 1) or the job emits
  // no `info` at all (eval bar never arrives). It then cascades, because the
  // stranded `go` eventually runs unattended and blocks the NEXT setoption.
  //
  // `isready`/`readyok` does NOT prove the search stopped: uci.cpp answers it
  // immediately, without waiting for the search. The ONLY proof is `bestmove`.
  // [_searchInFlight] is therefore driven from a persistent stdout monitor, and
  // no `setoption`/`position`/`go` is issued until it is false.
  bool _searchInFlight = false;
  Completer<void>? _searchIdleWaiter;
  Stockfish? _monitoredEngine;
  StreamSubscription<String>? _monitorSubscription;

  /// Last `MultiPV` value actually written to the current engine. Cleared on
  /// engine restart / detach so the next job re-asserts width. Jobs always
  /// write MultiPV while idle (report multiPv:1 must not sticky-pin the board).
  // ignore: unused_field — cleared on reset paths; written every job start
  int? _appliedMultiPv;

  /// Depth reached by the board (high-priority) search that is running now.
  /// Reset whenever a board job starts. Drives [hasBlockingBoardWork].
  int _boardReachedDepth = 0;

  /// Depth the on-board eval bar / engine lines must reach before the
  /// whole-game report is allowed to borrow the engine. The board still owns
  /// the engine outright below this; above it the report may interleave and the
  /// board picks its search back up once the report releases the engine.
  static const int boardHandoffDepth = 18;

  /// Bumped whenever a long-running borrower (the whole-game report) hands the
  /// engine back, so the board can resume deepening the position on screen.
  final ValueNotifier<int> engineReleasedGeneration = ValueNotifier<int>(0);

  /// Version of the Stockfish actually running, read from its UCI
  /// `id name` reply (`19`, `17.1`, `dev`). Holds [kBundledStockfishVersion]
  /// until an engine has answered. Labels show it as `SF <version>` through
  /// [stockfishShortLabel].
  final ValueNotifier<String> engineVersion = ValueNotifier<String>(
    kBundledStockfishVersion,
  );

  Completer<void>? _initCompleter; // Completer for waiting on initialization
  static const int _maxQueueSize = 60; // Soft cap to avoid backlog
  static const int _maxBackgroundBacklog =
      24; // Cap low-priority backlog to protect visible-board responsiveness
  static const int _maxEvaluationCacheEntries = 256;

  // Global instance lock to prevent "Multiple instances not supported" on Android
  // Android's native Stockfish library requires strict single-instance management
  Completer<void>? _instanceLock;
  Completer<void>? _disposeCompleter;
  DateTime? _lastDisposeTime; // Track when engine was last disposed
  static const Duration _androidMinDisposalWait = Duration(milliseconds: 800);
  static const Duration _iosMinDisposalWait = Duration(milliseconds: 100);

  /// Get the minimum disposal wait time based on platform
  Duration get _minDisposalWait {
    try {
      return Platform.isAndroid ? _androidMinDisposalWait : _iosMinDisposalWait;
    } catch (_) {
      // Fallback for web or test environments
      return _iosMinDisposalWait;
    }
  }

  /// Check if we're on Android (needs stricter instance management)
  bool get _isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  bool get _isMobile {
    try {
      return Platform.isAndroid || Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  Future<EnhancedCloudEval> evaluatePosition(
    String fen, {
    int depth = 15,
    Duration? searchDuration,
    int? maxDepth,
    int? maxNodes,
    int multiPV = 3,
    Function(int depth, int knodes)? onDepthUpdate,
    Function(List<Pv> pvs, int depth)? onPvUpdate,
    bool isCurrentPosition =
        false, // Priority flag for user's currently viewed position
    bool allowCache = true,
    // DO NOT TOUCH (LLM/agent guardrail): default MUST stay false. Only Game
    // Review-style workflows may opt in. Passing true from board analysis
    // re-enables native Stockfish in debug and hangs hot restart again.
    // See [kEnableStockfishInDebug] doc for the full policy.
    bool allowInDebug = false,
    String? ownerId, // Owner ID for per-provider job isolation
  }) async {
    // Validate depth range (only if using depth-based search)
    if (searchDuration == null && (depth < 1 || depth > 99)) {
      throw ArgumentError('Depth must be between 1 and 99, got: $depth');
    }

    // Validate FEN string
    if (fen.isEmpty || fen.split(' ').length < 4) {
      throw ArgumentError('Invalid FEN string: $fen');
    }

    // A position the engine refuses would close the app (Stockfish 19 exits
    // the process). Answer it as an engine that found no line: not cancelled,
    // so nobody retries, and for the caller's own FEN.
    if (stockfishEngineFen(fen) == null) {
      debugPrint('🛑 STOCKFISH: Not evaluating a position it refuses: $fen');
      return EnhancedCloudEval(
        fen: fen,
        knodes: 0,
        depth: 0,
        pvs: [Pv(moves: '', cp: 0)],
        isCancelled: false,
        requestedMultiPv: multiPV,
      );
    }

    // DO NOT TOUCH (LLM/agent guardrail): intentional hot-restart protection.
    // Empty/cancelled result in debug is expected for board analysis. Do not
    // "fix" empty PVs by enabling the engine here — see kEnableStockfishInDebug.
    if (kDebugMode && !kEnableStockfishInDebug && !allowInDebug) {
      return EnhancedCloudEval(
        fen: fen,
        knodes: 0,
        depth: 0,
        pvs: [Pv(moves: '', cp: 0, mate: 0)],
        isCancelled: true,
        requestedMultiPv: multiPV,
      );
    }

    if (!_appIsForeground) {
      debugPrint('🛑 STOCKFISH: Skipping eval while app is backgrounded');
      return EnhancedCloudEval(
        fen: fen,
        knodes: 0,
        depth: 0,
        pvs: [Pv(moves: '', cp: 0, mate: 0)],
        isCancelled: true,
        requestedMultiPv: multiPV,
      );
    }

    // Create cache key including side to move for perspective-aware caching
    // Cache key is FEN-based only - same position = same eval regardless of requester
    final fenParts = fen.split(' ');
    final sideToMove = fenParts.length > 1 ? fenParts[1] : 'w';
    final searchMode = searchDuration != null
        ? 'time_${searchDuration.inMilliseconds}'
        : 'depth_$depth';
    final boundsKey = maxNodes == null
        ? ''
        : '_nodes${maxNodes}_maxDepth$maxDepth';
    final cacheKey = '${fen}_${searchMode}_pv${multiPV}_$sideToMove$boundsKey';

    // Job key includes ownerId to isolate jobs per provider
    // This prevents different providers from sharing completers (which caused wrong evals)
    final jobKey = ownerId != null ? '${cacheKey}_$ownerId' : cacheKey;

    if (allowCache) {
      final cacheCandidates = <String>[
        cacheKey,
        // A deeper-width result fully satisfies a single-PV request. This is
        // especially useful when board analysis has already visited a report
        // position before the staged mobile pass starts.
        if (multiPV == 1 && maxNodes == null)
          for (var cachedPv = 2; cachedPv <= 5; cachedPv++)
            '${fen}_${searchMode}_pv${cachedPv}_$sideToMove',
      ];
      for (final candidate in cacheCandidates) {
        final cached = _evaluationCache.remove(candidate);
        if (cached == null) continue;
        debugPrint('📦 CACHE HIT for $fen');
        _evaluationCache[candidate] = cached;
        return cached;
      }
    }

    // Deduplicate: only coalesce with jobs from the SAME owner
    // Different owners get separate jobs to ensure results go to the correct provider
    if (_currentJob?.key == jobKey) {
      debugPrint(
        '📋 QUEUE: Coalesced with CURRENT job for $fen (owner: $ownerId)',
      );
      return _currentJob!.completer.future;
    }
    final pending = _pendingJobs[jobKey];
    if (pending != null) {
      if (pending.fen == fen &&
          isCurrentPosition &&
          pending.searchDuration != searchDuration) {
        _pendingJobs.remove(jobKey);
        _jobQueue.remove(pending);
        if (!pending.completer.isCompleted) {
          pending.completer.complete(
            EnhancedCloudEval(
              fen: pending.fen,
              knodes: 0,
              depth: 0,
              pvs: [Pv(moves: '', cp: 0, mate: 0)],
              isCancelled: true,
              requestedMultiPv: pending.multiPV,
            ),
          );
        }
        debugPrint('🔄 QUEUE: Replaced pending job (duration changed)');
      } else {
        debugPrint(
          '📋 QUEUE: Coalesced with PENDING job for $fen (owner: $ownerId)',
        );
        return pending.completer.future;
      }
    }

    // If this is the active board position, cancel any in-progress job for a
    // different FEN when it is safe to preempt:
    // - always preempt low-priority jobs (isCurrentPosition == false)
    // - preempt same-owner current jobs
    // - when ownerId is known, preempt ANY current job (including cross-owner)
    //   because only one position can be "current" at a time — the user is
    //   looking at one screen, so the previous current-position job is obsolete.
    //   Cross-owner cancellation loops are prevented by the fact that cancelled
    //   providers do NOT auto-retry (explorer drops stale callbacks, chess board
    //   checks visibility before re-evaluating).
    final canPreemptCurrent =
        _currentJob != null &&
        _currentJob!.fen != fen &&
        !_currentJob!.completer.isCompleted &&
        (!_currentJob!.isCurrentPosition ||
            (ownerId == null ? _currentJob!.ownerId == null : true));
    if (isCurrentPosition && canPreemptCurrent) {
      debugPrint(
        '🛑 QUEUE: Cancelling in-flight evaluation for ${_currentJob!.fen} → new position $fen',
      );
      await _cancelCurrentEvaluation();
    }

    // When a high-priority (isCurrentPosition) job arrives, aggressively
    // clean the queue:
    // 1. Drop same-owner duplicate current-position jobs for other FENs
    // 2. Drop ALL low-priority background jobs (game cards, etc.) — the user
    //    navigated to a new screen, so stale background evals are wasted work
    //    that would delay the visible analysis by minutes.
    if (isCurrentPosition && _jobQueue.isNotEmpty) {
      int droppedCount = 0;
      _jobQueue.removeWhere((job) {
        final sameOwner = ownerId == null
            ? job.ownerId == null
            : (job.ownerId == ownerId || job.ownerId == null);
        final isDuplicateHighPriority =
            job.isCurrentPosition && sameOwner && job.fen != fen;
        final isLowPriority = !job.isCurrentPosition;

        if (isDuplicateHighPriority || isLowPriority) {
          _pendingJobs.remove(job.key);
          if (!job.completer.isCompleted) {
            job.completer.complete(
              EnhancedCloudEval(
                fen: job.fen,
                knodes: 0,
                depth: 0,
                pvs: [Pv(moves: '', cp: 0, mate: 0)],
                isCancelled: true,
                requestedMultiPv: job.multiPV,
              ),
            );
          }
          droppedCount++;
          return true;
        }
        return false;
      });
      if (droppedCount > 0) {
        debugPrint(
          '🗑️ QUEUE: Dropped $droppedCount pending jobs (priority cleanup)',
        );
      }
    }

    // Back-pressure for low-priority workloads (game cards/background lookups).
    // Android is slower at draining native evaluations, so prevent unbounded
    // fallback requests from starving on-screen board analysis.
    final backlogSize = _jobQueue.length + (_currentJob != null ? 1 : 0);
    if (!isCurrentPosition && backlogSize >= _maxBackgroundBacklog) {
      debugPrint(
        '🛑 QUEUE: Skipping low-priority eval for $fen (backlog: $backlogSize)',
      );
      return EnhancedCloudEval(
        fen: fen,
        knodes: 0,
        depth: 0,
        pvs: [Pv(moves: '', cp: 0, mate: 0)],
        isCancelled: true,
        requestedMultiPv: multiPV,
      );
    }

    // Create job and add to queue
    final completer = Completer<EnhancedCloudEval>();
    final job = _EvalJob(
      fen,
      depth,
      jobKey,
      cacheKey,
      completer,
      searchDuration: searchDuration,
      maxDepth: maxDepth,
      maxNodes: maxNodes,
      multiPV: multiPV,
      onDepthUpdate: onDepthUpdate,
      onPvUpdate: onPvUpdate,
      isCurrentPosition: isCurrentPosition,
      allowCache: allowCache,
      ownerId: ownerId,
    );

    // PRIORITY: Insert high-priority jobs at the front, low-priority at the back
    if (isCurrentPosition) {
      _jobQueue.insert(0, job); // Current position gets highest priority
      debugPrint('🔥 PRIORITY: Current position job inserted at front');
    } else {
      _jobQueue.add(job); // Background jobs go to the back
    }
    _pendingJobs[jobKey] = job;
    debugPrint(
      '📋 QUEUE: Added job for $fen (queue size: ${_jobQueue.length}, priority: ${isCurrentPosition ? "HIGH" : "low"})',
    );

    // Enforce soft cap: drop oldest overflow jobs safely
    while (_jobQueue.length > _maxQueueSize) {
      // Prefer dropping low-priority jobs first.
      // Front of queue contains highest-priority/current-position jobs.
      final int lowPriorityIndex = _jobQueue.lastIndexWhere(
        (job) => !job.isCurrentPosition,
      );
      final dropped = lowPriorityIndex >= 0
          ? _jobQueue.removeAt(lowPriorityIndex)
          : _jobQueue.removeLast();
      _pendingJobs.remove(dropped.key);
      if (!dropped.completer.isCompleted) {
        dropped.completer.complete(
          EnhancedCloudEval(
            fen: dropped.fen,
            knodes: 0,
            depth: 0,
            pvs: [Pv(moves: '', cp: 0, mate: 0)],
            isCancelled: true,
            requestedMultiPv: dropped.multiPV,
          ),
        );
      }
      debugPrint(
        '🗑️ QUEUE: Dropped overflow job for ${dropped.fen} (priority: ${dropped.isCurrentPosition ? "HIGH" : "low"})',
      );
    }

    // Start processing queue if not already processing
    if (!_isProcessing) {
      _processQueue();
    }

    final result = await completer.future;

    // Cache the result if it's valid (has actual moves, not just empty PVs)
    // CRITICAL: Don't cache timeout results with empty/partial PVs
    if (job.allowCache &&
        !result.isCancelled &&
        result.pvs.isNotEmpty &&
        result.pvs.first.moves.isNotEmpty) {
      _cacheEvaluation(cacheKey, result);
      debugPrint(
        '✅ CACHED: Stockfish eval for $fen (depth=${result.depth}, cp=${result.pvs.first.cp})',
      );
    } else if (result.pvs.isEmpty || result.pvs.first.moves.isEmpty) {
      debugPrint(
        '⚠️ NOT CACHED: Stockfish returned empty/partial result for $fen',
      );
    }

    return result;
  }

  void _cacheEvaluation(String key, EnhancedCloudEval value) {
    // Dart maps preserve insertion order, so remove/reinsert provides a small
    // LRU cache without another dependency. Whole-game reports can otherwise
    // retain hundreds of large PV strings across several mobile sessions.
    _evaluationCache.remove(key);
    _evaluationCache[key] = value;
    while (_evaluationCache.length > _maxEvaluationCacheEntries) {
      _evaluationCache.remove(_evaluationCache.keys.first);
    }
  }

  /// Pre-warms the Stockfish engine in the background so it's ready
  /// before the user first enables analysis. Call this on screen load.
  /// Safe to call multiple times — no-ops if already initializing or ready.
  Future<void> warmUp({bool allowInDebug = false}) async {
    // DO NOT TOUCH (LLM/agent guardrail): same policy as evaluatePosition —
    // never warm the real engine in debug unless a workflow explicitly opts in
    // (Game Review). Default false keeps hot restart working. See
    // [kEnableStockfishInDebug].
    if (kDebugMode && !kEnableStockfishInDebug && !allowInDebug) return;
    if (!_appIsForeground) return;
    if (_engine != null && _engine!.state.value == StockfishState.ready) return;

    debugPrint('🔥 STOCKFISH: Pre-warming engine in background...');
    try {
      // Only initialize — do NOT call _processQueue or queue any job. If
      // another caller is already initializing, _ensureEngineReady waits for
      // that same initialization instead of returning before the engine is
      // actually usable.
      await _ensureEngineReady();
      // Leave engine idle at 'readyok', no 'go' command sent
      debugPrint('✅ STOCKFISH: Pre-warm complete, engine is ready and idle');
    } catch (e) {
      debugPrint('⚠️ STOCKFISH: Pre-warm failed (will retry on demand): $e');
    }
  }

  void markAppBackgrounded() {
    _appIsForeground = false;
  }

  void markAppForegrounded() {
    _appIsForeground = true;
  }

  bool get appIsForeground => _appIsForeground;

  bool get _hasQueuedBoardWork => _jobQueue.any((job) => job.isCurrentPosition);

  bool get _isRunningBoardWork => _currentJob?.isCurrentPosition ?? false;

  /// True while an on-board (high-priority, `isCurrentPosition:true`) evaluation
  /// is running or queued. The whole-game report reads this to stay out of the
  /// eval bar / engine lines' way — they are always #1.
  bool get hasActiveBoardWork => _isRunningBoardWork || _hasQueuedBoardWork;

  /// Board work the report must not run behind yet.
  ///
  /// Anything queued blocks outright. A board search that is already running
  /// blocks only until it reaches [boardHandoffDepth] — past that the eval bar
  /// and every engine line are populated at a depth worth reading, so the report
  /// is allowed to interleave. A fresh board search resets the depth, so
  /// navigating to a new position immediately re-blocks the report.
  bool get hasBlockingBoardWork =>
      _hasQueuedBoardWork ||
      (_isRunningBoardWork && _boardReachedDepth < boardHandoffDepth);

  /// Await until the board (high-priority) engine work stops blocking, so the
  /// whole-game report only ever borrows the engine once the on-screen position
  /// has real lines. Polled + bounded so it can never wedge if a board search is
  /// torn down without a completion signal.
  Future<void> waitForBoardIdle({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (!hasBlockingBoardWork) return;
    final start = DateTime.now();
    while (hasBlockingBoardWork) {
      if (DateTime.now().difference(start) > timeout) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Called by a long-running borrower (the whole-game report) when it stops
  /// using the engine, so the board can carry its own search deeper again.
  void notifyEngineReleased() {
    engineReleasedGeneration.value++;
  }

  Future<void> _cancelCurrentEvaluation() async {
    // Capture to a local so a concurrent caller racing through the await below
    // can't null _currentJob out from under us.
    final job = _currentJob;
    if (job == null) return;
    _currentJob = null;

    await _currentSubscription?.cancel();
    _currentSubscription = null;

    if (!job.completer.isCompleted) {
      job.completer.complete(
        EnhancedCloudEval(
          fen: job.fen,
          knodes: 0,
          depth: 0,
          pvs: [Pv(moves: '', cp: 0, mate: 0)],
          isCancelled: true,
          requestedMultiPv: job.multiPV,
        ),
      );
    }

    _pendingJobs.remove(job.key);

    // Stop the in-flight search and WAIT for the engine to actually terminate
    // it (emit `bestmove`) before returning. The old fire-and-forget `stop`
    // let the next job send setoption/position/go while the native search was
    // still running — racing NNUE::evaluate on changing data (the EXC_BAD_ACCESS
    // crash), dropping the MultiPV setoption (only 1 engine line arrives), or
    // desyncing the UCI parser (lines stuck at "…"). Waiting here guarantees
    // the engine is idle before the next search touches it.
    _staleBestmovePending = true;
    final stopped = await _forceEngineIdle();

    // ONLY claim the engine is idle when the engine actually said so. Setting
    // this true after a timed-out stop is what let the next job skip its own
    // stop and fire `setoption` into a live search — the exact command that
    // blocks Stockfish's UCI input thread and strands everything behind it.
    _previousJobCompleted = stopped;
  }

  /// Persistent stdout monitor. `Stockfish.stdout` is a broadcast stream, so
  /// events emitted while nobody is listening are dropped on the floor — and
  /// the old code attached its `bestmove` listener only *after* awaiting a
  /// subscription cancel, so a `bestmove` landing in that gap was invisible and
  /// every wait for it timed out. One long-lived listener closes that window and
  /// makes [_searchInFlight] the single source of truth for engine idleness.
  void _ensureEngineMonitor() {
    final engine = _engine;
    if (engine == null) return;
    if (identical(_monitoredEngine, engine) && _monitorSubscription != null) {
      return;
    }
    _monitorSubscription?.cancel();
    _monitoredEngine = engine;
    _monitorSubscription = engine.stdout.listen(
      _onEngineMonitorLine,
      onDone: () {
        _searchInFlight = false;
        _completeSearchIdleWaiter();
      },
      onError: (_) {},
    );
  }

  void _onEngineMonitorLine(String line) {
    // `id name` arrives once per engine, in reply to the `uci` sent by
    // _configureEngineForAnalysis. startsWith allocates nothing.
    if (line.startsWith('id name')) {
      final version = stockfishVersionFromUciLine(line);
      if (version != null) engineVersion.value = version;
      return;
    }
    if (!_isBestmoveLine(line)) return;
    _searchInFlight = false;
    _completeSearchIdleWaiter();
  }

  /// Whitespace-tolerant `bestmove` test that allocates nothing. This runs for
  /// every UCI line on the UI isolate — thousands per second at MultiPV 5 — so
  /// it must not `trim()`. Missing a `bestmove` here would leave the engine
  /// looking permanently busy and send the next job down the restart path.
  static bool _isBestmoveLine(String line) {
    var start = 0;
    while (start < line.length) {
      final unit = line.codeUnitAt(start);
      if (unit != 0x20 && unit != 0x09 && unit != 0x0d) break;
      start++;
    }
    return line.startsWith('bestmove', start);
  }

  void _completeSearchIdleWaiter() {
    final waiter = _searchIdleWaiter;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  Future<void> _detachEngineMonitor() async {
    final sub = _monitorSubscription;
    _monitorSubscription = null;
    _monitoredEngine = null;
    _searchInFlight = false;
    _completeSearchIdleWaiter();
    _searchIdleWaiter = null;
    _appliedMultiPv = null;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
  }

  /// Send `stop` and wait until the engine reports the search actually
  /// terminated (`bestmove`). Returns true only when the engine confirmed it.
  ///
  /// Retries the `stop` rather than giving up after one budget: a single missed
  /// window on a slow device must not be enough to hand a live-searching engine
  /// to the next job. Still bounded overall so a wedged engine can never hang
  /// the queue — the caller recovers by restarting the engine instead.
  Future<bool> _forceEngineIdle({int attempts = 3}) async {
    final engine = _engine;
    if (engine == null || engine.state.value != StockfishState.ready) {
      _searchInFlight = false;
      return true;
    }
    if (!_searchInFlight) {
      _staleBestmovePending = false;
      return true;
    }
    _ensureEngineMonitor();

    // Android delivers UCI output later than iOS: every line crosses a
    // ReceivePort into the main isolate, which is exactly the isolate the
    // report and the board are both busy rebuilding on. Give it room.
    final budget = _isAndroid
        ? const Duration(milliseconds: 2500)
        : const Duration(milliseconds: 1200);

    for (var attempt = 0; attempt < attempts && _searchInFlight; attempt++) {
      final waiter = Completer<void>();
      _searchIdleWaiter = waiter;
      try {
        engine.stdin = 'stop';
      } catch (_) {
        // Engine no longer accepts commands — it cannot be searching.
        _searchInFlight = false;
        break;
      }
      try {
        await waiter.future.timeout(budget);
      } catch (_) {
        // Fall through and try again.
      } finally {
        if (identical(_searchIdleWaiter, waiter)) _searchIdleWaiter = null;
      }
    }

    if (!_searchInFlight) {
      _staleBestmovePending = false;
      return true;
    }
    debugPrint(
      '⚠️ STOCKFISH: Search never confirmed stopped after $attempts stop(s)',
    );
    return false;
  }

  /// Probe that the engine's UCI input thread is still reading commands.
  ///
  /// `isready` is answered immediately by that thread (it does NOT wait for the
  /// search), so a missing `readyok` means the thread is blocked — the state a
  /// `setoption` issued during a live search leaves it in. Detecting it is how
  /// we recover instead of silently issuing commands nothing will ever read.
  Future<bool> _pingEngineInputThread() async {
    final engine = _engine;
    if (engine == null || engine.state.value != StockfishState.ready) {
      return false;
    }
    final completer = Completer<void>();
    late StreamSubscription<String> sub;
    sub = engine.stdout.listen((line) {
      if (line.trim() == 'readyok' && !completer.isCompleted) {
        completer.complete();
      }
    });
    try {
      engine.stdin = 'isready';
      await completer.future.timeout(
        _isAndroid
            ? const Duration(milliseconds: 1500)
            : const Duration(milliseconds: 800),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      await sub.cancel();
    }
  }

  Future<void> cancelAllEvaluations() async {
    debugPrint('🛑 STOCKFISH: Cancelling all evaluations...');
    await _cancelCurrentEvaluation();
    _completeQueuedJobsAsCancelled(reason: 'cancelAllEvaluations');
    // Bump generation so any running _processQueue loop will exit after its
    // current await point, preventing concurrent queue processors.
    _queueGeneration++;
    _isProcessing = false;
    _currentSubscription = null;
    try {
      if (_engine != null && _engine!.state.value == StockfishState.ready) {
        _engine!.stdin = 'stop';
      }
    } catch (_) {}
    debugPrint('✅ STOCKFISH: All evaluations cancelled');
  }

  /// Cancel evaluations only for a specific owner (provider instance).
  /// This allows providers to cancel their own jobs without affecting others.
  Future<void> cancelEvaluationsForOwner(String ownerId) async {
    debugPrint('🛑 STOCKFISH: Cancelling evaluations for owner: $ownerId');

    // Cancel current job if it belongs to this owner
    if (_currentJob?.ownerId == ownerId) {
      debugPrint('🛑 STOCKFISH: Cancelling current job for owner: $ownerId');
      await _cancelCurrentEvaluation();
    }

    // Remove pending jobs for this owner
    final jobsToRemove = <_EvalJob>[];
    for (final job in _jobQueue) {
      if (job.ownerId == ownerId) {
        jobsToRemove.add(job);
        _pendingJobs.remove(job.key);
        if (!job.completer.isCompleted) {
          job.completer.complete(
            EnhancedCloudEval(
              fen: job.fen,
              knodes: 0,
              depth: 0,
              pvs: [Pv(moves: '', cp: 0, mate: 0)],
              isCancelled: true,
              requestedMultiPv: job.multiPV,
            ),
          );
        }
      }
    }

    for (final job in jobsToRemove) {
      _jobQueue.remove(job);
    }

    if (jobsToRemove.isNotEmpty) {
      debugPrint(
        '🛑 STOCKFISH: Removed ${jobsToRemove.length} pending jobs for owner: $ownerId',
      );
    }
  }

  Future<void> _processQueue() async {
    if (_isProcessing || _jobQueue.isEmpty) return;

    _isProcessing = true;
    final myGeneration = _queueGeneration;
    debugPrint(
      '🏭 QUEUE PROCESSOR: Starting, ${_jobQueue.length} jobs in queue',
    );

    try {
      while (_jobQueue.isNotEmpty) {
        // If cancelAllEvaluations was called, this generation is stale — exit.
        if (_queueGeneration != myGeneration) {
          debugPrint(
            '🛑 QUEUE PROCESSOR: Generation changed, exiting stale loop',
          );
          return;
        }
        final job = _jobQueue.removeAt(0);
        _currentJob = job;
        // Reset here, not in _processCurrentJob: that runs after awaiting engine
        // init, and until it does a stale depth would leave hasBlockingBoardWork
        // false and let the report walk in on a board search that has not
        // produced a single line yet.
        if (job.isCurrentPosition) _boardReachedDepth = 0;
        debugPrint('⚙️ PROCESSING: ${job.fen} (${_jobQueue.length} remaining)');
        try {
          await _processCurrentJob();
        } catch (e, st) {
          debugPrint('❌ QUEUE PROCESSOR: Job failed for ${job.fen}: $e');
          debugPrint('$st');
          await _resetEngineAfterFailure();
        } finally {
          _pendingJobs.remove(job.key);
          _currentJob = null;
        }
      }
    } finally {
      _isProcessing = false;
      if (_jobQueue.isNotEmpty) {
        debugPrint(
          '⚠️ QUEUE PROCESSOR: Aborted with ${_jobQueue.length} pending jobs',
        );
      } else {
        debugPrint('✅ QUEUE PROCESSOR: All jobs complete');
      }
    }
  }

  Future<void> _processCurrentJob() async {
    if (_currentJob == null) return;

    final job = _currentJob!;
    final nativeSearchId = 'native_${_nativeSearchGeneration++}';
    final fen = job.fen;
    final depth = job.depth;
    final searchDuration = job.searchDuration;
    final maxDepth = job.maxDepth;
    final multiPV = job.multiPV;
    final onDepthUpdate = job.onDepthUpdate;
    final completer = job.completer;

    try {
      // Ensure engine is ready and reset for fresh search
      await _ensureEngineReady();
      await _softResetEngine();

      // Check if job was cancelled while waiting for engine
      if (_currentJob != job || completer.isCompleted) return;

      // Guard: engine must be non-null and ready after initialization.
      // After forceRecovery the engine may still be null if init timed out.
      if (_engine == null) {
        throw StateError(
          'Engine is null after _ensureEngineReady — init likely timed out',
        );
      }

      // Report jobs only: the board's current-position analysis neither pays
      // for the root count nor re-parses its info lines into a snapshot.
      final reportIteration = job.isCurrentPosition
          ? null
          : StockfishReportIteration(
              _reportMultiPvWidthOrRequested(fen, multiPV),
            );
      List<Pv>? completedReportPvs() => reportIteration == null
          ? null
          : _normalizeToWhitePerspective(reportIteration.pvs, fen);
      final List<Pv> pvs = [];
      int knodes = 0;
      int finalDepth = 0;
      bool evaluationComplete = false;
      int lastPvUpdateDepthReported = 0;
      String lastPvSnapshotSignature = '';
      // Track whether info lines include an explicit multipv index. Missing
      // multipv while multiPV>1 means the native option is stuck at 1 — clear
      // _appliedMultiPv so the next job re-asserts it. Never stop the live
      // search for this (that froze depth mid-flight).
      var sawExplicitMultiPvIndex = false;
      DateTime?
      lastInfoReceived; // Track when we last received info from engine

      final isDynamicSearch = searchDuration != null;
      debugPrint(
        '🔍 STOCKFISH: Analyzing $fen ${isDynamicSearch ? "(dynamic ${searchDuration.inSeconds}s)" : "(depth $depth)"}',
      );

      if (job.isCurrentPosition) _boardReachedDepth = 0;

      _currentSubscription = _engine!.stdout.listen((line) {
        // Check if this is still the current job
        if (_currentJob != job || completer.isCompleted) return;
        line = line.trim();

        // Track that we received data from engine
        lastInfoReceived = DateTime.now();

        // TEMPO-01-COMMENT
        // debugPrint('🟢 STOCKFISH STDOUT: $line');
        // Parse info lines for analysis data
        if (line.startsWith('info depth')) {
          reportIteration?.add(line);
          final depthMatch = _infoDepthPattern.firstMatch(line);
          final knodesMatch = _infoNodesPattern.firstMatch(line);

          if (depthMatch != null) {
            final currentDepth = int.parse(depthMatch.group(1)!);
            final int currentKnodes = knodesMatch != null
                ? (int.parse(knodesMatch.group(1)!) / 1000).round()
                : 0;

            finalDepth = currentDepth;
            if (job.isCurrentPosition) _boardReachedDepth = currentDepth;
            // Real output for THIS job — any stale bestmove is now behind us.
            _staleBestmovePending = false;

            if (onDepthUpdate != null) {
              onDepthUpdate(currentDepth, currentKnodes);
            }
          }

          if (knodesMatch != null) {
            knodes = (int.parse(knodesMatch.group(1)!) / 1000).round();
          }

          // Parse score and moves for the principal variation
          final pvMatch = _infoPvPattern.firstMatch(line);
          if (pvMatch != null) {
            final moves = pvMatch.group(1)!.trim();

            var multipvIndex = 1;
            final multipvMatch = _infoMultiPvPattern.firstMatch(line);
            if (multipvMatch != null) {
              multipvIndex = int.parse(multipvMatch.group(1)!);
              sawExplicitMultiPvIndex = true;
            } else if (multiPV > 1 &&
                !sawExplicitMultiPvIndex &&
                finalDepth >= 6) {
              // Stockfish omits multipv only when MultiPV is 1. Remember the
              // mismatch so the *next* job re-asserts MultiPV — do NOT stop
              // the live search here (that froze depth and left half-move PVs).
              _appliedMultiPv = null;
            }

            // Handoff to a waiting low-priority borrower (the whole-game
            // report). `multipv 1` means the PREVIOUS depth emitted its full set
            // of lines, so completing here hands the board a complete result at
            // >= boardHandoffDepth — never a half-filled one line. The board is
            // still #1: this only fires once it is past the handoff depth AND
            // something is actually queued behind it, and the search resumes
            // deeper as soon as the borrower releases the engine.
            if (job.isCurrentPosition &&
                !evaluationComplete &&
                multipvIndex == 1 &&
                finalDepth > boardHandoffDepth &&
                _jobQueue.any((queued) => !queued.isCurrentPosition)) {
              final settled = pvs
                  .where((pv) => pv.moves.isNotEmpty)
                  .toList(growable: false);
              // Only hand back a COMPLETE set. Handing the board a short line
              // list is the very symptom this file exists to prevent; if the
              // position simply has fewer legal moves than the requested width,
              // the yield never fires and the board keeps the engine — which is
              // the safe direction.
              if (settled.length >= multiPV) {
                evaluationComplete = true;
                debugPrint(
                  '🤝 STOCKFISH: Board reached depth $finalDepth — yielding to '
                  'queued background work (${settled.length} lines kept)',
                );
                if (!completer.isCompleted) {
                  // The search is still live; leave _searchInFlight set so the
                  // next job proves it stopped before touching the engine. This
                  // `stop` only shortens the wait — the persistent monitor sees
                  // the resulting bestmove whenever it lands.
                  _previousJobCompleted = false;
                  try {
                    _engine?.stdin = 'stop';
                  } catch (_) {}
                  completer.complete(
                    EnhancedCloudEval(
                      fen: fen,
                      knodes: knodes,
                      depth: finalDepth - 1,
                      pvs: _normalizeToWhitePerspective(settled, fen),
                      isCancelled: false,
                      requestedMultiPv: job.multiPV,
                      nativeSearchId: nativeSearchId,
                      completedDepth: reportIteration?.depth,
                      completedPvs: completedReportPvs(),
                    ),
                  );
                  _currentSubscription?.cancel();
                  _currentSubscription = null;
                }
                return;
              }
            }

            // A fail-high/low line carries a bound, not the line's score: the
            // search is about to re-search it. Taking it made the eval bar and
            // lines jump to a provisional score and pushed one more board
            // update per line. The whole-game report already skips them.
            if (line.contains(' lowerbound') || line.contains(' upperbound')) {
              return;
            }

            while (pvs.length < multipvIndex) {
              pvs.add(Pv(moves: '', cp: 0));
            }

            // Parse score (either cp or mate)
            final cpMatch = _infoScoreCpPattern.firstMatch(line);
            final mateMatch = _infoScoreMatePattern.firstMatch(line);

            if (cpMatch != null) {
              final cp = int.parse(cpMatch.group(1)!);
              // Raw Stockfish info lines are from side-to-move perspective.
              final pv = Pv(
                moves: moves,
                cp: cp,
                isMate: false,
                whitePerspective: false,
              );
              pvs[multipvIndex - 1] = pv;
            } else if (mateMatch != null) {
              final mate = int.parse(mateMatch.group(1)!);
              final cp = mate.sign * 100000; // Convert mate to large cp value
              // Raw Stockfish info lines are from side-to-move perspective.
              final pv = Pv(
                moves: moves,
                cp: cp,
                isMate: true,
                mate: mate,
                whitePerspective: false,
              );
              pvs[multipvIndex - 1] = pv;
            }

            // Emit PV snapshot after parsing actual PV data.
            // CRITICAL: This must be inside the pvMatch block so that
            // non-PV info lines (currmove, stats) don't consume
            // lastPvUpdateDepthReported — which would prevent the real
            // PV lines at the same depth from being emitted.
            if (job.onPvUpdate != null) {
              final snapshot = pvs
                  .where((pv) => pv.moves.isNotEmpty)
                  .toList(growable: false);
              if (snapshot.isNotEmpty) {
                final snapshotSignature = snapshot
                    .map((pv) => '${pv.cp}|${pv.mate}|${pv.moves}')
                    .join('||');
                final depthAdvanced = finalDepth > lastPvUpdateDepthReported;
                final changedAtSameDepth =
                    finalDepth == lastPvUpdateDepthReported &&
                    snapshotSignature != lastPvSnapshotSignature;
                if (!depthAdvanced && !changedAtSameDepth) {
                  return;
                }
                try {
                  job.onPvUpdate!(snapshot, finalDepth);
                  lastPvUpdateDepthReported = finalDepth;
                  lastPvSnapshotSignature = snapshotSignature;
                } catch (_) {
                  // Ignore callback errors
                }
              }
            }
          }
        }

        // When analysis is complete
        if (line.startsWith('bestmove') && !evaluationComplete) {
          // Stale-bestmove fence: a search we stopped during preemption still
          // emits one bestmove. If it reaches this (next) job before any info
          // line, it arrives at depth 0 with no PVs and would otherwise
          // complete the job with an empty result — the board eval bar / lines
          // never arrive and the whole-game report fails on the empty result.
          // Swallow exactly one such stale line; this job's real search keeps
          // running and emits its own info + bestmove.
          if (_staleBestmovePending &&
              finalDepth == 0 &&
              pvs.every((pv) => pv.moves.trim().isEmpty)) {
            _staleBestmovePending = false;
            return;
          }
          _staleBestmovePending = false;
          evaluationComplete = true;
          final filteredPvs = pvs
              .where((pv) => pv.moves.isNotEmpty)
              .toList(growable: false);

          // CRITICAL: Check if depth is 0 (no info lines parsed)
          if (finalDepth == 0) {
            if (filteredPvs.isNotEmpty) {
              debugPrint(
                '⚠️ BESTMOVE without info depth - setting fallback depth',
              );
              // Fallback to at least the minimum report depth to avoid UI getting stuck
              final minimum = EngineSearchProgress.minReportDepth;
              finalDepth = depth < minimum ? minimum : depth;
            } else {
              debugPrint(
                '❌ CRITICAL: Stockfish returned NO depth info AND NO PVs for $fen',
              );
              debugPrint(
                '   Requested: ${isDynamicSearch ? "dynamic ${searchDuration.inSeconds}s" : "depth $depth"}',
              );
              debugPrint('   Last UCI line: $line');
              debugPrint(
                '   This might be an invalid position or engine error',
              );
            }
          }

          debugPrint(
            '♟️ STOCKFISH RAW PVs (@depth=$finalDepth): ${filteredPvs.map((pv) => pv.moves).join(' | ')}',
          );
          final normalizedPvs = _normalizeToWhitePerspective(filteredPvs, fen);

          debugPrint(
            '✅ STOCKFISH COMPLETE: depth=$finalDepth, pvs=${filteredPvs.length}, knodes=$knodes',
          );
          if (filteredPvs.isEmpty) {
            debugPrint('⚠️ WARNING: No PVs found for $fen');
          } else {
            debugPrint(
              '   Best move: ${filteredPvs[0].moves.split(' ').first}, cp=${filteredPvs[0].cp}',
            );
          }

          if (onDepthUpdate != null && finalDepth > 0) {
            onDepthUpdate(finalDepth, knodes);
          }

          final result = EnhancedCloudEval(
            fen: fen,
            knodes: knodes,
            depth: finalDepth,
            pvs: normalizedPvs.isEmpty ? [Pv(moves: '', cp: 0)] : normalizedPvs,
            isCancelled: false,
            requestedMultiPv: job.multiPV,
            nativeSearchId: nativeSearchId,
            completedDepth: reportIteration?.depth,
            completedPvs: completedReportPvs(),
          );
          if (!completer.isCompleted) {
            _previousJobCompleted = true;
            completer.complete(result);
            _currentSubscription?.cancel();
            _currentSubscription = null;
          }
        }
      });

      try {
        // PERFORMANCE FIX: Removed 'ucinewgame' - it clears hash before EVERY position
        // This was causing depth 0 bugs and killing performance
        // The working commit (a85edea1a0ded3f1772efb3baf1756c793c054b0) didn't use ucinewgame
        // Stockfish is smart enough to handle position changes without clearing hash

        // Initialize stall detection baseline BEFORE sending go command.
        // Without this, if the engine produces zero output (common on Android
        // after rapid cancel/restart), lastInfoReceived stays null and the
        // stall detector never fires — leaving the UI stuck.
        lastInfoReceived = DateTime.now();

        // `setoption` is the one command that can block Stockfish's UCI input
        // thread (it calls wait_for_search_finished). _softResetEngine has
        // already proven the engine idle, so it is safe here. Always re-assert
        // MultiPV rather than skipping when `_appliedMultiPv == multiPV`: a
        // prior setoption can be optimistically recorded and then never apply
        // (stranded search / restart), leaving the native engine at MultiPV 1
        // while board jobs believe they already requested 3 — depth climbs
        // with a single engine line forever. Report jobs use multiPv:1, so the
        // board path must re-pin the width every time it takes the engine.
        _engine!.stdin = 'setoption name MultiPV value $multiPV';
        _appliedMultiPv = multiPV;
        // The position as dartchess writes it back (see stockfishEngineFen),
        // never the caller's raw string. evaluatePosition already refused
        // the FENs this returns null for.
        final engineFen = stockfishEngineFen(fen);
        if (engineFen == null) {
          throw StateError('Stockfish refuses this position: $fen');
        }
        _engine!.stdin = 'position fen $engineFen';

        final goCommand = stockfishGoCommand(
          depth: depth,
          searchDuration: searchDuration,
          maxDepth: maxDepth,
          maxNodes: job.maxNodes,
        );
        debugPrint('   → Sending: MultiPV $multiPV, $goCommand');
        _engine!.stdin = goCommand;
        _searchInFlight = true;
      } catch (e) {
        _searchInFlight = false;
        debugPrint('❌ ERROR sending commands to Stockfish: $e');
        if (!completer.isCompleted) {
          final errorResult = EnhancedCloudEval(
            fen: fen,
            knodes: 0,
            depth: 0,
            pvs: [Pv(moves: '', cp: 0)],
            isCancelled: false,
            requestedMultiPv: job.multiPV,
            nativeSearchId: nativeSearchId,
            completedDepth: reportIteration?.depth,
            completedPvs: completedReportPvs(),
          );
          completer.complete(errorResult);
          _currentJob = null;
          _currentSubscription = null;
        }
        return;
      }

      // Add a safety timeout to prevent indefinite hanging
      // Calculate timeout based on search parameters
      Duration safetyTimeout;
      if (isDynamicSearch) {
        // For dynamic search, add 1 second buffer to the search duration
        safetyTimeout = searchDuration + const Duration(seconds: 1);
      } else {
        // Deep searches with multiPV take exponentially longer per depth level.
        // depth 15: ~10s, depth 20: ~30s, depth 25: ~60s, depth 40: ~300s, depth 50+: ~600s
        final timeoutSeconds = depth <= 15
            ? 15
            : (depth <= 20 ? 60 : (depth <= 40 ? 300 : 600));
        safetyTimeout = Duration(seconds: timeoutSeconds);
      }

      // Also add a stall detection mechanism
      Timer? stallDetector;

      // At high depths with multiPV, a single depth level can take 5-10+ seconds
      // with no intermediate output. Scale the stall threshold accordingly.
      final stallThreshold = job.maxNodes != null && searchDuration != null
          ? searchDuration + const Duration(seconds: 1)
          : Duration(
              milliseconds: depth <= 20 ? 1200 : (depth <= 40 ? 3500 : 8000),
            );

      stallDetector = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (lastInfoReceived != null) {
          final timeSinceLastInfo = DateTime.now().difference(
            lastInfoReceived!,
          );
          if (timeSinceLastInfo > stallThreshold) {
            debugPrint(
              '⚠️ STOCKFISH STALL DETECTED: No response for ${timeSinceLastInfo.inSeconds}s',
            );
            stallDetector?.cancel();

            // Force completion with current best results
            if (!completer.isCompleted) {
              final filteredPvs = pvs
                  .where((pv) => pv.moves.isNotEmpty)
                  .toList(growable: false);
              final normalizedPvs = _normalizeToWhitePerspective(
                filteredPvs,
                fen,
              );
              final result = EnhancedCloudEval(
                fen: fen,
                knodes: knodes,
                depth: finalDepth > 0 ? finalDepth : 1,
                pvs: normalizedPvs.isEmpty
                    ? [Pv(moves: '', cp: 0)]
                    : normalizedPvs,
                isCancelled: false,
                requestedMultiPv: job.multiPV,
                nativeSearchId: nativeSearchId,
                completedDepth: reportIteration?.depth,
                completedPvs: completedReportPvs(),
              );
              completer.complete(result);
              debugPrint('⚠️ STOCKFISH: Forced completion due to stall');

              // Try to reset the engine
              try {
                // This stop yields a bestmove for the next job to fence.
                _staleBestmovePending = true;
                _engine?.stdin = 'stop';
              } catch (_) {}
            }
          }
        }
      });

      // Wait for the completer with timeout
      try {
        await completer.future.timeout(
          safetyTimeout,
          onTimeout: () {
            debugPrint(
              '⚠️ STOCKFISH TIMEOUT: Evaluation took too long (${safetyTimeout.inSeconds}s)',
            );
            stallDetector?.cancel();

            // Complete with whatever we have so far
            final filteredPvs = pvs
                .where((pv) => pv.moves.isNotEmpty)
                .toList(growable: false);
            final normalizedPvs = _normalizeToWhitePerspective(
              filteredPvs,
              fen,
            );
            final result = EnhancedCloudEval(
              fen: fen,
              knodes: knodes,
              depth: finalDepth > 0 ? finalDepth : 1,
              pvs: normalizedPvs.isEmpty
                  ? [Pv(moves: '', cp: 0)]
                  : normalizedPvs,
              isCancelled: false,
              requestedMultiPv: job.multiPV,
              nativeSearchId: nativeSearchId,
              completedDepth: reportIteration?.depth,
              completedPvs: completedReportPvs(),
            );

            // Try to stop the engine
            try {
              // This stop yields a bestmove for the next job to fence.
              _staleBestmovePending = true;
              _engine?.stdin = 'stop';
            } catch (_) {}

            if (!completer.isCompleted) {
              completer.complete(result);
              final sub = _currentSubscription;
              _currentSubscription = null;
              if (sub != null) {
                unawaited(sub.cancel());
              }
            }
            return result;
          },
        );
      } finally {
        stallDetector.cancel();
      }
    } catch (e, st) {
      debugPrint('❌ STOCKFISH: Failed to process job for $fen: $e');
      debugPrint('$st');
      if (!completer.isCompleted) {
        completer.completeError(e, st);
      }
      rethrow;
    }
  }

  List<Pv> _normalizeToWhitePerspective(List<Pv> pvs, String fen) {
    return normalizeStockfishPvsToWhitePerspective(pvs, fen);
  }

  Future<void> _waitUntilReady({
    Duration timeout = const Duration(
      seconds: 3,
    ), // Slightly longer timeout for Android
  }) async {
    if (_engine == null) {
      throw StateError('Stockfish engine is not initialized');
    }

    // Check for error or disposed state immediately
    final currentState = _engine!.state.value;
    if (currentState == StockfishState.error) {
      throw StateError('Stockfish engine is in error state');
    }
    if (currentState == StockfishState.disposed) {
      throw StateError('Stockfish engine was disposed');
    }

    if (currentState == StockfishState.ready) {
      await _configureEngineForAnalysis();
      return;
    }

    final completer = Completer<void>();
    late VoidCallback listener;
    late final Timer timer;

    listener = () {
      final state = _engine?.state.value;
      if (completer.isCompleted) return;

      if (state == StockfishState.ready) {
        completer.complete();
      } else if (state == StockfishState.error) {
        completer.completeError(StateError('Stockfish entered error state'));
      } else if (state == StockfishState.disposed) {
        completer.completeError(StateError('Stockfish was disposed'));
      }
    };

    _engine!.state.addListener(listener);

    // Use longer timeout on Android
    final effectiveTimeout = _isAndroid
        ? Duration(milliseconds: timeout.inMilliseconds + 1000)
        : timeout;

    timer = Timer(effectiveTimeout, () {
      if (!completer.isCompleted) {
        final state = _engine?.state.value;
        completer.completeError(
          TimeoutException(
            'Stockfish did not become ready within ${effectiveTimeout.inMilliseconds}ms (current state: $state)',
          ),
        );
      }
    });

    try {
      await completer.future;
      await _configureEngineForAnalysis();
    } finally {
      timer.cancel();
      try {
        _engine?.state.removeListener(listener);
      } catch (_) {}
    }
  }

  /// Acquires the instance lock, ensuring only one operation can create/dispose engine at a time.
  /// Returns a function to release the lock when done.
  Future<void Function()> _acquireInstanceLock() async {
    // Wait for any existing lock to be released
    while (_instanceLock != null && !_instanceLock!.isCompleted) {
      debugPrint('🔒 STOCKFISH: Waiting for instance lock...');
      try {
        await _instanceLock!.future.timeout(const Duration(seconds: 10));
      } catch (e) {
        debugPrint('⚠️ STOCKFISH: Instance lock wait timeout: $e');
        // Force release stale lock
        _instanceLock = null;
      }
    }

    // Acquire the lock
    _instanceLock = Completer<void>();
    debugPrint('🔒 STOCKFISH: Instance lock acquired');

    return () {
      if (_instanceLock != null && !_instanceLock!.isCompleted) {
        _instanceLock!.complete();
        debugPrint('🔓 STOCKFISH: Instance lock released');
      }
      _instanceLock = null;
    };
  }

  /// Safely disposes the current engine with proper cleanup timing.
  Future<void> _safeDisposeEngine() async {
    if (_engine == null) return;

    final engine = _engine!;

    debugPrint('🧹 STOCKFISH: Disposing engine (state: ${engine.state.value})');

    // Cancel any active subscription first
    try {
      await _currentSubscription?.cancel();
    } catch (_) {}
    _currentSubscription = null;
    await _detachEngineMonitor();

    // Send stop/quit to the engine regardless of its state so the native
    // process has a chance to exit cleanly.  On Android the native library
    // holds a global lock even while still starting up, so we must signal
    // quit even if the engine is not yet in the "ready" state.
    try {
      engine.stdin = 'stop';
      engine.stdin = 'quit';
      // Give engine time to process quit command
      await Future.delayed(const Duration(milliseconds: 100));
    } catch (e) {
      // If stdin throws (engine not accepting commands yet), fall back to FFI
      unawaited(_rawStockfishStdin('stop'));
      unawaited(_rawStockfishStdin('quit'));
      await Future.delayed(const Duration(milliseconds: 100));
      debugPrint('⚠️ STOCKFISH: Could not send quit via stdin: $e');
    }

    // Dispose the engine
    try {
      engine.dispose();
    } catch (e) {
      debugPrint(
        '⚠️ STOCKFISH: Dispose error (expected on some platforms): $e',
      );
    }

    final terminated = await _waitForEngineTermination(engine);
    debugPrint(
      terminated
          ? '✅ STOCKFISH: Engine termination confirmed'
          : '⚠️ STOCKFISH: Engine termination not confirmed; proceeding with Dart-side teardown',
    );

    if (identical(_engine, engine)) {
      _engine = null;
    }
    _lastDisposeTime = DateTime.now();

    // CRITICAL: Wait for native cleanup based on platform
    // Android's native Stockfish library is very strict about single instances
    final waitTime = _minDisposalWait;
    debugPrint(
      '⏳ STOCKFISH: Waiting ${waitTime.inMilliseconds}ms for native cleanup...',
    );
    await Future.delayed(waitTime);

    debugPrint('✅ STOCKFISH: Engine disposed and cleanup complete');
  }

  Future<bool> _waitForEngineTermination(Stockfish engine) async {
    final currentState = engine.state.value;
    if (currentState == StockfishState.disposed ||
        currentState == StockfishState.error) {
      return true;
    }

    final completer = Completer<bool>();
    late VoidCallback listener;
    late final Timer timer;

    listener = () {
      final nextState = engine.state.value;
      if (nextState == StockfishState.disposed ||
          nextState == StockfishState.error) {
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      }
    };

    engine.state.addListener(listener);
    timer = Timer(
      _isAndroid ? const Duration(seconds: 3) : const Duration(seconds: 2),
      () {
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      },
    );

    try {
      return await completer.future;
    } finally {
      timer.cancel();
      try {
        engine.state.removeListener(listener);
      } catch (_) {}
    }
  }

  /// Creates a new engine instance with proper timing.
  Future<Stockfish> _createEngineInstance() async {
    // Ensure minimum time has passed since last disposal
    if (_lastDisposeTime != null) {
      final timeSinceDispose = DateTime.now().difference(_lastDisposeTime!);
      final minWait = _minDisposalWait;
      if (timeSinceDispose < minWait) {
        final remainingWait = minWait - timeSinceDispose;
        debugPrint(
          '⏳ STOCKFISH: Waiting ${remainingWait.inMilliseconds}ms before creating new instance...',
        );
        await Future.delayed(remainingWait);
      }
    }

    debugPrint('🆕 STOCKFISH: Creating new engine instance...');
    final engine = Stockfish();
    debugPrint('✅ STOCKFISH: New engine instance created');
    return engine;
  }

  Future<void> _ensureEngineReady() async {
    final activeDispose = _disposeCompleter;
    if (activeDispose != null) {
      debugPrint('🔒 STOCKFISH: Waiting for in-flight disposal...');
      try {
        await activeDispose.future;
      } catch (e) {
        debugPrint('⚠️ STOCKFISH: In-flight disposal failed before init: $e');
      }
    }

    // If another call is already initializing, wait for it
    if (_isInitializing && _initCompleter != null) {
      debugPrint('🔒 STOCKFISH: Waiting for ongoing initialization...');
      try {
        await _initCompleter!.future.timeout(const Duration(seconds: 10));
        if (_engine != null && _engine!.state.value == StockfishState.ready) {
          return;
        }
      } catch (e) {
        debugPrint('⚠️ STOCKFISH: Init wait failed: $e');
      }
    }

    // Check if engine is already ready
    if (_engine != null && _engine!.state.value == StockfishState.ready) {
      await _configureEngineForAnalysis();
      return;
    }

    // Acquire initialization lock
    _isInitializing = true;
    // Failed, disposed and force-recovered inits complete this with an error
    // that only a concurrent caller is waiting for. With none waiting, that
    // error went to the zone as unhandled (CHESSEVER-1R1 "Stockfish
    // disposed"); waiters still see it through their own listener.
    _initCompleter = Completer<void>()..future.ignore();

    // Acquire global instance lock for thread-safety
    final releaseLock = await _acquireInstanceLock();

    int attempt = 0;
    final maxAttempts = _isAndroid ? 7 : 3;

    try {
      while (true) {
        attempt++;
        try {
          // Force reset if engine is in error state or disposed
          if (_engine == null ||
              _engine!.state.value == StockfishState.error ||
              _engine!.state.value == StockfishState.disposed) {
            debugPrint(
              '🔄 STOCKFISH: Reinitializing engine (state: ${_engine?.state.value}, attempt: $attempt/$maxAttempts)',
            );

            // Properly dispose old engine first with platform-specific timing
            if (_engine != null) {
              await _safeDisposeEngine();
            }

            // Create new engine instance with proper timing
            _engine = await _createEngineInstance();
          }

          await _waitUntilReady();
          _initCompleter?.complete();
          return;
        } catch (e, st) {
          debugPrint(
            '⚠️ STOCKFISH INIT: Engine not ready (attempt $attempt/$maxAttempts) – $e',
          );
          debugPrint('$st');

          final isMultipleInstanceError = e.toString().contains(
            'Multiple instances',
          );

          if (isMultipleInstanceError) {
            debugPrint(
              '🔄 STOCKFISH: Multiple instance error detected, forcing native quit',
            );
            // The native engine is still alive (Dart reference may be null).
            // Send "quit" directly via FFI so the native process can shut down
            // before we attempt to create a fresh instance.
            unawaited(_rawStockfishStdin('stop'));
            unawaited(_rawStockfishStdin('quit'));

            if (_engine != null) {
              final existingEngine = _engine!;
              final terminated = await _waitForEngineTermination(
                existingEngine,
              );
              if (terminated && identical(_engine, existingEngine)) {
                _engine = null;
              }
            }
            _lastDisposeTime = DateTime.now();

            // Aggressive back-off: give the native layer enough time to exit.
            // Waits: 1200 ms, 1600 ms, 2000 ms, 2400 ms, 2800 ms, 3200 ms, …
            final waitMs = 1200 + (attempt * 400);
            debugPrint('⏳ STOCKFISH: Waiting ${waitMs}ms before retry...');
            await Future.delayed(Duration(milliseconds: waitMs));
          } else {
            // Other errors - use standard reset
            await _resetEngineAfterFailure();
            await Future.delayed(Duration(milliseconds: 200 * attempt));
          }

          // Give up after max attempts
          if (attempt >= maxAttempts) {
            debugPrint(
              '❌ STOCKFISH: Max attempts ($maxAttempts) reached, giving up',
            );
            _initCompleter?.completeError(e, st);
            rethrow;
          }
        }
      }
    } finally {
      _isInitializing = false;
      releaseLock();
    }
  }

  Future<void> _configureEngineForAnalysis() async {
    if (_engine == null) return;
    // Attach before the identity guard so the idleness monitor is live for every
    // ready engine, not only the first time one is configured.
    _ensureEngineMonitor();
    if (identical(_configuredEngine, _engine)) return;
    // Fresh engine: MultiPV is back at its default, so the next job must write
    // it rather than assume the previous engine's width carried over.
    _appliedMultiPv = null;
    _searchInFlight = false;
    // CRITICAL: Configure Stockfish for analysis (not tablebase lookup)
    // Disable tablebase probing to force actual search with depth progression
    try {
      // Ask the engine to name itself so labels show the version actually
      // running. The monitor above reads the `id name` reply; the option list
      // and `uciok` that follow are ignored by every listener.
      _engine!.stdin = 'uci';
      _engine!.stdin = 'setoption name SyzygyProbeLimit value 0';
      _engine!.stdin = 'setoption name UCI_AnalyseMode value true';
      // Castling in PVs must use the king-to-rook (Chess960) encoding. dartchess
      // parses that form natively for BOTH standard and Fischer-random
      // positions, while the default two-square form is unparseable when a 960
      // king does not sit two files from its castling square — makeSan threw,
      // the whole engine line was dropped, and the board rendered one line
      // while the depth display kept climbing.
      _engine!.stdin = 'setoption name UCI_Chess960 value true';
      if (_isMobile) {
        // A single search thread avoids saturating mobile CPUs and the small
        // hash cap bounds native memory. These are set once per engine because
        // changing Hash clears Stockfish's transposition table.
        _engine!.stdin = 'setoption name Threads value 1';
        _engine!.stdin = 'setoption name Hash value 32';
      }
      _configuredEngine = _engine;
      debugPrint(
        '✅ Stockfish configured for progressive analysis'
        '${_isMobile ? " (1 thread, 32 MB hash)" : ""}',
      );
    } catch (e) {
      debugPrint('⚠️ Could not configure Stockfish tablebases: $e');
    }
  }

  Future<void> _softResetEngine() async {
    if (_engine == null) return;

    // Only proceed if engine is in a valid state
    final state = _engine!.state.value;
    if (state != StockfishState.ready && state != StockfishState.starting) {
      debugPrint('⚠️ STOCKFISH: Soft reset skipped, engine state: $state');
      return;
    }

    await _currentSubscription?.cancel();
    _currentSubscription = null;
    _ensureEngineMonitor();

    // If the previous job completed normally (bestmove received), the engine is
    // already idle — no need to send stop. Otherwise prove it, and NEVER fall
    // through to `setoption`/`position`/`go` on an unproven engine: `setoption`
    // blocks Stockfish's single UCI input thread inside wait_for_search_finished
    // until the live search ends, so everything written after it — including the
    // next `stop` — is never read. That is what leaves the board on one engine
    // line, or on no eval at all, and it cascades into every later job.
    if (_searchInFlight || !_previousJobCompleted) {
      final idle = await _forceEngineIdle();
      if (!idle) {
        debugPrint(
          '🔄 STOCKFISH: Engine would not stop searching — restarting rather '
          'than issuing commands it cannot read',
        );
        await _resetEngineAfterFailure();
        await _ensureEngineReady();
        _ensureEngineMonitor();
        _previousJobCompleted = false;
        return;
      }

      // Search idle is not the same as input thread alive. Probe it only on
      // this recovery path — a job whose predecessor ended on `bestmove` has
      // just been written to by the engine, so pinging it every time would only
      // add a round trip and risk restarting a healthy engine on a slow frame.
      if (!await _pingEngineInputThread()) {
        debugPrint('🔄 STOCKFISH: UCI input thread unresponsive — restarting');
        await _resetEngineAfterFailure();
        await _ensureEngineReady();
        _ensureEngineMonitor();
      }
    }

    // Mark that a new job is starting (not yet completed)
    _previousJobCompleted = false;

    // NOTE: We intentionally do NOT send 'ucinewgame', 'Clear Hash', or
    // 'isready' here. Per UCI protocol, ucinewgame is only needed between
    // different games — not between positions in the same analysis session.
    // Keeping the hash table intact lets Stockfish reuse transposition data
    // from prior searches, which significantly speeds up deepening.
  }

  /// Cleanup for hot restart. Sends `stop` + `quit` directly via FFI
  /// (bypasses the Dart wrapper's state check) so the native engine exits
  /// and its isolate can be killed by the hot restart mechanism.
  void prepareForHotRestart() {
    _queueGeneration++;

    // Only attempt native cleanup if we actually created an engine instance.
    // This avoids expensive FFI lookups and potential hangs on hot-restart
    // when the engine was never used or already disposed.
    if (_engine != null || _lastDisposeTime != null) {
      unawaited(_rawStockfishStdin('stop'));
      unawaited(_rawStockfishStdin('quit'));
    }

    if (_currentJob != null && !_currentJob!.completer.isCompleted) {
      _currentJob!.completer.complete(
        EnhancedCloudEval(
          fen: _currentJob!.fen,
          knodes: 0,
          depth: 0,
          pvs: [Pv(moves: '', cp: 0, mate: 0)],
          isCancelled: true,
          requestedMultiPv: _currentJob!.multiPV,
        ),
      );
    }
    _currentJob = null;
    _currentSubscription?.cancel();
    _currentSubscription = null;
    _monitorSubscription?.cancel();
    _monitorSubscription = null;
    _monitoredEngine = null;
    _searchInFlight = false;
    _searchIdleWaiter = null;
    _appliedMultiPv = null;
    _boardReachedDepth = 0;

    _completeQueuedJobsAsCancelled(reason: 'hotRestart');
    _isProcessing = false;
    _isInitializing = false;
    _initCompleter = null;
    _previousJobCompleted = true;

    if (_instanceLock != null && !_instanceLock!.isCompleted) {
      _instanceLock!.complete();
    }
    _instanceLock = null;

    // Don't call _engine!.dispose() (which also sends quit via the Dart
    // wrapper and can throw). The FFI quit above is sufficient.
    _engine = null;
    _lastDisposeTime = DateTime.now();
    _evaluationCache.clear();
  }

  void dispose() {
    // Complete current job synchronously — don't call async
    // _cancelCurrentEvaluation() since we're about to destroy the engine.
    if (_currentJob != null && !_currentJob!.completer.isCompleted) {
      _currentJob!.completer.complete(
        EnhancedCloudEval(
          fen: _currentJob!.fen,
          knodes: 0,
          depth: 0,
          pvs: [Pv(moves: '', cp: 0, mate: 0)],
          isCancelled: true,
          requestedMultiPv: _currentJob!.multiPV,
        ),
      );
    }
    _currentJob = null;
    // Don't await — engine is being destroyed, subscription will die with it.
    _currentSubscription?.cancel();
    _currentSubscription = null;
    _monitorSubscription?.cancel();
    _monitorSubscription = null;
    _monitoredEngine = null;
    _searchInFlight = false;
    _searchIdleWaiter = null;
    _appliedMultiPv = null;
    _boardReachedDepth = 0;

    _completeQueuedJobsAsCancelled(reason: 'dispose');
    _isProcessing = false;
    _queueGeneration++;
    _isInitializing = false;
    _initCompleter = null;
    _previousJobCompleted = true;

    // Release any pending instance lock
    if (_instanceLock != null && !_instanceLock!.isCompleted) {
      _instanceLock!.complete();
    }
    _instanceLock = null;

    // Dispose engine synchronously for dispose() call
    if (_engine != null) {
      try {
        _engine!.stdin = 'quit';
      } catch (_) {}
      try {
        _engine!.dispose();
      } catch (_) {}
      _engine = null;
      _lastDisposeTime = DateTime.now();
    }
    _evaluationCache.clear();
    debugPrint('🧹 STOCKFISH: Singleton disposed');
  }

  /// Async dispose with proper cleanup timing - use when you need to reinitialize afterwards.
  Future<void> disposeAsync() async {
    final activeDispose = _disposeCompleter;
    if (activeDispose != null) {
      await activeDispose.future;
      return;
    }

    final disposeCompleter = Completer<void>();
    _disposeCompleter = disposeCompleter;

    try {
      _queueGeneration++;
      await _cancelCurrentEvaluation();
      _completeQueuedJobsAsCancelled(reason: 'disposeAsync');
      _isProcessing = false;

      final releaseLock = await _acquireInstanceLock();
      try {
        _isInitializing = false;
        if (_initCompleter != null && !_initCompleter!.isCompleted) {
          _initCompleter!.completeError(StateError('Stockfish disposed'));
        }
        _initCompleter = null;

        // Use safe disposal with proper timing
        if (_engine != null) {
          await _safeDisposeEngine();
        }
      } finally {
        releaseLock();
      }

      _evaluationCache.clear();
      debugPrint('🧹 STOCKFISH: Singleton disposed async');
      disposeCompleter.complete();
    } catch (e, st) {
      if (!disposeCompleter.isCompleted) {
        disposeCompleter.completeError(e, st);
      }
      rethrow;
    } finally {
      if (identical(_disposeCompleter, disposeCompleter)) {
        _disposeCompleter = null;
      }
    }
  }

  void _completeQueuedJobsAsCancelled({required String reason}) {
    if (_jobQueue.isEmpty && _pendingJobs.isEmpty) return;

    final jobs = <_EvalJob>{..._jobQueue, ..._pendingJobs.values};
    var completed = 0;
    for (final job in jobs) {
      _pendingJobs.remove(job.key);
      if (!job.completer.isCompleted) {
        job.completer.complete(_cancelledEvalForJob(job));
        completed++;
      }
    }
    _jobQueue.clear();
    _pendingJobs.clear();

    if (completed > 0) {
      debugPrint('🛑 STOCKFISH: Cancelled $completed queued jobs ($reason)');
    }
  }

  EnhancedCloudEval _cancelledEvalForJob(_EvalJob job) {
    return EnhancedCloudEval(
      fen: job.fen,
      knodes: 0,
      depth: 0,
      pvs: [Pv(moves: '', cp: 0, mate: 0)],
      isCancelled: true,
      requestedMultiPv: job.multiPV,
    );
  }

  @visibleForTesting
  Future<EnhancedCloudEval> debugEnqueueQueuedEvaluationForTest({
    required String fen,
    int multiPV = 1,
    bool isCurrentPosition = false,
  }) {
    final key =
        'test_${DateTime.now().microsecondsSinceEpoch}_${_jobQueue.length}';
    final completer = Completer<EnhancedCloudEval>();
    final job = _EvalJob(
      fen,
      1,
      key,
      key,
      completer,
      multiPV: multiPV,
      isCurrentPosition: isCurrentPosition,
    );
    _jobQueue.add(job);
    _pendingJobs[key] = job;
    return completer.future;
  }

  /// Stand in for a board search that is running and has reached [reachedDepth],
  /// so the [boardHandoffDepth] gate can be exercised without a native engine.
  @visibleForTesting
  void debugSetRunningBoardSearchForTest({
    required String fen,
    required int reachedDepth,
    int multiPV = 3,
  }) {
    _currentJob = _EvalJob(
      fen,
      20,
      'test_running_$fen',
      'test_running_$fen',
      Completer<EnhancedCloudEval>(),
      multiPV: multiPV,
      isCurrentPosition: true,
    );
    _boardReachedDepth = reachedDepth;
  }

  @visibleForTesting
  void debugAdvanceBoardDepthForTest(int reachedDepth) {
    _boardReachedDepth = reachedDepth;
  }

  @visibleForTesting
  static bool debugIsBestmoveLineForTest(String line) => _isBestmoveLine(line);

  Future<void> _resetEngineAfterFailure() async {
    debugPrint('🔄 STOCKFISH: Resetting engine after failure...');

    // Cancel subscription first
    try {
      await _currentSubscription?.cancel();
    } catch (_) {}
    _currentSubscription = null;
    await _detachEngineMonitor();

    // Use safe disposal with platform-specific timing
    if (_engine != null) {
      await _safeDisposeEngine();
    } else {
      // Even if engine is null, record disposal time for proper timing
      _lastDisposeTime = DateTime.now();
    }

    debugPrint('✅ STOCKFISH: Engine reset complete');
  }

  /// Force recovery of the Stockfish engine when it's stuck or unresponsive.
  /// This will cancel all evaluations, dispose the current engine, and reinitialize.
  /// Use this when the engine is not responding and needs a hard reset.
  Future<void> forceRecovery() async {
    debugPrint('🔧 STOCKFISH: Force recovery initiated...');

    // Cancel everything first
    await cancelAllEvaluations();

    // Force dispose with proper timing
    if (_engine != null) {
      await _safeDisposeEngine();
    }

    // Clear initialization state
    _isInitializing = false;
    if (_initCompleter != null && !_initCompleter!.isCompleted) {
      _initCompleter!.completeError(StateError('Force recovery'));
    }
    _initCompleter = null;

    // Release instance lock if held
    if (_instanceLock != null && !_instanceLock!.isCompleted) {
      _instanceLock!.complete();
    }
    _instanceLock = null;

    // Extra wait time on Android to ensure native cleanup
    if (_isAndroid) {
      debugPrint('⏳ STOCKFISH: Extra recovery wait for Android...');
      await Future.delayed(const Duration(milliseconds: 500));
    }

    debugPrint(
      '✅ STOCKFISH: Force recovery complete, engine will reinitialize on next request',
    );
  }

  /// Check if the engine is currently in a healthy state
  bool get isEngineHealthy {
    return _engine != null && _engine!.state.value == StockfishState.ready;
  }

  /// True when engine exists but is in a terminal/broken state.
  bool get requiresRecovery {
    final state = _engine?.state.value;
    return state == StockfishState.error || state == StockfishState.disposed;
  }

  /// Get the current engine state for debugging
  String get engineStateDebug {
    if (_engine == null) return 'null';
    return _engine!.state.value.toString();
  }

  void clearCache() {
    debugPrint("🧹 CLEARING STOCKFISH EVALUATION CACHE");
    _evaluationCache.clear();
  }

  /// Force clear cache for debugging perspective issues
  void clearCacheForDebugging() {
    debugPrint("🧹 FORCE CLEARING ALL EVALUATION CACHES FOR DEBUGGING");
    _evaluationCache.clear();
  }
}

class _EvalJob {
  _EvalJob(
    this.fen,
    this.depth,
    this.key,
    this.cacheKey,
    this.completer, {
    this.searchDuration,
    this.maxDepth,
    this.maxNodes,
    this.multiPV = 3,
    this.onDepthUpdate,
    this.onPvUpdate,
    this.isCurrentPosition = false,
    this.allowCache = true,
    this.ownerId,
  });

  final String fen;
  final int depth;
  final String key; // Job key (includes ownerId) - for deduplication per owner
  final String cacheKey; // Cache key (FEN-based only) - for shared cache lookup
  final Completer<EnhancedCloudEval> completer;
  final Duration? searchDuration;
  final int? maxDepth;
  final int? maxNodes;
  final int multiPV;
  final Function(int depth, int knodes)? onDepthUpdate;
  final Function(List<Pv> pvs, int depth)? onPvUpdate;
  final bool
  isCurrentPosition; // True if this is the user's currently viewed position
  final bool allowCache;
  final String? ownerId; // Owner ID for per-provider job isolation
}
