import 'package:chessever2/widgets/paywall/game_report_access.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'dart:async';

import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/move_count_queue.dart';
import 'package:chessever2/repository/supabase/game_analysis_quota_repository.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/game_review/server_game_report.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

@immutable
class MobileGameReviewState {
  const MobileGameReviewState({
    this.reportState = const GameReportState(),
    this.fingerprint,
    this.revealedFingerprint,
    this.isEligible = false,
    this.isPreparing = false,
    this.unavailableMessage,
  });

  final GameReportState reportState;
  final String? fingerprint;
  final String? revealedFingerprint;
  final bool isEligible;

  /// The reader asked for a report and it has not started yet: the claim is
  /// still on its way. Shown like a running report, so the tap is answered.
  final bool isPreparing;
  final String? unavailableMessage;

  /// Whether classifications have been revealed for this game (sheet open and/or
  /// completed report). Notation attach uses
  /// [shouldShowReportClassificationsOnBoard] /
  /// [reportClassificationsForNotationAttach], which key off a completed
  /// matching report without requiring the sheet.
  bool get classificationsRevealed {
    if (fingerprint == null) return false;
    if (fingerprint == revealedFingerprint) return true;
    final report = reportState.report;
    return reportState.status == GameReportStatus.completed &&
        report != null &&
        report.fingerprint == fingerprint;
  }

  /// Whether the Game Analysis entry point should be shown at all. A live or
  /// move-less game offers nothing to analyze yet, so the button (and its
  /// "starts when the game ends" copy) is hidden until there is a real report
  /// to run or show.
  bool get shouldOfferAnalysis =>
      isEligible || reportState.status != GameReportStatus.idle;

  MobileGameReviewState copyWith({
    GameReportState? reportState,
    String? fingerprint,
    String? revealedFingerprint,
    bool? isEligible,
    bool? isPreparing,
    String? unavailableMessage,
    bool clearRevealed = false,
    bool clearUnavailableMessage = false,
  }) {
    return MobileGameReviewState(
      reportState: reportState ?? this.reportState,
      fingerprint: fingerprint ?? this.fingerprint,
      revealedFingerprint: clearRevealed
          ? null
          : (revealedFingerprint ?? this.revealedFingerprint),
      isEligible: isEligible ?? this.isEligible,
      isPreparing: isPreparing ?? this.isPreparing,
      unavailableMessage: clearUnavailableMessage
          ? null
          : (unavailableMessage ?? this.unavailableMessage),
    );
  }

  /// Value equality so [StateNotifierProvider] / `select` only rebuild when
  /// review fields that affect UI actually change (Riverpod best practice).
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MobileGameReviewState &&
        fingerprint == other.fingerprint &&
        revealedFingerprint == other.revealedFingerprint &&
        isEligible == other.isEligible &&
        isPreparing == other.isPreparing &&
        unavailableMessage == other.unavailableMessage &&
        reportState.status == other.reportState.status &&
        reportState.progress == other.reportState.progress &&
        reportState.completedPositions ==
            other.reportState.completedPositions &&
        reportState.totalPositions == other.reportState.totalPositions &&
        reportState.message == other.reportState.message &&
        identical(reportState.report, other.reportState.report);
  }

  @override
  int get hashCode => Object.hash(
    fingerprint,
    revealedFingerprint,
    isEligible,
    isPreparing,
    unavailableMessage,
    reportState.status,
    reportState.progress,
    reportState.completedPositions,
    reportState.totalPositions,
    reportState.message,
    reportState.report,
  );
}

