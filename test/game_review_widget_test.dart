import 'dart:async';
import 'dart:io' as io;

import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/supabase/game_analysis_quota_repository.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_provider.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_sheet.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_sheet_host.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<GameAnalysisClaimResult> _allowClaim(String _) async =>
    const GameAnalysisClaimResult(
      allowed: true,
      reason: 'premium',
      isPremium: true,
    );

void main() {
  test('free controller cannot generate even its first report', () async {
    // A stored report is adopted for every tier, so idle only speaks about
    // generation when this game has none: empty session map, empty store.
    GameAnalysisReportController.clearSessionCacheForTest();
    addTearDown(GameAnalysisReportController.clearSessionCacheForTest);
    var claims = 0;
    final controller = MobileGameReviewController(
      reportController: GameAnalysisReportController(
        store: GameAnalysisReportStore.memory(),
      ),
      canAccess: () => false,
      claimQuota: (_) async {
        claims++;
        return const GameAnalysisClaimResult(
          allowed: true,
          reason: 'free',
          isPremium: false,
        );
      },
    );
    addTearDown(controller.dispose);
    controller.configure(
      game: ChessGame.fromPgn('locked-first', '[Result "1-0"]\n\n1. e4 e5 1-0'),
      active: true,
      finished: true,
      whiteRating: 0,
      blackRating: 0,
    );
    await controller.retry();
    expect(claims, 0);
    expect(controller.reviewState.reportState.status, GameReportStatus.idle);
  });

  test('review eligibility and reveal state follow the configured game', () {
    final controller = MobileGameReviewController(claimQuota: _allowClaim);
    addTearDown(controller.dispose);
    final game = ChessGame.fromPgn('eligibility', '1. e4 e5 *');

    controller.configure(
      game: game,
      active: false,
      finished: false,
      whiteRating: 0,
      blackRating: 0,
    );
    expect(controller.reviewState.isEligible, isFalse);
    expect(
      controller.reviewState.unavailableMessage,
      contains('when the game ends'),
    );

    controller.configure(
      game: game,
      active: false,
      finished: true,
      whiteRating: 0,
      blackRating: 0,
    );
    expect(controller.reviewState.isEligible, isTrue);
    expect(controller.reviewState.reportState.status, GameReportStatus.idle);
    expect(controller.reviewState.classificationsRevealed, isFalse);
    controller.reveal();
    expect(controller.reviewState.classificationsRevealed, isTrue);
  });

  // Report generation is on-demand for EVERY tier. Premium used to auto-start
  // a couple of seconds after the board went active; nothing may bring a report
  // into being now except the reader asking for one.
  test('no tier starts a report from opening or resuming a board', () async {
    var claims = 0;
    final controller = MobileGameReviewController(
      reportController: GameAnalysisReportController(evaluator: _evaluator),
      claimQuota: (fingerprint) async {
        claims++;
        return const GameAnalysisClaimResult(
          allowed: true,
          reason: 'premium',
          isPremium: true,
        );
      },
    );
    addTearDown(controller.dispose);

    controller.configure(
      game: ChessGame.fromPgn(
        'no-auto',
        '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
      ),
      active: true,
      finished: true,
      whiteRating: 2100,
      blackRating: 2050,
    );
    // Board goes away and comes back — still nothing.
    controller.setActive(false);
    controller.setActive(true);
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(controller.reviewState.isEligible, isTrue);
    expect(controller.reviewState.reportState.status, GameReportStatus.idle);
    expect(claims, 0, reason: 'a quota slot must never be spent unasked');

    // Asking is what runs it, and premium may ask for as many games as it likes
    // (the server RPC returns allowed without spending a slot).
    await controller.retry();
    expect(claims, 1);
    expect(
      controller.reviewState.reportState.status,
      GameReportStatus.completed,
    );
  });

  test(
    'swipe-away setActive(false) cancels running report; resume does not auto-start',
    () async {
      final gate = Completer<void>();
      var claims = 0;
      Future<EnhancedCloudEval> blockedEvaluator(
        String fen, {
        required int depth,
        required int multiPv,
        required String ownerId,
        void Function(int reachedDepth, int knodes)? onProgress,
      }) async {
        await gate.future;
        return EnhancedCloudEval(
          fen: fen,
          knodes: 100,
          depth: depth,
          pvs: [Pv(moves: 'e2e4', cp: 0)],
          requestedMultiPv: multiPv,
        );
      }

      final reportController = GameAnalysisReportController(
        evaluator: blockedEvaluator,
      );
      final controller = MobileGameReviewController(
        reportController: reportController,
        claimQuota: (_) async {
          claims++;
          return const GameAnalysisClaimResult(
            allowed: true,
            reason: 'premium',
            isPremium: true,
          );
        },
      );
      addTearDown(controller.dispose);

      controller.configure(
        game: ChessGame.fromPgn(
          'swipe-cancel',
          '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
        ),
        active: true,
        finished: true,
        whiteRating: 2100,
        blackRating: 2050,
      );

      // Start without awaiting completion (evaluator is gated).
      unawaited(controller.retry());
      for (
        var i = 0;
        i < 50 && !controller.reviewState.reportState.isRunning;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.running,
      );
      expect(claims, 1);

      // Swipe-away / game leave cancels promptly via setActive(false).
      controller.setActive(false);
      // Status must leave running without waiting on the blocked evaluator.
      for (
        var i = 0;
        i < 20 && controller.reviewState.reportState.isRunning;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(controller.reviewState.reportState.isRunning, isFalse);
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.cancelled,
      );
      // Cancelled surfaces as retry CTA, not in-progress %.
      expect(
        controller.reviewState.reportState.status == GameReportStatus.running,
        isFalse,
      );

      // Resume must not auto-start a new report or spend another claim.
      final claimsBeforeResume = claims;
      controller.setActive(true);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controller.reviewState.reportState.isRunning, isFalse);
      expect(claims, claimsBeforeResume);

      gate.complete();
      // Explicit ask after stop can run again.
      await controller.retry();
      expect(claims, claimsBeforeResume + 1);
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.completed,
      );
    },
  );

  // App background must not cancel an in-flight report. Lifecycle marks
  // background, resume soft-continues when the loop can still make progress.
  test(
    'background + resume soft-continues running report without re-claim',
    () async {
      final gate = Completer<void>();
      var claims = 0;
      var evalCalls = 0;
      Future<EnhancedCloudEval> gatedThenCompleteEvaluator(
        String fen, {
        required int depth,
        required int multiPv,
        required String ownerId,
        void Function(int reachedDepth, int knodes)? onProgress,
      }) async {
        evalCalls++;
        // First call blocks (simulates mid-run when app backgrounds).
        if (!gate.isCompleted) {
          await gate.future;
        }
        return EnhancedCloudEval(
          fen: fen,
          knodes: 100,
          depth: depth,
          pvs: [Pv(moves: 'e2e4', cp: 0)],
          requestedMultiPv: multiPv,
        );
      }

      final reportController = GameAnalysisReportController(
        evaluator: gatedThenCompleteEvaluator,
      );
      final controller = MobileGameReviewController(
        reportController: reportController,
        claimQuota: (_) async {
          claims++;
          return const GameAnalysisClaimResult(
            allowed: true,
            reason: 'premium',
            isPremium: true,
          );
        },
      );
      addTearDown(controller.dispose);

      controller.configure(
        game: ChessGame.fromPgn(
          'bg-continue',
          '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
        ),
        active: true,
        finished: true,
        whiteRating: 2100,
        blackRating: 2050,
      );

      unawaited(controller.retry());
      for (
        var i = 0;
        i < 50 && !controller.reviewState.reportState.isRunning;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.running,
      );
      expect(claims, 1);
      final claimsAtRun = claims;

      // App background: mark suspended, do NOT setActive(false).
      controller.onAppBackgrounded();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.running,
        reason: 'background must not flip report to cancelled/stopped',
      );
      expect(
        controller.reviewState.reportState.message,
        isNot(contains('cancelled')),
      );
      expect(claims, claimsAtRun);

      // Unblock before soft-recovery window ends so the same run advances.
      gate.complete();
      await controller.onAppResumed();
      for (
        var i = 0;
        i < 80 &&
            controller.reviewState.reportState.status !=
                GameReportStatus.completed;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.completed,
      );
      expect(claims, claimsAtRun, reason: 'resume must not re-claim quota');
      expect(evalCalls, greaterThan(0));
    },
  );

  test(
    'background + stalled resume hard-restarts from scratch without re-claim',
    () async {
      final firstHang = Completer<void>();
      var claims = 0;
      var evalCalls = 0;
      Future<EnhancedCloudEval> hangFirstThenSucceed(
        String fen, {
        required int depth,
        required int multiPv,
        required String ownerId,
        void Function(int reachedDepth, int knodes)? onProgress,
      }) async {
        evalCalls++;
        // First session's first eval never progresses → soft recovery fails.
        if (evalCalls == 1) {
          await firstHang.future;
        }
        return EnhancedCloudEval(
          fen: fen,
          knodes: 100,
          depth: depth,
          pvs: [Pv(moves: 'e2e4', cp: 0)],
          requestedMultiPv: multiPv,
        );
      }

      final reportController = GameAnalysisReportController(
        evaluator: hangFirstThenSucceed,
      )..softRecoveryWindow = const Duration(milliseconds: 80);
      final controller = MobileGameReviewController(
        reportController: reportController,
        claimQuota: (_) async {
          claims++;
          return const GameAnalysisClaimResult(
            allowed: true,
            reason: 'premium',
            isPremium: true,
          );
        },
      );
      addTearDown(controller.dispose);

      controller.configure(
        game: ChessGame.fromPgn(
          'bg-hard-restart',
          '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
        ),
        active: true,
        finished: true,
        whiteRating: 2100,
        blackRating: 2050,
      );

      unawaited(controller.retry());
      for (
        var i = 0;
        i < 50 && !controller.reviewState.reportState.isRunning;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(controller.reviewState.reportState.isRunning, isTrue);
      expect(claims, 1);

      controller.onAppBackgrounded();
      // Soft window expires with no progress → hard restart same game.
      await controller.onAppResumed();

      for (
        var i = 0;
        i < 100 &&
            controller.reviewState.reportState.status !=
                GameReportStatus.completed;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.completed,
        reason: 'stalled run must restart from scratch and finish',
      );
      expect(claims, 1, reason: 'hard restart must not re-claim');
      expect(
        controller.reviewState.reportState.message,
        isNot(contains('cancelled')),
      );
      // Release hung first-session future so the abandoned loop can exit.
      firstHang.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    },
  );

  test(
    'interrupted pending run resumes on configure without re-claim',
    () async {
      // Unique line so session cache from other tests cannot satisfy this fp.
      final game = ChessGame.fromPgn(
        'pending-resume',
        '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n'
            '1. c4 c5 2. Nc3 Nc6 1-0',
      );
      final store = GameAnalysisReportStore.memory();
      final fingerprint = gameReportFingerprint(game);
      await store.markPending(fingerprint);
      var claims = 0;
      final reportController = GameAnalysisReportController(
        evaluator: _evaluator,
        store: store,
      );
      final controller = MobileGameReviewController(
        reportController: reportController,
        claimQuota: (_) async {
          claims++;
          return const GameAnalysisClaimResult(
            allowed: true,
            reason: 'premium',
            isPremium: true,
          );
        },
      );
      addTearDown(() {
        controller.dispose();
        // Store-backed completes write the static session map — isolate peers.
        GameAnalysisReportController.clearSessionCacheForTest();
      });

      controller.configure(
        game: game,
        active: true,
        finished: true,
        whiteRating: 2100,
        blackRating: 2050,
      );

      for (
        var i = 0;
        i < 100 &&
            controller.reviewState.reportState.status !=
                GameReportStatus.completed;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.completed,
        reason:
            'durable pending must auto-restart analysis after process death',
      );
      expect(
        claims,
        0,
        reason: 'interrupted resume must not spend a new claim',
      );
      expect(await store.isPending(fingerprint), isFalse);
    },
  );

  test(
    'explicit stop cancels, but reopening/retry keeps a running report',
    () async {
      final gate = Completer<void>();
      var claims = 0;
      Future<EnhancedCloudEval> blockedEvaluator(
        String fen, {
        required int depth,
        required int multiPv,
        required String ownerId,
        void Function(int reachedDepth, int knodes)? onProgress,
      }) async {
        await gate.future;
        return EnhancedCloudEval(
          fen: fen,
          knodes: 100,
          depth: depth,
          pvs: [Pv(moves: 'e2e4', cp: 0)],
          requestedMultiPv: multiPv,
        );
      }

      final reportController = GameAnalysisReportController(
        evaluator: blockedEvaluator,
      );
      final controller = MobileGameReviewController(
        reportController: reportController,
        claimQuota: (fingerprint) async {
          claims++;
          return _allowClaim(fingerprint);
        },
      );
      addTearDown(controller.dispose);

      controller.configure(
        game: ChessGame.fromPgn(
          'second-tap',
          '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
        ),
        active: true,
        finished: true,
        whiteRating: 2100,
        blackRating: 2050,
      );

      unawaited(controller.retry());
      for (
        var i = 0;
        i < 50 && !controller.reviewState.reportState.isRunning;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(controller.reviewState.reportState.isRunning, isTrue);

      // Reopening/retrying attaches to the same work and does not claim again.
      await controller.retry();
      expect(controller.reviewState.reportState.isRunning, isTrue);
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.running,
      );
      expect(claims, 1);

      // Explicit cancellation remains available for true leave/stop paths.
      await controller.stopAnalysis();
      expect(controller.reviewState.reportState.isRunning, isFalse);
      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.cancelled,
      );

      gate.complete();
    },
  );

  test('openGameReview analyze-then-sheet; mid-run reconnect without cancel', () {
    final boardSource = io.File(
      'lib/screens/chessboard/chess_board_screen_new.dart',
    ).readAsStringSync();
    final openIndex = boardSource.indexOf('void openGameReview()');
    expect(openIndex, greaterThan(0));
    final openBody = boardSource.substring(openIndex, openIndex + 1800);

    // Never kill an in-flight report from the notation entry point.
    expect(openBody, isNot(contains('stopAnalysis()')));
    expect(openBody, contains('alreadyRunning'));
    expect(openBody, contains('reportState.isRunning'));
    expect(openBody, contains('setGameReviewVisible(true)'));
    expect(openBody, contains('sheet.target.value = params'));
    expect(openBody, contains('requestAnalysis(context)'));

    // Fresh generate must request analysis BEFORE opening the sheet (silent load).
    final analyzeIdx = openBody.indexOf('requestAnalysis(context)');
    final openAfterAnalyzeIdx = openBody.indexOf(
      'setGameReviewVisible(true)',
      analyzeIdx,
    );
    expect(analyzeIdx, greaterThan(0));
    expect(
      openAfterAnalyzeIdx,
      greaterThan(analyzeIdx),
      reason:
          'fresh generate opens the sheet only after requestAnalysis returns',
    );

    // Mid-run branch reconnects the sheet without calling requestAnalysis first.
    final runningBranchIdx = openBody.indexOf('if (alreadyRunning)');
    expect(runningBranchIdx, greaterThan(0));
    final runningBranch = openBody.substring(
      runningBranchIdx,
      openBody.indexOf('// Fresh generate', runningBranchIdx),
    );
    expect(runningBranch, contains('setGameReviewVisible(true)'));
    expect(runningBranch, isNot(contains('requestAnalysis')));
    expect(runningBranch, isNot(contains('stopAnalysis')));

    final reportSource = io.File(
      'lib/screens/chessboard/game_review/game_analysis_report.dart',
    ).readAsStringSync();
    // Cancel must set cancelled status before awaiting Stockfish teardown.
    final cancelIdx = reportSource.indexOf('Future<void> cancel() async');
    expect(cancelIdx, greaterThan(0));
    final cancelBody = reportSource.substring(cancelIdx, cancelIdx + 800);
    final statusBeforeAwait =
        cancelBody.indexOf('GameReportStatus.cancelled') <
        cancelBody.indexOf('cancelEvaluationsForOwner');
    expect(
      statusBeforeAwait,
      isTrue,
      reason: 'UI status must leave running before engine cancel await',
    );
    expect(
      cancelBody,
      isNot(contains('will restart when this game is active')),
    );

    // requestAnalysis must no-op while running (keep mid-run alive).
    final providerSource = io.File(
      'lib/screens/chessboard/game_review/game_review_provider.dart',
    ).readAsStringSync();
    final requestIdx = providerSource.indexOf(
      'Future<void> requestAnalysis(BuildContext context) async',
    );
    expect(requestIdx, greaterThan(0));
    final requestBody = providerSource.substring(requestIdx, requestIdx + 600);
    expect(
      requestBody,
      contains('if (_reportController.state.isRunning) return;'),
    );
    expect(requestBody, isNot(contains('stopAnalysis')));
    expect(requestBody, isNot(contains('cancel()')));

    // Board eval must resume when the review sheet hides, and must not hard-defer
    // MultiPV while the sheet is open (Arun #285 freeze collateral).
    final boardProviderSource = io.File(
      'lib/screens/chessboard/provider/chess_board_screen_provider_new.dart',
    ).readAsStringSync();
    expect(
      boardProviderSource,
      isNot(contains('_deferredReviewEvaluationFen')),
    );
    expect(
      boardProviderSource,
      isNot(contains('Deferring board evaluation while sheet is visible')),
    );
    final setVisibleIdx = boardProviderSource.indexOf(
      'Future<void> setGameReviewVisible(bool visible) async',
    );
    expect(setVisibleIdx, greaterThan(0));
    final setVisibleBody = boardProviderSource.substring(
      setVisibleIdx,
      setVisibleIdx + 450,
    );
    expect(setVisibleBody, contains('if (!visible)'));
    expect(setVisibleBody, contains('_updateEvaluation(force: true)'));
    // No early-return that clears isEvaluating solely because the sheet is open.
    final updateIdx = boardProviderSource.indexOf('void _updateEvaluation({');
    expect(updateIdx, greaterThan(0));
    final updateHead = boardProviderSource.substring(
      updateIdx,
      updateIdx + 700,
    );
    expect(updateHead, isNot(contains('if (_gameReviewVisible)')));
  });

  test(
    'completed report auto-reveals classifications without opening the sheet',
    () async {
      final chessGame = ChessGame.fromPgn(
        'auto-reveal',
        '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
      );
      final reportController = GameAnalysisReportController(
        evaluator: _evaluator,
      );
      final controller = MobileGameReviewController(
        reportController: reportController,
        claimQuota: _allowClaim,
      );
      addTearDown(controller.dispose);

      controller.configure(
        game: chessGame,
        active: true,
        finished: true,
        whiteRating: 2100,
        blackRating: 2050,
      );
      // On-demand for every tier: configuring the board never starts a report.
      expect(controller.reviewState.reportState.status, GameReportStatus.idle);
      await controller.retry();
      for (
        var i = 0;
        i < 40 &&
            controller.reviewState.reportState.status !=
                GameReportStatus.completed;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(
        controller.reviewState.reportState.status,
        GameReportStatus.completed,
      );
      // Icons must light up when the report finishes — no sheet open required.
      expect(controller.reviewState.classificationsRevealed, isTrue);

      final report = controller.reviewState.reportState.report!;
      final boardFp = gameReportFingerprint(chessGame);
      expect(
        shouldShowReportClassificationsOnBoard(
          reviewState: controller.reviewState,
          boardGameFingerprint: boardFp,
        ),
        isTrue,
      );
      final byIndex = gameReportClassificationByMoveIndex(report);
      expect(byIndex, isNotEmpty);
      // Zero-based indexes for notation tokens.
      expect(byIndex.containsKey(0), isTrue);

      // Same map `_MovesDisplay` attaches — without calling reveal() via sheet.
      final attachMap = reportClassificationsForNotationAttach(
        reviewState: controller.reviewState,
        boardGameFingerprint: boardFp,
      );
      expect(attachMap, isNotEmpty);
      expect(attachMap.containsKey(0), isTrue);
      expect(attachMap, equals(byIndex));
    },
  );

  test(
    'notation attach map is non-empty for completed report without reveal()',
    () {
      final chessGame = ChessGame.fromPgn(
        'attach-no-reveal',
        '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
      );
      final boardFp = gameReportFingerprint(chessGame);
      // Simulate a completed report that landed in state without ever calling
      // reveal() (sheet never opened). Gate must still allow notation attach.
      final report = GameAnalysisReport(
        fingerprint: boardFp,
        positions: const [],
        moves: [
          GameReportMove(
            ply: 1,
            san: 'e4',
            uci: 'e2e4',
            isWhite: true,
            classification: GameMoveClassification.bestMove,
            evaluation: const GameReportLine(
              moves: ['e7e5'],
              depth: 12,
              centipawns: 20,
            ),
          ),
          GameReportMove(
            ply: 2,
            san: 'e5',
            uci: 'e7e5',
            isWhite: false,
            classification: GameMoveClassification.blunder,
            evaluation: const GameReportLine(
              moves: ['g1f3'],
              depth: 12,
              centipawns: -90,
            ),
          ),
        ],
        whiteAccuracy: 90,
        blackAccuracy: 40,
        generatedAt: DateTime.utc(2026, 1, 1),
      );
      final reviewState = MobileGameReviewState(
        fingerprint: boardFp,
        // revealedFingerprint deliberately null — sheet never opened.
        isEligible: true,
        reportState: GameReportState(
          status: GameReportStatus.completed,
          progress: 1,
          report: report,
        ),
      );

      expect(reviewState.revealedFingerprint, isNull);
      expect(
        shouldShowReportClassificationsOnBoard(
          reviewState: reviewState,
          boardGameFingerprint: boardFp,
        ),
        isTrue,
      );
      final attachMap = reportClassificationsForNotationAttach(
        reviewState: reviewState,
        boardGameFingerprint: boardFp,
      );
      expect(attachMap, isNotEmpty);
      expect(attachMap[0], GameMoveClassification.bestMove);
      expect(attachMap[1], GameMoveClassification.blunder);
      // Mainline order indices (0, 1) — same keys notation tokens use.
      expect(gameReportClassificationByMoveIndex(report).keys, [0, 1]);
    },
  );

  test('notation tree moveIndex keys align with report attach map indices', () {
    final chessGame = ChessGame.fromPgn(
      'index-align',
      '[White "A"]\n[Black "B"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 1-0',
    );
    final tree = NotationTreeBuilder.build(chessGame);
    final boardFp = gameReportFingerprint(chessGame);
    final report = GameAnalysisReport(
      fingerprint: boardFp,
      positions: const [],
      moves: [
        for (var i = 0; i < chessGame.mainline.length; i++)
          GameReportMove(
            ply: i + 1,
            san: chessGame.mainline[i].san,
            uci: chessGame.mainline[i].uci,
            isWhite: chessGame.mainline[i].turn == ChessColor.white,
            classification: i.isEven
                ? GameMoveClassification.bestMove
                : GameMoveClassification.inaccuracy,
            evaluation: const GameReportLine(
              moves: ['a2a3'],
              depth: 8,
              centipawns: 10,
            ),
          ),
      ],
      whiteAccuracy: 80,
      blackAccuracy: 70,
      generatedAt: DateTime.utc(2026, 1, 1),
    );
    final reviewState = MobileGameReviewState(
      fingerprint: boardFp,
      isEligible: true,
      reportState: GameReportState(
        status: GameReportStatus.completed,
        progress: 1,
        report: report,
      ),
    );
    final attachMap = reportClassificationsForNotationAttach(
      reviewState: reviewState,
      boardGameFingerprint: boardFp,
    );
    expect(attachMap.length, chessGame.mainline.length);
    for (var i = 0; i < tree.mainline.length; i++) {
      final node = tree.mainline[i];
      final moveIndex = node.ply - tree.startingPly;
      expect(moveIndex, i, reason: 'token moveIndex must be mainline index');
      expect(attachMap.containsKey(moveIndex), isTrue);
      expect(node.pointer.single, i);
    }
  });

  test('sheet exposes two snap steps above a dismiss floor', () {
    expect(GameReviewSheetExtents.full, lessThan(1.0));
    expect(GameReviewSheetExtents.full, greaterThan(0.5));
    // Step 1 must leave the board and both player rows on screen.
    expect(
      GameReviewSheetExtents.maxPeek,
      lessThan(GameReviewSheetExtents.full),
    );
    expect(
      GameReviewSheetExtents.minPeek,
      lessThan(GameReviewSheetExtents.maxPeek),
    );
    expect(GameReviewSheetExtents.minPeek, greaterThan(0.0));
    expect(
      GameReviewSheetExtents.peekFallback,
      inInclusiveRange(
        GameReviewSheetExtents.minPeek,
        GameReviewSheetExtents.maxPeek,
      ),
    );
    expect(
      GameReviewSheetExtents.dismissFloor,
      lessThan(GameReviewSheetExtents.minPeek),
    );
    expect(GameReviewSheetExtents.anchorGap, greaterThanOrEqualTo(0));
    expect(GameReviewSheetExtents.topRadius, greaterThan(0));
  });

  test('active ply maps board position to report position', () {
    // Start position → report position 0; mainline move n → position n.
    expect(gameReviewActivePly(const AsyncValue.loading()), -1);
    expect(
      gameReviewActivePly(AsyncValue.data(_boardState(currentMoveIndex: -1))),
      0,
    );
    expect(
      gameReviewActivePly(AsyncValue.data(_boardState(currentMoveIndex: 3))),
      4,
    );
    // Inside an analysis variation the report has no position to point at, so
    // the marker must hold rather than jump somewhere misleading.
    expect(
      gameReviewActivePly(
        AsyncValue.data(_boardState(currentMoveIndex: 3, inVariation: true)),
      ),
      -1,
    );
  });
}

