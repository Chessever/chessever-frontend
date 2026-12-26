import 'dart:convert';
import 'dart:io';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/widgets/toby_live_prediction.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:chessground/chessground.dart' show ChessgroundImages;
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/chessboard_surfaces_harness.dart';

const _captureKey = ValueKey('toby_compact_capture');
const _capturePath = String.fromEnvironment('TOBY_BOARD_CAPTURE');
const _badgeCapturePath = String.fromEnvironment('TOBY_BADGE_CAPTURE');
const _bothBarsCapturePath = String.fromEnvironment('TOBY_BOTH_BARS_CAPTURE');
const _bothSettingsCapture = String.fromEnvironment(
  'TOBY_BOTH_SETTINGS_CAPTURE',
);

class _FixtureReading extends TobyReadingNotifier {
  _FixtureReading(this.reading);

  final TobyReading reading;

  @override
  TobyReadingState build(TobyQuery arg) => TobyReadingState.ready(reading);
}

class _BoardSubscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _BoardSubscription(bool paid)
    : super(SubscriptionState(isSubscribed: paid, isLoading: false));

  @override
  Future<void> loadProducts({bool force = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const watchAd = 'Watch an ad for 10 free minutes';

class _BoardReward extends RewardedAccessNotifier {
  int attempts = 0;
  bool confirm = false;

  @override
  Future<bool> unlock(BuildContext context) async {
    attempts++;
    if (confirm) {
      state = const RewardedAccessState(remaining: Duration(minutes: 10));
    }
    return confirm;
  }

  void expire() => state = const RewardedAccessState(expiry: 1);
}

void main() {
  late TobyReading reading;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'swipable_walkthrough_dont_show': true,
      'explorer_panel_walkthrough_dont_show': true,
      'like_walkthrough_dont_show': true,
      'board_pinch_coachmark_dont_show': true,
    });
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
    GameAnalysisReportStore.debugSetInstance(GameAnalysisReportStore.memory());
    final fixture =
        jsonDecode(File('test/fixtures/toby/final-200.json').readAsStringSync())
            as Map<String, dynamic>;
    reading = TobyReading.fromJson(fixture['body'])!;

    if (_capturePath.isNotEmpty ||
        _badgeCapturePath.isNotEmpty ||
        _bothBarsCapturePath.isNotEmpty ||
        _bothSettingsCapture.isNotEmpty) {
      Future<void> family(String name, Iterable<String> paths) async {
        final loader = FontLoader(name);
        for (final path in paths) {
          loader.addFont(
            Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
          );
        }
        await loader.load();
      }

      final inter = [
        for (final weight in ['Regular', 'Medium', 'Bold'])
          'assets/fonts/Inter-$weight.otf',
      ];
      for (final name in ['InterDisplay', 'Inter', 'Roboto']) {
        await family(name, inter);
      }
      final flutterRoot =
          Platform.environment['FLUTTER_ROOT'] ??
          File(Platform.resolvedExecutable).parent.parent.parent.parent.path;
      final icons =
          '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
      if (File(icons).existsSync()) await family('MaterialIcons', [icons]);
      await ChessgroundImages.instance.loadAll(
        const BoardSettingsNew().pieceAssets,
        devicePixelRatio: 3,
      );
    }
  });

  tearDownAll(GameAnalysisReportStore.debugResetInstance);

  final engineIcon = find.byKey(e2eKey(E2eIds.boardEngineToggle)).first;

  Future<void> openEngineSettings(WidgetTester tester) async {
    await tester.longPress(engineIcon);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
  }

  Future<void> closeEngineSettings(WidgetTester tester) async {
    Navigator.of(tester.element(find.text('Engine Experience'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
  }

  final panel = find.byType(TobyPredictsLine);
  final engineStrip = find.byKey(e2eKey(E2eIds.boardPvList)).first;

  Future<SurfacesBoard> pumpEngineBoard(
    WidgetTester tester,
    Size size, {
    bool? premium = true,
    bool tobyEnabled = true,
    bool both = false,
    int lineIndex = 2,
    EngineSource source = EngineSource.toby,
    GameSource gameSource = GameSource.supabase,
    List<Override> extraOverrides = const [],
  }) => pumpSurfacesBoard(
    tester,
    gameSource: gameSource,
    size: size,
    safeArea: const EdgeInsets.only(top: 30, bottom: 18),
    wrap: (app) => RepaintBoundary(key: _captureKey, child: app),
    engineSettings: EngineSettings(
      engineSource: source,
      tobyEnabled: tobyEnabled,
      showBothEngines: both,
      principalVariationIndex: lineIndex,
      showEngineGaugeOnBoard: true,
    ),
    extraOverrides: [
      if (premium != null)
        tobyReaderHasPremiumProvider.overrideWithValue(premium),
      tobyReadingProvider.overrideWith(() => _FixtureReading(reading)),
      ...extraOverrides,
    ],
  );

  testWidgets('saved Toby preference cannot show predictions without Premium', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 852),
      premium: false,
    );
    try {
      expect(find.byKey(const ValueKey('engine-source-toby')), findsNothing);
      expect(panel, findsNothing);
      expect(
        find.byKey(const ValueKey('toby-position-outcomes')),
        findsNothing,
      );
      final state = board.container
          .read(
            chessBoardScreenProviderNew(
              ChessBoardProviderParams(game: board.games.first, index: 0),
            ),
          )
          .value!;
      expect(state.tobyPosition, isNull);
      expect(
        state.principalVariations.every((line) => line.evalLabel == null),
        isTrue,
      );
    } finally {
      await board.dispose();
    }
  });

  testWidgets(
    'Toby keeps Stockfish until a reward is confirmed and locks again at expiry',
    (tester) async {
      final reward = _BoardReward();
      final board = await pumpEngineBoard(
        tester,
        const Size(393, 852),
        source: EngineSource.stockfish,
        premium: null,
        extraOverrides: [
          rewardedAdsAvailableProvider.overrideWithValue(true),
          subscriptionProvider.overrideWith((ref) => _BoardSubscription(false)),
          rewardedAccessProvider.overrideWith((ref) => reward),
        ],
      );
      final toby = find.byKey(const ValueKey('engine-source-toby'));
      final stockfish = find.byKey(const ValueKey('engine-source-stockfish'));
      final tabPanel = find.descendant(of: engineStrip, matching: panel);
      EngineSource? chosen() => board.container
          .read(engineSettingsProviderNew)
          .valueOrNull
          ?.engineSource;
      final boardProvider = chessBoardScreenProviderNew(
        ChessBoardProviderParams(game: board.games.first, index: 0),
      );
      final initial = board.container
          .read(boardProvider)
          .value!
          .analysisState
          .position
          .fen;
      Future<void> openChoice() async {
        await tester.tap(toby);
        await tester.pumpAndSettle();
        expect(find.text(watchAd), findsOneWidget);
        expect(find.byType(PremiumPaywallView), findsOneWidget);
        expect(chosen(), EngineSource.stockfish);
        expect(tabPanel, findsNothing);
      }

      try {
        await openEngineSettings(tester);
        expect(stockfish, findsOneWidget);
        await openChoice();
        await tester.tap(
          find.descendant(
            of: find.byType(PremiumPaywallView),
            matching: find.byIcon(Icons.close),
          ),
        );
        await tester.pumpAndSettle();
        expect(chosen(), EngineSource.stockfish);
        expect(reward.attempts, 0);
        await openChoice();
        await tester.tap(find.text(watchAd));
        await tester.pumpAndSettle();
        expect(reward.attempts, 1);
        expect(chosen(), EngineSource.stockfish);
        expect(tabPanel, findsNothing);
        // The paywall is still open after an unconfirmed ad.
        expect(find.text(watchAd), findsOneWidget);
        reward.confirm = true;
        await tester.tap(find.text(watchAd));
        for (var i = 0; i < 9; i++) {
          await tester.pump(const Duration(milliseconds: 170));
        }
        expect(reward.attempts, 2);
        expect(chosen(), EngineSource.toby);
        await closeEngineSettings(tester);
        expect(tabPanel, findsOneWidget);
        expect(find.text('45%'), findsOneWidget);
        reward.expire();
        await tester.pump();
        // Expired, the saved Toby choice locks the engines off again.
        expect(find.byKey(e2eKey(E2eIds.boardPvList)), findsNothing);
        expect(panel, findsNothing);
        expect(
          find.byKey(const ValueKey('toby-position-outcomes')),
          findsNothing,
        );
        expect(board.container.read(boardProvider).value!.tobyPosition, isNull);
        expect(
          board.container.read(boardProvider).value!.analysisState.position.fen,
          initial,
        );
        expect(
          chosen(),
          EngineSource.toby,
          reason: 'expiry does not overwrite the preference',
        );
        expect(tester.takeException(), isNull);
      } finally {
        await board.dispose();
      }
    },
  );

  // Both used to count only on broadcast rows. A game opened from a player
  // profile (TWIC rows), Likes, the Library, search or a collection ran one
  // engine: Toby alone when Toby was chosen before Both.

  testWidgets('Both is Premium and turns the engines off on reward expiry', (
    tester,
  ) async {
    final reward = _BoardReward();
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 1100),
      source: EngineSource.stockfish,
      premium: null,
      extraOverrides: [
        rewardedAdsAvailableProvider.overrideWithValue(true),
        subscriptionProvider.overrideWith((ref) => _BoardSubscription(false)),
        rewardedAccessProvider.overrideWith((ref) => reward),
      ],
    );
    try {
      final stack = find.byKey(const ValueKey('board-engine-stack'));
      await openEngineSettings(tester);
      await tester.tap(find.byKey(const ValueKey('engine-source-both')));
      await tester.pump();
      // The paywall slides up.
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 170));
      }
      expect(find.text(watchAd), findsOneWidget);
      expect(
        board.container
            .read(engineSettingsProviderNew)
            .requireValue
            .showBothEngines,
        isFalse,
      );
      reward.confirm = true;
      await tester.tap(find.text(watchAd));
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 170));
      }
      await closeEngineSettings(tester);
      expect(stack, findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
      final rightBar = find.byKey(const ValueKey('board-toby-secondary-gauge'));
      await openEngineSettings(tester);
      await tester.tap(
        find.byKey(const ValueKey('evaluation-bar-toby-both-switch')),
      );
      await closeEngineSettings(tester);
      expect(rightBar, findsOneWidget);
      reward.expire();
      await tester.pump();
      expect(stack, findsNothing);
      expect(rightBar, findsNothing);
      expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsNothing);
      expect(
        board.container
            .read(engineSettingsProviderNew)
            .requireValue
            .showBothEngines,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });
}