/// Coordinates whole-game analysis for one board page.
///
/// Reports are on-demand. Generating one and opening the report both require
/// paid or active rewarded Premium access, including the first generation, and
/// the tap is where that is asked for. A report this device or the game's PGN
/// already holds is adopted for every tier, so the board, the notation and the
/// Game Analysis button read the same for a free account as for Premium.
/// Nothing is generated just from opening a board.
///
/// Premium used to auto-start a couple of seconds after the board went active.
/// Do not put that back: it spent engine time and battery on reports nobody had
/// asked to see, on every game they opened.
class MobileGameReviewController extends StateNotifier<MobileGameReviewState> {
  MobileGameReviewController({
    GameAnalysisReportController? reportController,
    Future<GameAnalysisClaimResult> Function(String fingerprint)? claimQuota,
    GameReportBookLookup? bookLookup,
    GameReportRemoteRunner? remoteRunner,
    bool remoteOnly = false,
    bool Function()? canAccess,
  }) : _canAccess = canAccess ?? (() => true),
       _reportController =
           reportController ??
           GameAnalysisReportController(
             bookLookup: bookLookup,
             // Analysis runs on the server when it can: the same classifier,
             // searched deeper than a phone can afford and without the 500 ms
             // per-position cap that makes on-device reports vary run to run.
             // The local passes remain the offline fallback.
             remoteRunner: remoteRunner ?? serverGameReportRunner(),
             // A broadcast game shows only the server's verdicts: no local
             // fallback, no session or disk copy (see
             // [GameAnalysisReportController]'s `remoteOnly`).
             remoteOnly: remoteOnly,
           ),
       _claimQuota =
           claimQuota ??
           ((_) async => const GameAnalysisClaimResult(
             allowed: false,
             reason: 'unconfigured',
             isPremium: false,
           )),
       super(const MobileGameReviewState()) {
    _reportController.addListener(_onReportChanged);
  }

  final bool Function() _canAccess;
  final GameAnalysisReportController _reportController;
  final Future<GameAnalysisClaimResult> Function(String fingerprint)
  _claimQuota;

  /// Extra listenable for modal sheet [AnimatedBuilder] (sheet is not a
  /// Riverpod consumer). Riverpod UI still watches [state] via the provider.
  final _ReviewSheetListenable _sheetListenable = _ReviewSheetListenable();
  ChessGame? _game;

  /// The game instance whose stored-report lookup last came back empty, by
  /// identity: a richer object for the same mainline is looked up afresh.
  ChessGame? _noStoredReportGame;
  int? _whiteRating;
  int? _blackRating;
  bool _active = false;

  /// Listenable for the review bottom sheet only. Prefer [ref.watch] on
  /// [mobileGameReviewProvider] for board/notation.
  Listenable get listenable => _sheetListenable;

  /// Public snapshot for sheet/tests. Board/notation should [ref.watch] the
  /// provider state instead of reading this from a held notifier reference.
  MobileGameReviewState get reviewState => state;

  /// The game last configured: the board's mainline and its PGN headers. The
  /// sheet reads the Toby rating's game facts from it.
  ChessGame? get game => _game;

  void _emit(MobileGameReviewState next) {
    state = next;
    _sheetListenable.tick();
  }

  void configure({
    required ChessGame game,
    required bool active,
    required bool finished,
    required int whiteRating,
    required int blackRating,
  }) {
    if (!mounted) return;
    final fingerprint = gameReportFingerprint(game);
    final changed = fingerprint != state.fingerprint;
    _game = game;
    _whiteRating = whiteRating > 0 ? whiteRating : null;
    _blackRating = blackRating > 0 ? blackRating : null;
    _active = active;

    if (changed) {
      _noStoredReportGame = null;
      _reportController.invalidate();
      _emit(
        MobileGameReviewState(
          fingerprint: fingerprint,
          isEligible: finished && game.mainline.isNotEmpty,
          unavailableMessage: _unavailableMessage(
            finished: finished,
            hasMoves: game.mainline.isNotEmpty,
          ),
        ),
      );
      // Previous generations: session memory, disk, then the saved game PGN.
      // Adopting one is local (no engine, no server call, no quota), so it
      // runs for every tier. Access is asked for when the report is opened.
      if (state.isEligible) {
        if (!_reportController.loadCachedReport(fingerprint)) {
          unawaited(_loadExistingReport(game));
        }
      }
    } else {
      final eligible = finished && game.mainline.isNotEmpty;
      final message = _unavailableMessage(
        finished: finished,
        hasMoves: game.mainline.isNotEmpty,
      );
      if (state.isEligible != eligible || state.unavailableMessage != message) {
        _emit(
          state.copyWith(
            isEligible: eligible,
            unavailableMessage: message,
            clearUnavailableMessage: message == null,
          ),
        );
      }
    }

    // Swiping the board page away (active:false for this game) stops a report
    // the reader started here. App background must not flip active false.
    // Going active again never auto-starts a *new* report, but may resume an
    // interrupted one (durable pending) via [_maybeResumeInterruptedRun].
    if (!active && _reportController.state.isRunning) {
      unawaited(_reportController.cancel());
    } else if (active) {
      unawaited(_maybeResumeInterruptedRun());
    }
  }

