import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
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
import 'package:chessground/chessground.dart'
    show Arrow, Chessboard, ChessgroundImages;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/chessboard_surfaces_harness.dart';

const _captureKey = ValueKey('toby_compact_capture');
const _capturePath = String.fromEnvironment('TOBY_BOARD_CAPTURE');
const _badgeCapturePath = String.fromEnvironment('TOBY_BADGE_CAPTURE');
const _bothBarsCapturePath = String.fromEnvironment('TOBY_BOTH_BARS_CAPTURE');
const _bothSettingsCapture = String.fromEnvironment('TOBY_BOTH_SETTINGS_CAPTURE');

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

Future<void> _captureBoard(WidgetTester tester, String path) async {
  if (path.isEmpty) return;
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.pump();
  await tester.runAsync(() async {
    final box = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = await box.toImage(pixelRatio: tester.view.devicePixelRatio);
    final encoded = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    await File(path).writeAsBytes(encoded.buffer.asUint8List());
  });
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
  Future<void> tapEngine(WidgetTester tester) async {
    await tester.tap(engineIcon);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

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
  final notation = find.byKey(e2eKey(E2eIds.boardNotationRoot)).first;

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

  testWidgets('Game View Engine Off hides a selected Toby arrow', (tester) async {
    final board = await pumpEngineBoard(tester, const Size(393, 852));
    final game = board.games.first;
    final provider = chessBoardScreenProviderNew(
      ChessBoardProviderParams(game: game, index: 0),
    );
    final selection = (
      fen: board.container.read(provider).requireValue.analysisState.position.fen,
      uci: 'e2e4',
      color: Colors.purple,
    );
    final expected = tobyArrowShape(selection, selection.fen);
    Iterable<Arrow> arrows() => tester
        .widget<Chessboard>(find.byType(Chessboard).first)
        .shapes
        .whereType<Arrow>();
    try {
      expect(expected, isNotNull);
      board.container.read(tobyArrowProvider(game.gameId).notifier).state =
          selection;
      await tester.pump();
      expect(arrows(), contains(expected));
      await tapEngine(tester);
      expect(find.byKey(e2eKey(E2eIds.boardPvList)), findsNothing);
      expect(arrows(), isNot(contains(expected)));
    } finally {
      await board.dispose();
    }
  });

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
        expect(find.text('Watch ad'), findsOneWidget);
        expect(find.text('Upgrade'), findsOneWidget);
        expect(chosen(), EngineSource.stockfish);
        expect(tabPanel, findsNothing);
      }

      try {
        await openEngineSettings(tester);
        expect(stockfish, findsOneWidget);
        await openChoice();
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(chosen(), EngineSource.stockfish);
        expect(reward.attempts, 0);
        await openChoice();
        await tester.tap(find.text('Watch ad'));
        await tester.pumpAndSettle();
        expect(reward.attempts, 1);
        expect(chosen(), EngineSource.stockfish);
        expect(tabPanel, findsNothing);
        // The chooser is still open after an unconfirmed ad.
        expect(find.text('Watch ad'), findsOneWidget);
        reward.confirm = true;
        await tester.tap(find.text('Watch ad'));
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

  testWidgets(
    'a free reader\'s Toby choice keeps engines off until the engine icon unlocks it',
    (tester) async {
      final reward = _BoardReward();
      final board = await pumpEngineBoard(
        tester,
        const Size(393, 852),
        premium: null,
        extraOverrides: [
          rewardedAdsAvailableProvider.overrideWithValue(true),
          subscriptionProvider.overrideWith((ref) => _BoardSubscription(false)),
          rewardedAccessProvider.overrideWith((ref) => reward),
        ],
      );
      final pvList = find.byKey(e2eKey(E2eIds.boardPvList));
      try {
        expect(board.container.read(boardTobyLockedProvider), isTrue);
        expect(pvList, findsNothing);
        expect(panel, findsNothing);

        await tapEngine(tester);
        await tester.pumpAndSettle();
        expect(find.text('Watch ad'), findsOneWidget);
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(pvList, findsNothing);
        expect(reward.attempts, 0);

        reward.confirm = true;
        await tapEngine(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Watch ad'));
        for (var i = 0; i < 9; i++) {
          await tester.pump(const Duration(milliseconds: 170));
        }
        expect(reward.attempts, 1);
        expect(board.container.read(boardTobyLockedProvider), isFalse);
        expect(pvList, findsWidgets);
        expect(find.descendant(of: pvList.first, matching: panel), findsOneWidget);

        reward.expire();
        await tester.pump();
        expect(board.container.read(boardTobyLockedProvider), isTrue);
        expect(pvList, findsNothing);
        expect(
          board.container.read(engineSettingsProviderNew).requireValue.engineSource,
          EngineSource.toby,
          reason: 'expiry keeps the saved choice',
        );
        expect(tester.takeException(), isNull);
      } finally {
        await board.dispose();
      }
    },
  );

  testWidgets('subscribers can select Toby after an older opt-out', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 852),
      source: EngineSource.toby,
      tobyEnabled: false,
      premium: null,
      extraOverrides: [
        rewardedAdsAvailableProvider.overrideWithValue(true),
        subscriptionProvider.overrideWith((ref) => _BoardSubscription(true)),
      ],
    );
    try {
      expect(panel, findsNothing);
      expect(
        board.container
            .read(engineSettingsProviderNew)
            .requireValue
            .tobyEnabled,
        isFalse,
      );
      await openEngineSettings(tester);
      await tester.tap(find.byKey(const ValueKey('engine-source-toby')));
      await closeEngineSettings(tester);
      expect(find.text('Watch ad'), findsNothing);
      expect(find.descendant(of: engineStrip, matching: panel), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('Toby grades outcomes, not rank, using notation badges', (
    tester,
  ) async {
    final graded = TobyReading(
      isFinal: true,
      sideToMove: reading.sideToMove,
      positionWdl: const TobyWdl(white: .50, draw: .20, black: .30),
      candidates: const [
        TobyCandidate(
          uci: 'e2e4',
          san: 'e4',
          probability: .45,
          wdl: TobyWdl(white: .10, draw: .20, black: .70),
        ),
        TobyCandidate(uci: 'd2d4', san: 'd4', probability: .38),
        TobyCandidate(
          uci: 'g1f3',
          san: 'Nf3',
          probability: .01,
          wdl: TobyWdl(white: .50, draw: .20, black: .30),
        ),
      ],
      otherProbability: .16,
      otherMoveCount: 1,
    );
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 852),
      // A broadcast game grades nothing (see the test below).
      gameSource: GameSource.twic,
      extraOverrides: [
        tobyReadingProvider.overrideWith(() => _FixtureReading(graded)),
      ],
    );
    try {
      final blunder = find.byKey(const ValueKey('toby-quality-e2e4'));
      final best = find.byKey(const ValueKey('toby-quality-g1f3'));
      expect(blunder, findsOneWidget);
      expect(best, findsOneWidget);
      expect(
        (tester.widget<SvgPicture>(blunder).bytesLoader as SvgAssetLoader)
            .assetName,
        'assets/svgs/blunder.svg',
      );
      expect(
        (tester.widget<SvgPicture>(best).bytesLoader as SvgAssetLoader)
            .assetName,
        'assets/svgs/best.svg',
      );
      expect(find.byKey(const ValueKey('toby-quality-d2d4')), findsNothing);
      expect(
        tester.getTopLeft(blunder).dy,
        lessThan(tester.getTopLeft(best).dy),
      );
      expect(tester.takeException(), isNull);
      await _captureBoard(tester, _badgeCapturePath);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('Toby grades no candidate on a broadcast game', (tester) async {
    // Toby's own grade of a candidate ("13...Qd7" with an Inaccuracy badge)
    // is not the server's verdict, and on a broadcast game only the server's
    // verdicts show.
    final graded = TobyReading(
      isFinal: true,
      sideToMove: reading.sideToMove,
      positionWdl: const TobyWdl(white: .50, draw: .20, black: .30),
      candidates: const [
        TobyCandidate(
          uci: 'e2e4',
          san: 'e4',
          probability: .45,
          wdl: TobyWdl(white: .10, draw: .20, black: .70),
        ),
        TobyCandidate(
          uci: 'g1f3',
          san: 'Nf3',
          probability: .01,
          wdl: TobyWdl(white: .50, draw: .20, black: .30),
        ),
      ],
      otherProbability: .54,
      otherMoveCount: 1,
    );
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 852),
      extraOverrides: [
        tobyReadingProvider.overrideWith(() => _FixtureReading(graded)),
      ],
    );
    try {
      expect(board.games.first.source, GameSource.supabase);
      expect(find.byType(TobyPredictsLine), findsWidgets);
      expect(find.byKey(const ValueKey('toby-quality-e2e4')), findsNothing);
      expect(find.byKey(const ValueKey('toby-quality-g1f3')), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('board engine icon opens a focused Engine Experience', (
    tester,
  ) async {
    final board = await pumpEngineBoard(tester, const Size(393, 852));
    try {
      await openEngineSettings(tester);
      expect(find.text('Engine Experience'), findsOneWidget);
      expect(find.text('Evaluation Bar'), findsOneWidget);
      expect(find.text('Grid View'), findsNothing);
      expect(find.text('Computer Analysis'), findsNothing);
      expect(find.byKey(const ValueKey('engine-source-toby')), findsOneWidget);
      expect(find.byKey(const ValueKey('board-engine-toby')), findsNothing);
      expect(find.byTooltip('About Toby'), findsNothing);
      expect(find.text('Thinking Time'), findsNothing);
      expect(find.text('Analysis Depth Indicator'), findsNothing);
      expect(find.text('Cards'), findsNothing);
      expect(find.text('List'), findsNothing);
      expect(find.text('Show Engine Lines'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Engine')).dy,
        lessThan(tester.getTopLeft(find.text('Show Engine Lines')).dy),
      );
    } finally {
      await board.dispose();
    }
  });

  testWidgets('Toby replaces the engine strip, not the notation panel', (
    tester,
  ) async {
    final board = await pumpEngineBoard(tester, const Size(393, 852));
    try {
      final state = board.container
          .read(
            chessBoardScreenProviderNew(
              ChessBoardProviderParams(game: board.games.first, index: 0),
            ),
          )
          .value!;
      // The real fixture publishes the percentage-labeled PVs shown in the
      // report; these, not the notation footer, must own the new rendering.
      expect(
        state.principalVariations.map((line) => line.evalLabel),
        containsAll(['45%', '38%', '<1%']),
      );
      expect(panel, findsOneWidget);
      expect(find.text('W / = / B'), findsNothing);
      expect(find.text('Chance'), findsNothing);
      expect(find.text('Stockfish'), findsNothing);
      expect(find.text('Toby'), findsNothing);
      expect(
        find.descendant(
          of: engineStrip,
          matching: find.byTooltip('Engine settings'),
        ),
        findsNothing,
      );
      expect(find.text('Played'), findsNothing);
      final tokens = tester.widget<TobyPredictsLine>(panel).tokens;
      expect(tokens, hasLength(3));
      for (final token in tokens) {
        final move = tester.widget<Text>(find.text(token.move));
        final chance = tester.widget<Text>(find.text(token.chance));
        expect(move.style?.color, chance.style?.color, reason: token.move);
      }
      for (final chance in ['45%', '38%', '<1%']) {
        final row = tester
            .element(find.text(chance))
            .findAncestorWidgetOfExactType<ColoredBox>();
        expect(row?.color, Colors.transparent, reason: '$chance Toby row');
      }
      final positionBar = find.byKey(const ValueKey('toby-position-outcomes'));
      expect(positionBar, findsOneWidget);
      expect(
        tester.widget<TobyOutcomeBar>(positionBar).outcome,
        reading.positionWdl,
      );
      final semantics = tester.ensureSemantics();
      try {
        expect(
          find.bySemanticsLabel(RegExp(r'^Toby position: White wins')),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
      expect(find.descendant(of: engineStrip, matching: panel), findsOneWidget);
      expect(find.descendant(of: notation, matching: panel), findsNothing);
      expect(
        tester.getTopLeft(panel).dy,
        greaterThan(tester.getBottomLeft(find.byType(Chessboard).first).dy),
      );
      expect(
        tester.getBottomLeft(panel).dy,
        lessThanOrEqualTo(tester.getTopLeft(notation).dy),
      );
      expect(
        find.byTooltip(
          'White wins 31% · Draw 46% · Black wins 23%\nWhite expected score 54%',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _captureBoard(tester, _capturePath);
    } finally {
      await board.dispose();
    }
  });

  testWidgets(
    'Engine power hides the Toby-only gauge and preserves position',
    (tester) async {
      final board = await pumpEngineBoard(tester, const Size(393, 852));
      final params = ChessBoardProviderParams(
        game: board.games.first,
        index: 0,
      );
      final provider = chessBoardScreenProviderNew(params);
      final positionBar = find.byKey(const ValueKey('toby-position-outcomes'));
      final stockfishBar = find.byKey(e2eKey(E2eIds.boardEvalBar));
      final stockfish = find.byKey(const ValueKey('engine-source-stockfish'));
      final toby = find.byKey(const ValueKey('engine-source-toby'));
      try {
        final initial = board.container
            .read(provider)
            .value!
            .analysisState
            .position
            .fen;
        expect(positionBar, findsOneWidget);
        expect(stockfishBar, findsNothing);
        await tapEngine(tester);
        expect(positionBar, findsNothing);
        expect(find.byKey(e2eKey(E2eIds.boardPvList)), findsNothing);
        expect(panel, findsNothing);
        await tapEngine(tester);
        expect(positionBar, findsOneWidget);
        expect(engineStrip, findsOneWidget);
        await openEngineSettings(tester);
        await tester.tap(stockfish);
        await closeEngineSettings(tester);
        expect(positionBar, findsNothing);
        expect(stockfishBar, findsOneWidget);
        expect(find.descendant(of: engineStrip, matching: panel), findsNothing);
        expect(board.container.read(provider).value!.tobyPosition, isNull);
        expect(
          board.container.read(provider).value!.analysisState.position.fen,
          initial,
        );
        await openEngineSettings(tester);
        await tester.tap(toby);
        await closeEngineSettings(tester);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        expect(positionBar, findsOneWidget);
        expect(stockfishBar, findsNothing);
        expect(
          find.descendant(of: engineStrip, matching: panel),
          findsOneWidget,
        );
        expect(
          board.container.read(provider).value!.analysisState.position.fen,
          initial,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await board.dispose();
      }
    },
  );

  testWidgets('Toby percentages and bars give tap help without a header', (
    tester,
  ) async {
    final board = await pumpEngineBoard(tester, const Size(360, 655));
    try {
      final stripPanel = find.descendant(of: engineStrip, matching: panel);
      final bar = find
          .descendant(of: stripPanel, matching: find.byType(TobyOutcomeBar))
          .first;
      await tester.tap(find.text('45%'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(
        find.textContaining('How likely the player is to make this move'),
        findsOneWidget,
      );
      await tester.tap(bar);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.textContaining('White expected score'), findsOneWidget);
      Tooltip.dismissAllToolTips();
      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

  for (final (name, paid, otherAccess, legacyIndex, both, sfRows) in [
    ('paid Premium on old defaults', true, false, 2, true, 2),
    ('free on old defaults', false, false, 2, false, 2),
    ('rewarded access alone on old defaults', false, true, 2, false, 2),
    ('paid Premium with a custom Stockfish count', true, false, 3, false, 4),
  ]) {
    testWidgets('Board defaults: $name', (tester) async {
      final board = await pumpEngineBoard(
        tester,
        const Size(411, 914),
        premium: paid || otherAccess,
        source: EngineSource.stockfish,
        lineIndex: legacyIndex,
        extraOverrides: [
          subscriptionProvider.overrideWith((ref) => _BoardSubscription(paid)),
        ],
      );
      try {
        final toby = find.byKey(const ValueKey('board-stacked-toby-lines'));
        final tobyBar = find.byKey(const ValueKey('board-toby-secondary-gauge'));
        expect(tobyBar, both ? findsOneWidget : findsNothing);
        expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsOneWidget);
        if (both) {
          expect(tester.widget<TobyPredictsLine>(toby).tokens, hasLength(3));
        } else {
          expect(toby, findsNothing);
        }
        await openEngineSettings(tester);
        final sfCount = find.descendant(
          of: both ? find.byKey(const ValueKey('both-sf-lines')) : find.ancestor(
            of: find.text('Number of Lines'),
            matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SettingsControl'),
          ),
          matching: find.byType(Slider),
        );
        expect(tester.widget<Slider>(sfCount).value, both ? sfRows : sfRows - 1);
        await closeEngineSettings(tester);
      } finally {
        await board.dispose();
      }
    });
  }

  testWidgets('changing a bar keeps the rest of the Premium default setup', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(411, 914),
      source: EngineSource.stockfish,
      extraOverrides: [
        subscriptionProvider.overrideWith((ref) => _BoardSubscription(true)),
      ],
    );
    try {
      await openEngineSettings(tester);
      await tester.tap(find.byKey(const ValueKey('evaluation-bar-board-switch')));
      await closeEngineSettings(tester);
      expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsNothing);
      expect(find.byKey(const ValueKey('board-toby-secondary-gauge')), findsOneWidget);
      final settings = board.container.read(boardEngineSettingsProvider).requireValue;
      expect(settings.boardEngineSetupCustomized, isTrue);
      expect(settings.wantsBothEngines, isTrue);
      expect(settings.multiPvForStockfish(), 2);
      expect(settings.tobyLineCount, 3);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('Both puts Stockfish above Toby and keeps one board gauge', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 1100),
      both: true,
    );
    try {
      final stack = find.byKey(const ValueKey('board-engine-stack'));
      expect(stack, findsOneWidget);
      expect(
        find.descendant(of: stack, matching: find.text('Stockfish')),
        findsNothing,
      );
      expect(
        find.descendant(of: stack, matching: find.text('Toby')),
        findsNothing,
      );
      final stockfish = find.byKey(
        const ValueKey('board-stacked-stockfish-lines'),
      );
      final toby = find.byKey(const ValueKey('board-stacked-toby-lines'));
      expect(
        tester.getBottomLeft(stockfish).dy,
        lessThanOrEqualTo(tester.getTopLeft(toby).dy),
      );
      expect(
        find.byKey(const ValueKey('board-stacked-toby-lines')),
        findsOneWidget,
      );
      expect(find.text('45%'), findsOneWidget);
      final stockfishBadge = find.descendant(
        of: stockfish,
        matching: find.byWidgetPredicate(
          (widget) => widget is Container && widget.child is Text,
        ),
      ).first;
      final firstPrediction = tester.widget<TobyPredictsLine>(toby).tokens.first;
      final tobyMove = find.descendant(
        of: toby,
        matching: find.text(firstPrediction.move),
      );
      expect(
        tester.getTopLeft(tobyMove).dx,
        closeTo(tester.getTopLeft(stockfishBadge).dx, 0.01),
      );
      expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsOneWidget);
      expect(
        find.byKey(const ValueKey('toby-position-outcomes')),
        findsNothing,
      );
      expect(
        tester.getTopLeft(notation).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(stack).dy),
      );
      await tester.tap(engineIcon);
      await tester.pump(const Duration(milliseconds: 300));
      expect(stack, findsNothing);
      expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsNothing);
      await tester.tap(engineIcon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(stack, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

  // Both used to count only on broadcast rows. A game opened from a player
  // profile (TWIC rows), Likes, the Library, search or a collection ran one
  // engine: Toby alone when Toby was chosen before Both.
  for (final source in const [
    GameSource.twic,
    GameSource.savedAnalysis,
    GameSource.gamebase,
  ]) {
    testWidgets('Both runs Stockfish and Toby on a ${source.name} game', (
      tester,
    ) async {
      final board = await pumpEngineBoard(
        tester,
        const Size(393, 1100),
        both: true,
        gameSource: source,
      );
      try {
        final params = ChessBoardProviderParams(
          game: board.games.first,
          index: 0,
        );
        expect(board.games.first.source, source);
        expect(
          board.container
              .read(chessBoardScreenProviderNew(params).notifier)
              .usesTobyOnBoard,
          isFalse,
        );
        expect(
          find.byKey(const ValueKey('board-engine-stack')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('board-stacked-stockfish-lines')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('board-stacked-toby-lines')),
          findsOneWidget,
        );
        expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await board.dispose();
      }
    });
  }

  testWidgets(
    'Engine power restores the enabled lines and rails independently',
    (tester) async {
      final board = await pumpEngineBoard(
        tester,
        const Size(411, 914),
        both: true,
      );
      final left = find.byKey(e2eKey(E2eIds.boardEvalBar));
      final right = find.byKey(const ValueKey('board-toby-secondary-gauge'));
      final toggle = find.byKey(
        const ValueKey('evaluation-bar-toby-both-switch'),
      );
      try {
        expect(right, findsNothing);
        await openEngineSettings(tester);
        expect(toggle, findsOneWidget);
        expect(tester.widget<Switch>(toggle).value, isFalse);
        await tester.tap(toggle);
        await closeEngineSettings(tester);
        final chessboard = tester.getRect(find.byType(Chessboard).first);
        expect(tester.getRect(left).right, lessThanOrEqualTo(chessboard.left));
        expect(
          tester.getRect(right).left,
          greaterThanOrEqualTo(chessboard.right),
        );
        final bar = find.descendant(
          of: right,
          matching: find.byType(TobyOutcomeBar),
        );
        expect(
          tester.widget<TobyOutcomeBar>(bar).outcome,
          same(reading.positionWdl),
        );
        final draw = reading.positionWdl!.percentages.draw;
        expect(
          find.descendant(of: bar, matching: find.text('$draw')),
          findsOneWidget,
        );
        await _captureBoard(tester, _bothBarsCapturePath);
        final stack = find.byKey(const ValueKey('board-engine-stack'));
        final boardBarSwitch = find.byKey(
          const ValueKey('evaluation-bar-board-switch'),
        );
        void expectVisible({required bool lines, required bool bars}) {
          expect(stack, lines ? findsOneWidget : findsNothing);
          expect(left, bars ? findsOneWidget : findsNothing);
          expect(right, bars ? findsOneWidget : findsNothing);
        }

        Future<void> powerCycle({required bool lines, required bool bars}) async {
          expectVisible(lines: lines, bars: bars);
          await tapEngine(tester);
          expectVisible(lines: false, bars: false);
          await tapEngine(tester);
          expectVisible(lines: lines, bars: bars);
        }

        await powerCycle(lines: true, bars: true);
        await openEngineSettings(tester);
        void count(String key, int value) => tester.widget<Slider>(
          find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Slider)),
        ).onChanged!(value.toDouble());
        count('both-sf-lines', 0);
        await tester.pump();
        count('toby-line-count', 0);
        await closeEngineSettings(tester);
        await powerCycle(lines: false, bars: true);

        await board.container
            .read(boardEngineLinesVisibleProvider.notifier)
            .setVisible(true);
        await tester.pump();
        await openEngineSettings(tester);
        await tester.tap(boardBarSwitch);
        await tester.pumpAndSettle();
        await _captureBoard(tester, _bothSettingsCapture);
        await closeEngineSettings(tester);
        expect(left, findsNothing);
        expect(right, findsOneWidget);
        expect(find.byKey(e2eKey(E2eIds.boardPvList)), findsOneWidget);
        expect(find.byKey(const ValueKey('board-stacked-toby-lines')), findsNothing);
        expect(tester.getSize(right).width, greaterThan(0));
        expect(tester.getRect(right).left,
          greaterThanOrEqualTo(tester.getRect(find.byType(Chessboard).first).right));
        await tapEngine(tester);
        expect(right, findsNothing);
        await tapEngine(tester);
        expect(left, findsNothing);
        expect(right, findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await board.dispose();
      }
    },
  );

  testWidgets('Both changes Toby rows and automatic arrows independently', (tester) async {
    final board = await pumpEngineBoard(tester, const Size(411, 914), both: true);
    final toby = find.byKey(const ValueKey('board-stacked-toby-lines'));
    final primary = find.byKey(const ValueKey('board-stacked-stockfish-lines'));
    Finder slider(String key) => find.descendant(
      of: find.byKey(ValueKey(key)), matching: find.byType(Slider));
    Iterable<Arrow> arrows() => tester.widget<Chessboard>(find.byType(Chessboard).first)
      .shapes.whereType<Arrow>();
    try {
      final previous = arrows().toSet();
      await openEngineSettings(tester);
      tester.widget<Slider>(slider('both-sf-lines')).onChanged!(5);
      await tester.pump();
      expect(tester.widget<Slider>(slider('toby-line-count')).value, 3);
      tester.widget<Slider>(slider('toby-line-count')).onChanged!(1);
      await tester.pump();
      expect(tester.widget<Slider>(slider('both-sf-lines')).value, 5);
      final tobyArrows = find.byKey(const ValueKey('both-arrows-toby'));
      await tester.ensureVisible(tobyArrows);
      await tester.tap(tobyArrows);
      await closeEngineSettings(tester);
      expect(tester.widget<TobyPredictsLine>(toby).tokens, hasLength(1));
      expect(primary, findsOneWidget);
      expect(arrows().toSet(), isNot(equals(previous)));
      expect(arrows(), hasLength(3));
      final enabledArrows = arrows().toSet();
      await tapEngine(tester);
      expect(arrows(), isEmpty);
      await tapEngine(tester);
      expect(arrows().toSet(), enabledArrows);
      await openEngineSettings(tester);
      final off = find.byKey(const ValueKey('both-arrows-off'));
      await tester.ensureVisible(off);
      await tester.tap(off);
      await closeEngineSettings(tester);
      expect(arrows(), isEmpty);
      expect(toby, findsOneWidget);
      expect(primary, findsOneWidget);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('Both stays enabled and scrolls five lines on a short phone', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(411, 914),
      lineIndex: 4,
    );
    try {
      final boardBefore = tester.getRect(find.byType(Chessboard).first);
      await openEngineSettings(tester);
      await tester.tap(find.byKey(const ValueKey('engine-source-both')));
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      await closeEngineSettings(tester);
      final stack = find.byKey(const ValueKey('board-engine-stack'));
      expect(stack, findsOneWidget);
      expect(tester.getRect(find.byType(Chessboard).first), boardBefore);
      final scroll = find.byKey(const ValueKey('board-engine-scroll'));
      expect(scroll, findsOneWidget);
      final page = tester.state<ScrollableState>(scroll).position;
      expect(page.maxScrollExtent, greaterThan(0));
      expect(
        tester
            .widget<TobyPredictsLine>(
              find.byKey(const ValueKey('board-stacked-toby-lines')),
            )
            .engineRowCount,
        5,
      );
      final stockfish = find.byKey(
        const ValueKey('board-stacked-stockfish-lines'),
      );
      final toby = find.byKey(const ValueKey('board-stacked-toby-lines'));
      expect(
        tester.getBottomLeft(stockfish).dy,
        lessThanOrEqualTo(tester.getTopLeft(toby).dy),
      );
      // The five lines are taller than their room: a short drag scrolls
      // them inside it, and the notation stays where it is.
      final notationTop = tester.getTopLeft(notation).dy;
      // The first 20 px only cross the touch slop.
      final short = await tester.startGesture(tester.getCenter(stockfish));
      await short.moveBy(const Offset(0, -20));
      await short.moveBy(const Offset(0, -40));
      await short.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(page.pixels, closeTo(40, 2));
      expect(tester.getTopLeft(notation).dy, notationTop);
      // Further on, the lines leave and the notation takes their room.
      await tester.drag(toby, const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 500));
      expect(page.pixels, page.maxScrollExtent);
      expect(find.text('45%').hitTestable(), findsNothing);
      expect(tester.getTopLeft(notation).dy, lessThan(notationTop - 100));
      expect(tester.getRect(find.byType(Chessboard).first), boardBefore);
      expect(tester.getSize(notation).height, greaterThan(48));
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('a drag on the Toby rows scrolls the page, a tap still plays', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(430, 932),
      both: true,
    );
    try {
      final toby = find.byKey(const ValueKey('board-stacked-toby-lines'));
      expect(toby, findsOneWidget);
      final page = tester
          .state<ScrollableState>(
            find.byKey(const ValueKey('board-engine-scroll')),
          )
          .position;
      expect(page.pixels, 0);
      final boardRect = tester.getRect(find.byType(Chessboard).first);
      final notationTop = tester.getTopLeft(notation).dy;
      final tobyTop = tester.getTopLeft(toby).dy;

      // Every row of the Toby strip takes the drag for the page.
      final rows = tester.widget<TobyPredictsLine>(toby).tokens;
      expect(rows, isNotEmpty);
      final firstRow = find.descendant(
        of: toby,
        matching: find.text(rows.first.move),
      );
      final gesture = await tester.startGesture(tester.getCenter(firstRow));
      // The first 20 px only cross the touch slop.
      await gesture.moveBy(const Offset(0, -20));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(page.pixels, closeTo(60, 2));
      expect(tester.getTopLeft(toby).dy, closeTo(tobyTop - 60, 2));
      expect(tester.getTopLeft(notation).dy, closeTo(notationTop - 60, 2));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Chessboard).first), boardRect);

      // Pulled back down, the lines return.
      await tester.drag(notation, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(page.pixels, 0);
      expect(tester.getTopLeft(toby).dy, tobyTop);

      // A tap on a row still plays its move.
      final provider = chessBoardScreenProviderNew(
        ChessBoardProviderParams(game: board.games.first, index: 0),
      );
      String fen() => board.container
          .read(provider)
          .requireValue
          .analysisState
          .position
          .fen;
      final before = fen();
      await tester.tap(firstRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fen(), isNot(before));
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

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
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Watch ad'), findsOneWidget);
      expect(
        board.container
            .read(engineSettingsProviderNew)
            .requireValue
            .showBothEngines,
        isFalse,
      );
      reward.confirm = true;
      await tester.tap(find.text('Watch ad'));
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

  testWidgets('the engine strip fills short phones without a duplicate Toby', (
    tester,
  ) async {
    final board = await pumpEngineBoard(tester, const Size(360, 655));
    try {
      expect(panel, findsOneWidget);
      expect(find.descendant(of: engineStrip, matching: panel), findsOneWidget);
      expect(tester.getSize(notation).height, greaterThan(48));
      expect(tester.takeException(), isNull);
    } finally {
      await board.dispose();
    }
  });

  testWidgets('Stockfish-only mode does not request a second Toby panel', (
    tester,
  ) async {
    final board = await pumpEngineBoard(
      tester,
      const Size(393, 852),
      source: EngineSource.stockfish,
    );
    try {
      expect(panel, findsNothing);
      expect(find.byKey(e2eKey(E2eIds.boardEvalBar)), findsOneWidget);
    } finally {
      await board.dispose();
    }
  });
}
