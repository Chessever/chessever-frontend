import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/screens/standings/widget/scoreboard_card_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/figma_player_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pro Biz Cup (tour `y4zMp0Kj`): each side is a pro and a business partner.
/// A pair side lists both members; a 1v1 side renders exactly as before.
const _tourId = 'y4zMp0Kj';
const _side = 'GM Nihal Sarin & Etan IIfeld';
const _opponent = 'GM Luke McShane & Yuri Bedny';

ConsultationPairs _fixture() => ConsultationPairs.parse(
  jsonDecode(
    File('test/fixtures/consultation_pairs_y4zMp0Kj.json').readAsStringSync(),
  ),
);

PlayerCard _feedSide(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 0,
  countryCode: '',
  team: null,
);

PlayerCard _soloPlayer() => PlayerCard(
  name: 'Carlsen, Magnus',
  federation: 'NOR',
  title: 'GM',
  rating: 2830,
  countryCode: 'NOR',
  team: null,
);

Rect _flagRect(WidgetTester tester, String federation) => tester.getRect(
  find.byWidgetPredicate(
    (widget) => widget is FederationFlag && widget.federation == federation,
  ),
);

/// Whether [paragraph] is narrower than its text: cut by its overflow.
bool _cut(RenderParagraph paragraph) =>
    paragraph.size.width + 0.01 <
    paragraph.getMaxIntrinsicWidth(double.infinity);