  /// Marks whether this board page is the visible game for review.
  ///
  /// [active] false cancels an in-flight report — use for swipe-away / game
  /// leave only. App background must not call this; use [onAppBackgrounded] /
  /// [onAppResumed] so the run can soft-continue or restart from scratch.
  void setActive(bool active) {
    if (!mounted || _active == active) return;
    _active = active;
    if (!active && _reportController.state.isRunning) {
      unawaited(_reportController.cancel());
    }
    // Becoming the visible page again: resume any durable interrupted run.
    if (active) {
      _noStoredReportGame = null;
      unawaited(_maybeResumeInterruptedRun());
    }
  }

  /// App entered background. Does not cancel a running report; marks it for
  /// [onAppResumed] recovery.
  void onAppBackgrounded() {
    if (!mounted) return;
    _reportController.noteAppBackgrounded();
  }

  /// App returned to foreground. Soft-continues a healthy run, or restarts the
  /// same analysis from scratch when the old loop is stuck — never the
  /// cancelled/"stopped" CTA solely because of backgrounding.
  Future<void> onAppResumed() async {
    if (!mounted) return;
    await _reportController.recoverAfterForeground();
    if (!mounted) return;
    // Process may have been killed mid-run (pending intent, no live loop).
    _noStoredReportGame = null;
    await _maybeResumeInterruptedRun();
  }

  /// A report this device or the game's saved PGN already holds. The known
  /// ratings travel with it so a PGN-restored report can anchor its game rating.
  Future<bool> _loadExistingReport(ChessGame game) =>
      _reportController.loadExistingReport(
        game,
        whiteRating: _whiteRating,
        blackRating: _blackRating,
      );

  /// Adopts a report the configured game already has, then restarts one that
  /// was interrupted (process death / dispose) without spending another
  /// free-tier claim.
  ///
  /// Adopting is local and runs for every tier. Restarting runs analysis, so it
  /// stays behind access.
  Future<void> _maybeResumeInterruptedRun() async {
    if (!mounted || !_active) return;
    if (!state.isEligible) return;
    if (_reportController.state.isRunning) return;
    if (_reportController.state.status == GameReportStatus.completed) return;
    final game = _game;
    final fingerprint = state.fingerprint;
    if (game == null || fingerprint == null) return;
    // configure() lands here on every board rebuild (each engine tick), so a
    // game that already missed is not looked up on disk and in its PGN again.
    if (!identical(_noStoredReportGame, game)) {
      if (await _loadExistingReport(game)) return;
      if (!mounted || !_active || state.fingerprint != fingerprint) return;
      _noStoredReportGame = game;
    }
    if (!_canAccess()) return;
    final interrupted = await _reportController.hasInterruptedRun(fingerprint);
    if (!interrupted ||
        !mounted ||
        !_active ||
        state.fingerprint != fingerprint) {
      return;
    }
    // Same user request that already claimed — re-enter analyze only.
    await _reportController.analyze(
      game,
      whiteRating: _whiteRating,
      blackRating: _blackRating,
    );
  }

  String? _unavailableMessage({
    required bool finished,
    required bool hasMoves,
  }) {
    if (!hasMoves) return 'Game analysis needs at least one move';
    if (!finished) return 'Game analysis starts when the game ends';
    return null;
  }

  void reveal() {
    if (!mounted || !_canAccess()) return;
    final fingerprint = state.fingerprint;
    if (fingerprint == null || fingerprint == state.revealedFingerprint) {
      return;
    }
    _emit(state.copyWith(revealedFingerprint: fingerprint));
  }

  /// Stops in-flight whole-game analysis if one is running.
  ///
  /// Swipe-away / game leave uses [setActive]/false) / [configure] which call
  /// the same report [GameAnalysisReportController.cancel]. Reopening the Game
  /// Analysis sheet does not call this—the existing report keeps running.
  /// App background does not cancel via this path.
  Future<void> stopAnalysis() async {
    if (!mounted || !_reportController.state.isRunning) return;
    await _reportController.cancel();
  }