ChessBoardStateNew _boardState({
  required int currentMoveIndex,
  bool inVariation = false,
}) {
  return ChessBoardStateNew(
    game: _game(),
    isAnalysisMode: true,
    analysisState: AnalysisBoardState(
      currentMoveIndex: currentMoveIndex,
      branchPointMoveIndex: inVariation ? 0 : null,
      analysisMoves: inVariation
          ? const <Move>[NormalMove(from: Square.e2, to: Square.e4)]
          : const <Move>[],
    ),
  );
}

Future<EnhancedCloudEval> _evaluator(
  String fen, {
  required int depth,
  required int multiPv,
  required String ownerId,
  void Function(int reachedDepth, int knodes)? onProgress,
}) async {
  onProgress?.call(depth, 500);
  final whiteToMove = fen.split(' ')[1] == 'w';
  final top = whiteToMove
      ? (fen.startsWith('rnbqkbnr/pppppppp') ? 'e2e4' : 'g1f3')
      : 'e7e5';
  final second = whiteToMove ? 'd2d4' : 'd7d5';
  final third = whiteToMove ? 'c2c4' : 'c7c5';
  return EnhancedCloudEval(
    fen: fen,
    knodes: 500,
    depth: depth,
    pvs: [
      Pv(moves: top, cp: 180),
      if (multiPv > 1) Pv(moves: second, cp: 20),
      if (multiPv > 2) Pv(moves: third, cp: -40),
    ],
    requestedMultiPv: multiPv,
  );
}

GamesTourModel _game() => GamesTourModel(
  gameId: 'review-game',
  whitePlayer: PlayerCard(
    name: 'Ada Lovelace',
    federation: '',
    title: 'GM',
    rating: 2100,
    countryCode: '',
    team: null,
  ),
  blackPlayer: PlayerCard(
    name: 'Grace Hopper',
    federation: '',
    title: 'IM',
    rating: 2050,
    countryCode: '',
    team: null,
  ),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'round',
  tourId: 'tour',
);