/// The paragraph that paints [text] (a member's own Text).
RenderParagraph _paragraph(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(
      find.textContaining(text, findRichText: true).first,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('InterDisplay');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/Inter-$weight.otf'));
    }
    await font.load();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.app_links/events'),
          (_) async => null,
        );
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture-publishable-key',
    );
  });
  tearDown(ConsultationPairRegistry.instance.clear);

  Future<ProviderContainer> pumpRow(
    WidgetTester tester, {
    required PlayerCard white,
    PlayerView playerView = PlayerView.gridView,
    double width = 220,
    ChessboardView? scoreCardViewSource,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final game = GamesTourModel(
      gameId: 'probiz-1',
      source: GameSource.supabase,
      whitePlayer: white,
      blackPlayer: _feedSide(_opponent),
      whiteTimeDisplay: '--:--',
      blackTimeDisplay: '--:--',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.ongoing,
      roundId: 'r1',
      tourId: _tourId,
      fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    );
    final container = ProviderContainer(
      overrides: [
        premiumAccessProvider.overrideWithValue(true),
        engineSettingsProviderNew.overrideWith(
          () => _TestEngineSettingsNotifier(
            const EngineSettings(showEngineAnalysis: false),
          ),
        ),
        eventNoSpoilersProvider.overrideWith(
          (ref, tourId) => _TestEventNoSpoilersController(
            ref: ref,
            tourId: tourId,
            loadedState: const EventNoSpoilersState(
              enabled: false,
              isLoading: false,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          routes: {
            '/scorecard_screen': (_) =>
                const Scaffold(body: Text('Scorecard destination')),
          },
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    height: 40,
                    child: PlayerFirstRowDetailWidget(
                      playerView: playerView,
                      isWhitePlayer: true,
                      gamesTourModel: game,
                      showClock: false,
                      scoreCardViewSource: scoreCardViewSource,
                      scoreCardGamesContext: scoreCardViewSource == null
                          ? const []
                          : [game],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return container;
  }

  group('PlayerFirstRowDetailWidget', () {
    testWidgets('a pair side on a card lists both members, flags centred', (
      tester,
    ) async {
      ConsultationPairRegistry.instance.record(_tourId, _fixture());
      await pumpRow(tester, white: _feedSide(_side));

      expect(find.byType(ConsultationPairLine), findsOneWidget);
      expect(find.textContaining('Sarin', findRichText: true), findsWidgets);
      expect(find.textContaining('Ilfeld', findRichText: true), findsWidgets);
      // The raw feed string, typo and all, never reaches the screen.
      expect(find.textContaining('IIfeld', findRichText: true), findsNothing);
      expect(find.bySemanticsLabel('GM Nihal Sarin & Etan Ilfeld'), findsOne);

      // Each member's own flag: the first in the row's flag slot, the
      // partner's beside their name, both on one centre line.
      final first = _flagRect(tester, 'IND');
      final second = _flagRect(tester, 'ISR');
      expect(second.left, greaterThan(first.right));
      expect((first.center.dy - second.center.dy).abs(), lessThan(0.5));
      expect(first.width, closeTo(second.width, 0.01));
      expect(first.height, closeTo(second.height, 0.01));

      // The flags share the name's centre line too.
      final name = tester.getRect(
        find.textContaining('Sarin', findRichText: true).first,
      );
      expect((name.center.dy - first.center.dy).abs(), lessThan(1.0));

      // On a card the first member is whole.
      expect(_cut(_paragraph(tester, 'Sarin')), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow card fades the partner, never the pro', (
      tester,
    ) async {
      ConsultationPairRegistry.instance.record(_tourId, _fixture());
      await pumpRow(tester, white: _feedSide(_side), width: 160);
      expect(_cut(_paragraph(tester, 'Sarin')), isFalse);
      expect(_cut(_paragraph(tester, 'Ilfeld')), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the focused board uses full names when they fit', (
      tester,
    ) async {
      await pumpRow(
        tester,
        white: _feedSide(_side).copyWith(pair: _fixture().lookup(_side)),
        playerView: PlayerView.boardView,
        width: 400,
      );
      expect(
        find.textContaining('Nihal Sarin', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Etan Ilfeld', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow focused board falls back to short names', (
      tester,
    ) async {
      await pumpRow(
        tester,
        white: _feedSide(_side).copyWith(pair: _fixture().lookup(_side)),
        playerView: PlayerView.boardView,
        width: 200,
      );
      expect(
        find.textContaining('Nihal Sarin', findRichText: true),
        findsNothing,
      );
      expect(find.textContaining('Sarin', findRichText: true), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap opens the pair scorecard under the raw side name', (
      tester,
    ) async {
      ConsultationPairRegistry.instance.record(_tourId, _fixture());
      final container = await pumpRow(
        tester,
        white: _feedSide(_side),
        width: 320,
        scoreCardViewSource: ChessboardView.favorites,
      );
      await tester.tap(find.textContaining('Sarin', findRichText: true).first);
      await tester.pumpAndSettle();
      expect(find.text('Scorecard destination'), findsOneWidget);
      final selected = container.read(selectedPlayerProvider)!;
      expect(selected.name, _side);
      expect(selected.fideId, isNull);
    });

    testWidgets('a 1v1 side renders the same with or without a pairs map', (
      tester,
    ) async {
      String label() => tester
          .widgetList<RichText>(
            find.descendant(
              of: find.byType(PlayerFirstRowDetailWidget),
              matching: find.byType(RichText),
            ),
          )
          .map((text) => text.text.toPlainText())
          .join('|');

      await pumpRow(tester, white: _soloPlayer());
      final before = label();
      final beforeFlag = _flagRect(tester, 'NOR');
      expect(before, contains('Carlsen'));
      expect(find.byType(ConsultationPairLine), findsNothing);

      ConsultationPairRegistry.instance.record(_tourId, _fixture());
      await pumpRow(tester, white: _soloPlayer());
      expect(label(), before);
      expect(_flagRect(tester, 'NOR'), beforeFlag);
      expect(find.byType(ConsultationPairLine), findsNothing);
      expect(find.byType(FederationFlag), findsOneWidget);
    });

    testWidgets('a pairs map for another tour leaves the side alone', (
      tester,
    ) async {
      ConsultationPairRegistry.instance.record('another-tour', _fixture());
      await pumpRow(tester, white: _feedSide(_side));
      expect(find.byType(ConsultationPairLine), findsNothing);
      expect(find.textContaining('IIfeld', findRichText: true), findsWidgets);
    });
  });

  group('GameCard (games list row)', () {
    Future<void> pumpListCard(
      WidgetTester tester, {
      required PlayerCard white,
      required PlayerCard black,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            engineSettingsProviderNew.overrideWith(
              () => _TestEngineSettingsNotifier(const EngineSettings()),
            ),
            eventNoSpoilersProvider.overrideWith(
              (ref, tourId) => _TestEventNoSpoilersController(
                ref: ref,
                tourId: tourId,
                loadedState: const EventNoSpoilersState(
                  enabled: false,
                  isLoading: false,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 360,
                      child: GameCard(
                        matchComparison: MatchWithComparison(
                          game: GamesTourModel(
                            gameId: 'probiz-list',
                            whitePlayer: white,
                            blackPlayer: black,
                            whiteTimeDisplay: '--:--',
                            blackTimeDisplay: '--:--',
                            whiteClockCentiseconds: 0,
                            blackClockCentiseconds: 0,
                            gameStatus: GameStatus.draw,
                            roundId: 'r1',
                            tourId: _tourId,
                            lastMove: 'e2e4',
                          ),
                          comparison: MatchComparison.sameOrder,
                        ),
                        onPinToggle: (_) {},
                        pinnedIds: const [],
                        onTap: () {},
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('each member gets a line with their own flag and title', (
      tester,
    ) async {
      ConsultationPairRegistry.instance.record(_tourId, _fixture());
      await pumpListCard(
        tester,
        white: _feedSide(_side),
        black: _feedSide(_opponent),
      );
      expect(find.byType(ConsultationPairLine), findsNWidgets(4));
      final sarin = tester.getRect(
        find.textContaining('Sarin', findRichText: true),
      );
      final ilfeld = tester.getRect(
        find.textContaining('Ilfeld', findRichText: true),
      );
      // Two lines, one member each, the second under the first.
      expect(ilfeld.top, greaterThanOrEqualTo(sarin.bottom - 0.5));
      final ind = _flagRect(tester, 'IND');
      final isr = _flagRect(tester, 'ISR');
      expect(ind.left, isr.left);
      expect((ind.center.dy - sarin.center.dy).abs(), lessThan(1.0));
      expect((isr.center.dy - ilfeld.center.dy).abs(), lessThan(1.0));
      expect(
        find.bySemanticsLabel(RegExp('GM Nihal Sarin & Etan Ilfeld')),
        findsOne,
      );
      expect(find.textContaining('IIfeld', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a 1v1 game card is unchanged', (tester) async {
      ConsultationPairRegistry.instance.record(_tourId, _fixture());
      await pumpListCard(
        tester,
        white: _soloPlayer(),
        black: _soloPlayer().copyWith(name: 'Caruana, Fabiano'),
      );
      expect(find.byType(ConsultationPairLine), findsNothing);
      expect(find.text('Carlsen, Magnus'), findsOneWidget);
      expect(find.text('GM 2830'), findsNWidgets(2));
    });
  });

  group('FigmaPlayerCard (standings row)', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required PlayerStandingModel player,
      ConsultationPair? pair,
    }) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerPhotoProvider.overrideWith((ref, fideId) async => null),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return Scaffold(
                  body: FigmaPlayerCard(
                    player: player,
                    rank: 1,
                    showFavoriteButton: false,
                    consultationPair: pair,
                    onTap: () {},
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('a pair lists both full names, titles and flags', (
      tester,
    ) async {
      await pumpCard(
        tester,
        player: const PlayerStandingModel(
          countryCode: '',
          name: _side,
          score: 0,
          scoreChange: 0,
          hasRating: false,
          matchScore: '2.5/3',
        ),
        pair: _fixture().lookup(_side),
      );
      expect(
        find.textContaining('Nihal Sarin', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Etan Ilfeld', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(ConsultationPairAvatar), findsOneWidget);
      expect(find.text('NS'), findsOneWidget);
      expect(find.text('EI'), findsOneWidget);
      expect(find.text('GI'), findsNothing);
      // One flag per member, each centred on its own name line.
      final ind = _flagRect(tester, 'IND');
      final isr = _flagRect(tester, 'ISR');
      expect(ind.left, isr.left);
      final sarin = tester.getRect(
        find.textContaining('Nihal Sarin', findRichText: true),
      );
      expect((sarin.center.dy - ind.center.dy).abs(), lessThan(1.0));
      expect(find.text('2.5/3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a 1v1 row is unchanged', (tester) async {
      await pumpCard(
        tester,
        player: const PlayerStandingModel(
          countryCode: 'NOR',
          title: 'GM',
          name: 'Carlsen, Magnus',
          score: 2830,
          scoreChange: 0,
          matchScore: '2.5/3',
        ),
      );
      expect(find.text('Carlsen, Magnus'), findsOneWidget);
      expect(find.text('2830'), findsOneWidget);
      expect(find.byType(ConsultationPairLine), findsNothing);
      expect(find.byType(ConsultationPairAvatar), findsNothing);
      expect(find.byType(FederationFlag), findsOneWidget);
    });
  });

  group('ScoreboardCardWidget (scorecard opponent row)', () {
    Future<void> pumpOpponent(
      WidgetTester tester, {
      required String name,
      required String countryCode,
      String? title,
      ConsultationPair? pair,
    }) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return Scaffold(
                  body: ScoreboardCardWidget(
                    countryCode: countryCode,
                    title: title,
                    name: name,
                    score: 0,
                    matchScore: '1',
                    index: 0,
                    isFirst: true,
                    isLast: true,
                    onTap: () {},
                    consultationPair: pair,
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('a pair opponent shows both members and both flags', (
      tester,
    ) async {
      await pumpOpponent(
        tester,
        name: _opponent,
        countryCode: '',
        pair: _fixture().lookup(_opponent),
      );
      expect(find.textContaining('McShane', findRichText: true), findsWidgets);
      expect(find.textContaining('Bedny', findRichText: true), findsWidgets);
      final first = _flagRect(tester, 'ENG');
      final second = _flagRect(tester, 'RUS');
      expect((first.center.dy - second.center.dy).abs(), lessThan(0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a 1v1 opponent is unchanged', (tester) async {
      await pumpOpponent(
        tester,
        name: 'Carlsen, Magnus',
        countryCode: 'NOR',
        title: 'GM',
      );
      expect(
        find.text('GM Carlsen, Magnus', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(ConsultationPairLine), findsNothing);
      expect(find.byType(FederationFlag), findsOneWidget);
    });
  });
}

class _TestEventNoSpoilersController extends EventNoSpoilersController {
  _TestEventNoSpoilersController({
    required super.ref,
    required super.tourId,
    required this.loadedState,
  });

  final EventNoSpoilersState loadedState;

  @override
  Future<void> load() async {
    state = loadedState;
  }
}

class _TestEngineSettingsNotifier extends EngineSettingsNotifierNew {
  _TestEngineSettingsNotifier(this.settings);

  final EngineSettings settings;

  @override
  Future<EngineSettings> build() async => settings;
}