  /// Explicit user-started analysis. Handles auth + daily quota + paywall.
  ///
  /// While a report is already generating, this is a no-op. The notation
  /// button can therefore reopen the progress sheet without restarting or
  /// cancelling the existing report.
  ///
  /// This is the only path a report is ever generated from in the app: the
  /// notation entry point and the sheet's Analyze / Retry action both land here.
  Future<void> requestAnalysis(BuildContext context) async {
    if (!mounted) return;
    if (!await ensureGameReportAccess(context) ||
        !mounted ||
        !context.mounted) {
      return;
    }
    if (_reportController.state.isRunning) return;
    if (state.isPreparing) {
      // A second tap while the first is still on its way joins it instead of
      // claiming and sending the game twice.
      await stream.firstWhere(
        (next) => !next.isPreparing,
        orElse: () => const MobileGameReviewState(),
      );
      return;
    }
    if (!state.isEligible) return;
    final game = _game;
    if (game == null) return;
    final sinceTap = Stopwatch()..start();
    final fingerprint = gameReportFingerprint(game);
    // Capture navigator context before any await so lints stay clean.
    final hostContext = context;
    Telemetry.log(TelemetryEvents.gameReportRequested, {
      'game_id': game.gameId,
      'trigger': 'button',
    });

    // Cached / already-completed reports never spend a free slot.
    if (await _loadExistingReport(game)) {
      Telemetry.log(TelemetryEvents.gameReportCompleted, {
        'game_id': game.gameId,
        'cache_hit': true,
      });
      return;
    }
    if (!mounted || !hostContext.mounted || state.fingerprint != fingerprint) {
      return;
    }

    _emit(state.copyWith(isPreparing: true));
    try {
      final claim = await _claimWithUi(hostContext, fingerprint);
      if (!mounted || !claim || state.fingerprint != fingerprint) return;

      final prepareMs = sinceTap.elapsedMilliseconds;
      final clock = Stopwatch()..start();
      await _reportController.analyze(
        game,
        whiteRating: _whiteRating,
        blackRating: _blackRating,
      );
      final status = _reportController.state.status;
      if (status != GameReportStatus.completed &&
          status != GameReportStatus.failed) {
        return;
      }
      final completed = status == GameReportStatus.completed;
      final timings = _reportController.lastRunTimings;
      Telemetry.log(
        completed
            ? TelemetryEvents.gameReportCompleted
            : TelemetryEvents.gameReportFailed,
        {
          'game_id': game.gameId,
          if (completed) 'cache_hit': false,
          'duration_ms': clock.elapsedMilliseconds,
          'prepare_ms': prepareMs,
          'engine': ?timings?.engine,
          'server_ms': ?timings?.serverMs,
          'load_ms': ?timings?.loadMs,
          'server_error': ?timings?.serverError,
        },
      );
    } finally {
      if (mounted && state.isPreparing && state.fingerprint == fingerprint) {
        _emit(state.copyWith(isPreparing: false));
      }
    }
  }

  /// Sheet "Retry" / "Analyze Game" — same gated path as the notation button.
  Future<void> retry([BuildContext? context]) async {
    if (!mounted || !_active) return;
    if (_reportController.state.isRunning) return;
    if (!state.isEligible) return;
    if (context != null) {
      await requestAnalysis(context);
      return;
    }
    // No context: nothing can be surfaced to the reader (no auth sheet, no
    // paywall), so the server claim is the only gate. Tests drive this seam;
    // every in-app entry point passes a context.
    if (!_canAccess()) return;
    final game = _game;
    if (game == null) return;
    final fingerprint = gameReportFingerprint(game);
    if (await _loadExistingReport(game)) return;
    if (!mounted || state.fingerprint != fingerprint) return;
    final claim = await _claimQuota(fingerprint);
    if (!claim.allowed || !mounted || state.fingerprint != fingerprint) return;
    await _reportController.analyze(
      game,
      whiteRating: _whiteRating,
      blackRating: _blackRating,
    );
  }

  /// The claim normally answers in a fraction of a second. Without a limit a
  /// bad connection kept the tap waiting with nothing to see.
  static const Duration _claimTimeout = Duration(seconds: 8);

  Future<GameAnalysisClaimResult> _claim(String fingerprint) =>
      _claimQuota(fingerprint).timeout(_claimTimeout);

  Future<bool> _claimWithUi(
    BuildContext hostContext,
    String fingerprint,
  ) async {
    try {
      final result = await _claim(fingerprint);
      if (result.allowed) return true;
      if (!hostContext.mounted) return false;

      if (result.needsAuth) {
        final authenticated = await requireFullAuthGuard(hostContext);
        if (!authenticated || !hostContext.mounted) return false;
        final retry = await _claim(fingerprint);
        if (retry.allowed) return true;
        if (!hostContext.mounted) return false;
        if (retry.dailyLimitReached || retry.reason == 'premium_required') {
          final subscribed = await showPremiumPaywallSheet(
            context: hostContext,
          );
          if (subscribed && hostContext.mounted) {
            final afterPay = await _claim(fingerprint);
            return afterPay.allowed;
          }
        }
        return false;
      }

      if (result.dailyLimitReached || result.reason == 'premium_required') {
        final subscribed = await showPremiumPaywallSheet(context: hostContext);
        if (subscribed && hostContext.mounted) {
          final afterPay = await _claim(fingerprint);
          return afterPay.allowed;
        }
        return false;
      }

      return false;
    } catch (e, st) {
      debugPrint('Game analysis quota claim failed: $e\n$st');
      if (!hostContext.mounted) return false;
      // The claim got no answer, which is not a refusal. A reader whose access
      // is already confirmed goes on; the phone can analyse offline.
      if (_canAccess()) return true;
      return showPremiumPaywallSheet(context: hostContext);
    }
  }

  void _onReportChanged() {
    if (!mounted) return;
    var next = state.copyWith(
      reportState: _reportController.state,
      isPreparing: _reportController.state.isRunning ? false : null,
    );
    if (_reportController.state.status == GameReportStatus.completed &&
        next.fingerprint != null &&
        next.fingerprint != next.revealedFingerprint) {
      next = next.copyWith(revealedFingerprint: next.fingerprint);
    }
    _emit(next);
  }

  @override
  void dispose() {
    _reportController.removeListener(_onReportChanged);
    _reportController.dispose();
    _sheetListenable.dispose();
    super.dispose();
  }
}

/// Per-board-page game review. [StateNotifierProvider] so UI watches immutable
/// [MobileGameReviewState] and rebuilds when report status/progress changes —
/// including when the report completes and notation should attach icons.
final mobileGameReviewProvider = StateNotifierProvider.autoDispose
    .family<
      MobileGameReviewController,
      MobileGameReviewState,
      ChessBoardProviderParams
    >((ref, params) {
      return MobileGameReviewController(
        canAccess: () => ref.read(premiumAccessProvider),
        claimQuota: (fingerprint) =>
            ref.read(gameAnalysisQuotaRepositoryProvider).claim(fingerprint),
        bookLookup: _gamebaseBookLookup(ref),
        remoteRunner: serverGameReportRunner(
          gameId: reportDatabaseGameId(params.game),
        ),
        remoteOnly: params.game.source == GameSource.supabase,
      );
    });

/// The Supabase `games.id` behind a board's game, or null when it has none.
///
/// The report request names this id so the Worker can keep the finished report
/// on the stored game for every other viewer. Only a game opened from a
/// broadcast is a `games` row. Every other source carries an id of its own
/// making (a gamebase UUID, `saved_analysis_<id>`, `editor_<time>`), which
/// names no row and is not sent.
@visibleForTesting
String? reportDatabaseGameId(GamesTourModel game) =>
    game.source == GameSource.supabase ? game.gameId : null;

/// Opening-tree lookup backed by the game database.
///
/// Returns null without a key so book detection stays off rather than throwing
/// once per opening move on every report.
GameReportBookLookup? _gamebaseBookLookup(Ref ref) {
  final repository = ref.read(gamebaseRepositoryProvider);
  if (!repository.hasApiKey) return null;
  final counts = ref.read(moveCountQueueProvider);
  return (fen, uci, path) async {
    // Same request the board's opening-explorer panel makes: handing over the
    // move line is what lets the backend answer past its indexed opening
    // window, where a fen-only query returns an empty tree.
    final response = await counts.ask(
      fen: fen,
      moves: path,
      send: () => repository.getMoveAggregates(fen: fen, moves: path),
    );
    for (final aggregate in response.data.moves) {
      if (gamebaseAggregateMatchesMove(aggregate.uci, uci)) {
        return aggregate.total;
      }
    }
    // The position is known but this continuation is not in it — a real answer
    // of "no games", distinct from a failed lookup.
    return 0;
  };
}

/// Whether a gamebase aggregate row and a board move are the same move.
///
/// They disagree on castling: dartchess gives the board `e1h1` while the
/// backend answers `e1g1`. Compared raw, every castle read as a move the
/// database had never seen — which, under the old walk, ended book detection at
/// the first time either side castled.
///
/// Pure helper so a unit test can hold the two spellings together.
bool gamebaseAggregateMatchesMove(String aggregateUci, String moveUci) =>
    aggregateUci == moveUci ||
    GamebaseRepository.alternateCastlingUci(moveUci) == aggregateUci;

/// Private listenable so the modal sheet can rebuild without being a Riverpod
/// consumer, while board/notation use [mobileGameReviewProvider] properly.
class _ReviewSheetListenable extends ChangeNotifier {
  void tick() => notifyListeners();
}

/// Whether notation/board should attach classification icons from the review
/// report for the board game identified by [boardGameFingerprint].
///
/// A **completed** report for this game is enough — the user does not need to
/// open the Game Analysis sheet (or any other reveal gesture). Sheet open still
/// sets [MobileGameReviewState.revealedFingerprint] for other UI, but icons
/// must light up as soon as the report finishes.
///
/// Pure helper so unit tests can drive the same gate the board screen uses.
bool shouldShowReportClassificationsOnBoard({
  required MobileGameReviewState reviewState,
  required String boardGameFingerprint,
}) {
  final report = reviewState.reportState.report;
  if (report == null) return false;
  if (reviewState.reportState.status != GameReportStatus.completed) {
    return false;
  }
  // Accept a match on the live board game or the review controller's
  // configured fingerprint so a navigator rebuild cannot drop icons.
  if (report.fingerprint == boardGameFingerprint) return true;
  final stateFp = reviewState.fingerprint;
  return stateFp != null && report.fingerprint == stateFp;
}

/// How many mainline moves a completed report has judged for this game, or 0
/// when no report covers it.
///
/// This is deliberately the *analysed* move count, not the labelled one. The
/// report walks every mainline move and chips only the ones that deserve a
/// symbol, so a bare move is a verdict of its own — "nothing to say here" — and
/// callers use this to stop an imported annotation from filling that silence.
int reportClassificationCoverage({
  required MobileGameReviewState reviewState,
  required String boardGameFingerprint,
}) {
  if (!shouldShowReportClassificationsOnBoard(
    reviewState: reviewState,
    boardGameFingerprint: boardGameFingerprint,
  )) {
    return 0;
  }
  return reviewState.reportState.report?.moves.length ?? 0;
}

/// Zero-based mainline move index → classification for notation chips.
///
/// Uses mainline order (index in [GameAnalysisReport.moves]) so notation tokens
/// keyed by `node.ply - startingPly` / pointer[0] align even if a move's
/// 1-based [GameReportMove.ply] were ever off-by-one.
Map<int, GameMoveClassification> gameReportClassificationByMoveIndex(
  GameAnalysisReport report,
) {
  final out = <int, GameMoveClassification>{};
  for (var i = 0; i < report.moves.length; i++) {
    final classification = report.moves[i].classification;
    if (classification == null) continue;
    out[i] = classification;
  }
  return out;
}

/// Report-derived classification map ready for notation/board attach, or empty
/// when the gate fails. Drives the same inputs `_MovesDisplay` uses without
/// requiring the review sheet to call [MobileGameReviewController.reveal].
Map<int, GameMoveClassification> reportClassificationsForNotationAttach({
  required MobileGameReviewState reviewState,
  required String boardGameFingerprint,
}) {
  if (!shouldShowReportClassificationsOnBoard(
    reviewState: reviewState,
    boardGameFingerprint: boardGameFingerprint,
  )) {
    return const <int, GameMoveClassification>{};
  }
  final report = reviewState.reportState.report;
  if (report == null) return const <int, GameMoveClassification>{};
  return gameReportClassificationByMoveIndex(report);
}
