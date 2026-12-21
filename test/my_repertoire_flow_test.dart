import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart'
    show PositionGamesSheet;
import 'package:chessever2/screens/collections/opening_event_card.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart'
    show repertoireFeedQuery;
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/my_space/my_repertoire_screen.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart'
    show kRepertoireOlderGamesFeature;
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_picker.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_tree.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_star.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/date_time_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart'
    show ecoFilterBrowseTree;
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessground/chessground.dart'
    show Chessboard, ChessgroundImages, PieceShiftMethod;
import 'package:dartchess/dartchess.dart' show Chess, Position, Side;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _captureDir = String.fromEnvironment('MY_REPERTOIRE_CAPTURE_DIR');
const _captureKey = ValueKey('repertoire-phone-capture');

final _reader = AppUser(
  id: 'repertoire-test-user',
  displayName: 'Vasif Example',
  createdAt: DateTime(2026),
);

class _ReaderAuth extends AuthController {
  @override
  Future<AppAuthState> build() async => AppAuthState.authenticated(_reader);
}

const _positionAccount = 'repertoire-position-test-user';

const _gateAccount = 'repertoire-gate-test-user';

const _multiAccount = 'repertoire-multi-test-user';

class _ReaderAuthForMulti extends AuthController {
  @override
  Future<AppAuthState> build() async => AppAuthState.authenticated(
    AppUser(
      id: _multiAccount,
      displayName: 'Multi Test',
      createdAt: DateTime(2026),
    ),
  );
}

class _ReaderAuthForGate extends AuthController {
  @override
  Future<AppAuthState> build() async => AppAuthState.authenticated(
    AppUser(
      id: _gateAccount,
      displayName: 'Gate Test',
      createdAt: DateTime(2026),
    ),
  );
}

class _ReaderAuthForPosition extends AuthController {
  @override
  Future<AppAuthState> build() async => AppAuthState.authenticated(
    AppUser(
      id: _positionAccount,
      displayName: 'Position Test',
      createdAt: DateTime(2026),
    ),
  );
}

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

class _NoSpoilers extends EventNoSpoilersController {
  _NoSpoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(isLoading: false);
  }
}

class _FreeSubscription extends SubscriptionNotifier {
  _FreeSubscription() {
    state = SubscriptionState(isLoading: false);
  }
}

/// The repertoire star's Notify-me path reads the account preference to
/// make the push reachable; defaults answer without a session.
class _RepertoireStarPrefs extends NotificationPreferencesNotifier {
  @override
  Future<NotificationPreferences> build() async =>
      NotificationPreferences.defaults;
}

/// Fixture transport: observe the real query sent to the Smart Event repository
/// without requiring a production session in a widget test.
class _Repository implements GameRepository {
  final filters = <GameFilter>[];
  final matches = <RepertoireMatch>[];
  bool exposeGames = false;

  /// Games that reached a saved opening after the feed was first read.
  final arrived = <Games>[];
  int dayReads = 0;

  /// A refresh's light reads of a day, and the ids it then read in full.
  int stampReads = 0;
  final idReads = <List<String>>[];
  final today = DateTime.now().toUtc();

  List<Games> _day({required bool liveOnly}) => [
    if (!liveOnly) ...[
      _game('fixture-finished', 'Finished fixture', live: false),
      ...arrived,
    ],
    _game('fixture-live', 'Live fixture', live: true),
  ];

  Games _game(String id, String name, {required bool live}) => Games(
    id: id,
    roundId: 'fixture-round',
    roundSlug: 'fixture-round',
    tourId: 'fixture-tour',
    tourSlug: 'fixture-tour',
    name: name,
    eco: 'B97',
    timeControl: 'classical',
    gameDay: today,
    lastMoveTime: today,
    fen: Chess.initial.fen,
    lastMove: 'e2e4',
    status: live ? '*' : '1-0',
    lastClockWhite: 500,
    lastClockBlack: 500,
    players: [
      for (final side in ['White', 'Black'])
        Player(
          name: '$name $side',
          title: 'GM',
          rating: live ? 2520 : 2650,
          fideId: 0,
          fed: '',
          clock: 500,
          team: '',
        ),
    ],
  );

  @override
  Future<CurrentSmartEventDayPage> getCurrentSmartEventGamesOnDay({
    required DateTime day,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
    bool deferNextDayLookup = false,
    RepertoireMatch? repertoire,
  }) async {
    dayReads++;
    return CurrentSmartEventDayPage(
      day: day,
      games: _day(liveOnly: liveOnly),
      nextDay: null,
    );
  }

  @override
  Future<List<RepertoireRowStamp>> getRepertoireDayStamps({
    required DateTime day,
    required RepertoireMatch repertoire,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    stampReads++;
    matches.add(repertoire);
    return [
      if (exposeGames)
        for (final game in _day(liveOnly: liveOnly))
          RepertoireRowStamp.ofGame(game),
    ];
  }

  @override
  Future<RepertoireGamesById> getRepertoireGamesByIds({
    required DateTime day,
    required Iterable<String> ids,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    final wanted = ids.toSet();
    idReads.add(wanted.toList()..sort());
    return RepertoireGamesById(
      games: [
        for (final game in _day(liveOnly: liveOnly))
          if (wanted.contains(game.id)) game,
      ],
      rejected: const {},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<DateTime?> getCurrentSmartEventDay({
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    DateTime? before,
    String? searchQuery,
    GameFilter? extraFilter,
    RepertoireMatch? repertoire,
  }) async {
    if (extraFilter != null) filters.add(extraFilter);
    if (repertoire != null) matches.add(repertoire);
    return exposeGames && before == null ? today : null;
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  final images = find.byType(Image).evaluate().toList();
  await tester.runAsync(() async {
    await Future.wait([
      for (final element in images)
        if ((element.widget as Image).image is AssetImage)
          precacheImage((element.widget as Image).image, element),
    ]);
  });
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_captureDir).create(recursive: true);
    await File(
      '$_captureDir/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
  });
}

/// The picker's one scroll: board, search and the opening tree under it.
Finder get _pickerList => find
    .descendant(
      of: find.byKey(const ValueKey('repertoire-opening-tree')),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls the picker to [target], built lazily below the board.
Future<void> _reach(WidgetTester tester, Finder target, {double by = 300}) =>
    tester.scrollUntilVisible(target, by, scrollable: _pickerList);

/// Searches the picker's tree and ticks the row [id].
Future<void> _pick(WidgetTester tester, String search, String id) async {
  final field = find.byKey(const ValueKey('smart-builder-opening-search'));
  await _reach(tester, field, by: -300);
  await tester.enterText(field, search);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
  final row = find.byKey(ValueKey('repertoire-tree:$id'));
  await _reach(tester, row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(_ticked(tester, id), isTrue);
}

/// Whether the tree row [id] shows its tick.
bool _ticked(WidgetTester tester, String id) => tester
    .widget<Checkbox>(
      find.descendant(
        of: find.byKey(ValueKey('repertoire-tree:$id')),
        matching: find.byType(Checkbox),
      ),
    )
    .value!;

OpeningLineMatches _matches(List<String> moves) {
  Position position = Chess.initial;
  for (final san in moves) {
    position = position.play(position.parseSan(san)!);
  }
  return OpeningLineMatches.atPosition(position);
}

/// Repertoire's one add: the ink button, then [choice] in its popover.
Future<void> _add(WidgetTester tester, String choice) async {
  await tester.tap(find.byKey(const ValueKey('repertoire_add')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(choice).last);
  await tester.pumpAndSettle();
}

/// Removes the first saved card through its menu: remove is never on the
/// card's face.
Future<void> _removeFirst(WidgetTester tester, String label) async {
  await tester.longPress(find.byType(OpeningEventCard).first);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// The free allowance sits under the saved cards; scrolls to it first.
Future<void> _seeFreeCount(WidgetTester tester, String text) async {
  await tester.dragUntilVisible(
    find.text(text),
    find.byType(ListView).first,
    const Offset(0, -240),
  );
  await tester.pumpAndSettle();
  expect(find.text(text), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'empty Repertoire exposes Add Position and says which games show up',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(_ReaderAuth.new),
            subscriptionProvider.overrideWith((_) => _FreeSubscription()),
            boardSettingsProviderNew.overrideWith(_Settings.new),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const MyRepertoireScreen();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('repertoire_add')));
      await tester.pumpAndSettle();
      expect(find.text('Add Opening'), findsOneWidget);
      await tester.tap(find.text('Add Position'));
      await tester.pumpAndSettle();
      expect(find.byType(Chessboard), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(
        find.text('Games that reach it show up, live ones too.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Add Position'),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'play, save and open an exact position without mixing the opening feed',
    (tester) async {
      final broadcast = _Repository();
      final requests = <RequestOptions>[];
      var empty = false;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              final page = request.queryParameters['pageNumber'];
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'status': 'success',
                    'data': [
                      if (!empty)
                        {
                          'id': page == 0 ? 'fixture-finished' : 'fixture-next',
                          'white': page == 0
                              ? 'Position Match'
                              : 'Another Match',
                          'black': 'Opponent',
                          'result': 'D',
                          'date': '2026-12-05T00:00:00.000Z',
                        },
                    ],
                    'metadata': {
                      'pageNumber': page,
                      'pageSize': 20,
                      'hasMore': !empty && page == 0,
                    },
                  },
                ),
              );
            },
          ),
        );
      // A free reader; the paywall stands in, and answers with an ad watched.
      final access = StateProvider<bool>((_) => false);
      final asked = <(String, bool)>[];
      late final ProviderContainer container;
      container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(() => _ReaderAuthForPosition()),
          subscriptionProvider.overrideWith((_) => _FreeSubscription()),
          premiumAccessProvider.overrideWith((ref) => ref.watch(access)),
          repertoirePremiumPromptProvider.overrideWithValue((
            _,
            feature, {
            required rewarded,
          }) async {
            asked.add((feature, rewarded));
            container.read(access.notifier).state = true;
            return true;
          }),
          boardSettingsProviderNew.overrideWith(_Settings.new),
          engineSettingsProviderNew.overrideWith(_EngineSettings.new),
          dateTimeProvider.overrideWith(
            (_) => Stream.value(DateTime.parse('2026-12-04T20:00:00-06:00')),
          ),
          gameRepositoryProvider.overrideWithValue(broadcast),
          eventNoSpoilersProvider.overrideWith(
            (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
          ),
          gamebaseRepositoryProvider.overrideWithValue(
            GamebaseRepository(
              dio,
              baseUrl: 'https://fixture.invalid',
              apiKey: 'fixture-only',
            ),
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        dio.close();
      });
      final opening = searchOpeningSuggestions(
        'sicilian defense',
      ).firstWhere((s) => s.filter.code == 'B20-B99');
      final named = container.read(
        myRepertoireProvider(_positionAccount).notifier,
      );
      expect(
        await named.save(opening.selection, premium: false),
        RepertoireSave.saved,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const MyRepertoireScreen();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SegmentedSwitcher),
          matching: find.text('Saved'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Openings'), findsOneWidget);
      // A section shows only once it holds something.
      expect(find.text('Positions'), findsNothing);
      await _add(tester, 'Add Position');
      final board = find.byType(Chessboard);
      final area = tester.getRect(board);
      Future<void> square(int file, int rank) async {
        await tester.tapAt(
          area.topLeft +
              Offset(
                (file + .5) * area.width / 8,
                (8.5 - rank) * area.height / 8,
              ),
        );
        await tester.pumpAndSettle();
      }

      await square(4, 2);
      await square(4, 4); // e4
      await square(2, 7);
      await square(2, 5); // ...c5
      final e4 = find.byKey(const ValueKey('repertoire-ply:e2e4'));
      final sicilian = find.byKey(const ValueKey('repertoire-ply:e2e4/c7c5'));
      final french = find.byKey(const ValueKey('repertoire-ply:e2e4/e7e6'));
      await tester.tap(e4);
      await tester.pumpAndSettle();
      await square(4, 7);
      await square(4, 6); // ...e6, fork off 1.e4
      expect(sicilian, findsOneWidget);
      expect(french, findsOneWidget);
      await tester.tap(sicilian);
      await tester.pumpAndSettle();
      expect(tester.widget<Chessboard>(board).controller.lastMove?.uci, 'c7c5');
      expect(
        find.text(
          'Games that reach it show up, live ones too. Some may also sit '
          'under an opening you follow.',
        ),
        findsOneWidget,
      );
      final boardPosition = Chess.initial.play(Chess.initial.parseSan('e4')!);
      final expectedFen = boardPosition.play(boardPosition.parseSan('c5')!).fen;
      await tester.tap(find.byKey(const ValueKey('repertoire-save-position')));
      // Frames, not a settle: the snack would run its five seconds out.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Adding a position says so, as adding an opening does.
      expect(find.text('Position added'), findsOneWidget);
      expect(find.text('See games'), findsOneWidget);
      await tester.pumpAndSettle();
      final saved = container
          .read(repertoirePositionsProvider(_positionAccount))
          .single;
      expect(saved.fen, expectedFen);
      expect(saved.title.toLowerCase(), contains('sicilian'));
      expect(saved.moves, ['e4', 'c5']);
      expect(
        container
            .read(myRepertoireProvider(_positionAccount))
            .openings
            .single
            .selection
            .filter,
        opening.filter,
      );
      final reloaded = ProviderContainer();
      addTearDown(reloaded.dispose);
      expect(
        reloaded.read(repertoirePositionsProvider(_positionAccount)).single.fen,
        expectedFen,
      );
      expect(
        reloaded.read(repertoirePositionsProvider('different-account')),
        isEmpty,
      );
      final row = find.byKey(ValueKey(saved.id));
      final strip = find.byKey(const ValueKey('repertoire_entry_strip'));
      final older = find.byKey(const ValueKey('repertoire_older_games'));
      Iterable<RequestOptions> positionReads() => requests.where(
        (request) => request.path.endsWith('/api/game-position/fen/games'),
      );
      broadcast.matches.clear();
      await tester.tap(row);
      await tester.pumpAndSettle();
      // The position's own games, from the same feed the openings read: it
      // is asked by the position's key alone, never with the Sicilian saved
      // beside it. A free reader opens the page unasked.
      expect(strip, findsOneWidget);
      expect(find.text('Finished today'), findsNothing);
      expect(broadcast.matches, isNotEmpty);
      expect(broadcast.matches.toSet(), {saved.match});
      expect(saved.match.positionKeys, [RepertoirePosition.keyOf(expectedFen)]);
      expect(saved.match.ecoCodes, isEmpty);
      // Nothing recent yet says so, and the older games stay one tap away.
      expect(find.text('No recent games here yet.'), findsOneWidget);
      expect(older, findsOneWidget);
      expect(positionReads(), isEmpty);
      expect(asked, isEmpty);
      // That tap opens the Explorer's own list for the position, with no
      // day in the question. Its games open on the board, so a free reader
      // is asked first, the ad offered (Trello #1529); granted, it opens.
      await tester.tap(
        find.bySemanticsLabel('All games that reached this position'),
      );
      await tester.pumpAndSettle();
      expect(asked, [(kRepertoireOlderGamesFeature, true)]);
      expect(find.byType(PositionGamesSheet), findsOneWidget);
      final read = positionReads().last;
      expect(read.queryParameters['fen'], expectedFen);
      expect(read.queryParameters.containsKey('onDate'), isFalse);
      expect(read.queryParameters.containsKey('moves'), isFalse);
      expect(find.text('Position Match'), findsOneWidget);
      Navigator.of(tester.element(find.byType(PositionGamesSheet))).pop();
      await tester.pumpAndSettle();
      // Leaving the position's games, a free reader with an opening saved
      // is back on the list: the whole repertoire's games are Premium.
      expect(find.byType(SegmentedSwitcher), findsNothing);
      expect(find.byTooltip('Remove saved entry'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(strip, findsNothing);
      expect(find.text('Openings'), findsOneWidget);
      expect(find.text('Positions'), findsOneWidget);
      // With games in the feed the same card shows them, Live among them,
      // and the older games come after the last day.
      broadcast.exposeGames = true;
      container.invalidate(smartAggregateEventRepositoryProvider);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(strip, findsOneWidget);
      expect(find.text('No recent games here yet.'), findsNothing);
      for (final id in ['finished', 'live']) {
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget.key == ValueKey('smart_fixture-$id') ||
                widget.key == ValueKey('smart_grid_fixture-$id'),
          ),
          findsOneWidget,
        );
      }
      expect(older, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('opening notation jumps back and replaces the continuation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const RepertoireOpeningPicker(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final board = find.byType(Chessboard);
    final area = tester.getRect(board);
    Future<void> playSquare(int file, int rank) async {
      await tester.tapAt(
        area.topLeft +
            Offset(
              (file + .5) * area.width / 8,
              (8.5 - rank) * area.height / 8,
            ),
      );
      await tester.pumpAndSettle();
    }

    await playSquare(4, 2);
    await playSquare(4, 4);
    await playSquare(2, 7);
    await playSquare(2, 5);
    final e4 = find.byKey(const ValueKey('repertoire-ply:e2e4'));
    final c5 = find.byKey(const ValueKey('repertoire-ply:e2e4/c7c5'));
    expect(c5, findsOneWidget);
    await tester.tap(e4);
    await tester.pumpAndSettle();
    await playSquare(4, 7);
    await playSquare(4, 6);
    expect(c5, findsNothing);
    expect(
      find.byKey(const ValueKey('repertoire-ply:e2e4/e7e6')),
      findsOneWidget,
    );
    // Once a move is played, the row shows the line instead of the prompt.
    expect(find.text('Play moves'), findsNothing);
    expect(find.text('White to move'), findsNothing);
    final strip = find.byKey(const ValueKey('repertoire-opening-notation'));
    final search = find.byKey(const ValueKey('smart-builder-opening-search'));
    expect(
      tester.getBottomLeft(strip).dy,
      lessThanOrEqualTo(tester.getTopLeft(search).dy),
    );
  });

  testWidgets('a screen reader turns the board over without the drag', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const RepertoireOpeningPicker();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final board = find.byType(Chessboard);
    final node = find.semantics.byLabel('Board');
    expect(tester.widget<Chessboard>(board).orientation, Side.white);
    expect(node.evaluate().single.value, 'White at the bottom');
    tester.semantics.customAction(
      node,
      const CustomSemanticsAction(label: 'Flip board'),
    );
    await tester.pump();
    expect(tester.widget<Chessboard>(board).orientation, Side.black);
    expect(node.evaluate().single.value, 'Black at the bottom');
    // Still no button on screen: the drag is the sighted way.
    expect(find.byTooltip('Flip board'), findsNothing);
    semantics.dispose();
  });

  test('both move orders recognize the B25 Botvinnik line', () {
    const line = 'e4 c5 Nc3 Nc6 g3 g6 Bg2 Bg7 d3 d6 Nge2 e5';
    const transposed = 'e4 c5 g3 Nc6 Nc3 g6 Bg2 Bg7 d3 d6 Nge2 e5';
    final matchLists = [
      for (final moves in [line, transposed]) _matches(moves.split(' ')),
    ];
    List<String> ids(OpeningLineMatches matches) => [
      for (var i = 0; i < matches.length; i++) matches[i].id,
    ];
    for (final matches in matchLists) {
      final names = [
        for (var i = 0; i < matches.length; i++)
          if (matches[i].filter.code == 'B25') matches[i].hierarchyLabel,
      ];
      expect(names, contains(contains('Botvinnik')));
    }
    expect(ids(matchLists.last), ids(matchLists.first));
  });

  test('played moves narrow catalog branches in parent-first order', () {
    final before = _matches(['e4']);
    final sicilian = _matches(['e4', 'c5']);
    final alapin = _matches(['e4', 'c5', 'c3']);
    expect(before.length, greaterThan(sicilian.length));
    expect(sicilian.length, greaterThan(alapin.length));
    expect(sicilian[0].filter.code, 'B20-B99');
    expect(alapin[0].hierarchyLabel.toLowerCase(), contains('alapin'));
    expect(_matches(['a3']).length, 1);
    expect(_matches(const []).length, 0);
  });
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
    if (_captureDir.isNotEmpty) {
      final fonts = FontLoader('InterDisplay');
      for (final file in ['Inter-Regular', 'Inter-Medium', 'Inter-Bold']) {
        fonts.addFont(
          File(
            'assets/fonts/$file.otf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      }
      await fonts.load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      await ChessgroundImages.instance.loadAll(
        const BoardSettingsNew().pieceAssets,
        devicePixelRatio: 2,
      );
    }
  });

  testWidgets(
    'add twice from the same picker, share filters, and reopen on Games',
    (tester) async {
      tester.view.physicalSize = const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      tester.view.viewPadding = const FakeViewPadding(top: 54, bottom: 42);
      tester.view.padding = const FakeViewPadding(top: 54, bottom: 42);
      addTearDown(tester.view.reset);
      final repo = _Repository();
      final scope = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(_ReaderAuth.new),
          subscriptionProvider.overrideWith((_) => _FreeSubscription()),
          // A free reader with an ad unlock running: Games opens, and the
          // free limit still counts.
          premiumAccessProvider.overrideWithValue(true),
          gameRepositoryProvider.overrideWithValue(repo),
          dateTimeProvider.overrideWith((_) => Stream.value(repo.today)),
          boardSettingsProviderNew.overrideWith(_Settings.new),
          engineSettingsProviderNew.overrideWith(_EngineSettings.new),
          eventNoSpoilersProvider.overrideWith(
            (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
          ),
        ],
      );
      addTearDown(scope.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: RepaintBoundary(
            key: _captureKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.darkTheme.copyWith(
                textTheme: AppTheme.darkTheme.textTheme.apply(
                  fontFamily: 'InterDisplay',
                ),
                primaryTextTheme: AppTheme.darkTheme.primaryTextTheme.apply(
                  fontFamily: 'InterDisplay',
                ),
              ),
              home: Builder(
                builder: (context) {
                  ResponsiveHelper.init(context);
                  return Scaffold(
                    body: Center(
                      child: TextButton(
                        child: const Text('Open repertoire'),
                        onPressed: () => MyRepertoireScreen.open(context),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open repertoire'));
      await tester.pumpAndSettle();
      expect(find.text('Repertoire'), findsOneWidget);
      expect(find.text("Vasif's Repertoire"), findsNothing);
      expect(find.text('Games'), findsNothing);
      expect(find.byIcon(Icons.account_tree_outlined), findsNothing);
      expect(find.text('Add photo'), findsNothing);
      // One add, the ink button, as on My Space and Prep.
      expect(find.byKey(const ValueKey('repertoire_add')), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.text('Follow your openings'), findsOneWidget);
      expect(find.text('Only you can see your repertoire'), findsOneWidget);
      expect(repo.filters, isEmpty);
      await _capture(tester, '01-empty');

      await _add(tester, 'Add Opening');
      final board = find.byKey(const ValueKey('repertoire-opening-board'));
      expect(board, findsOneWidget);
      // Never empty: the whole catalog stands under the search, folded,
      // with no head of its own.
      expect(find.text('All openings'), findsNothing);
      expect(find.text('Flank Openings'), findsOneWidget);
      expect(find.text('Play moves'), findsOneWidget);
      expect(
        find.text('Play moves or search by opening name or ECO.'),
        findsNothing,
      );
      final save = find.byKey(const ValueKey('repertoire-save-opening'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await _capture(tester, '05-board-first');
      final grid = tester.getRect(board);
      final fen = tester.widget<Chessboard>(board).controller.fen;
      expect(find.byTooltip('Flip board'), findsNothing);
      final start = grid.topCenter + const Offset(0, 42);
      final swipe = await tester.startGesture(start);
      await swipe.moveBy(const Offset(0, 24));
      await swipe.moveBy(const Offset(0, 155));
      await tester.pump();
      final tilt = find.byKey(const ValueKey('repertoire-board-tilt'));
      expect(tester.widget<Transform>(tilt).transform.storage[6], isNot(0));
      expect(tester.widget<Chessboard>(board).orientation, Side.white);
      await swipe.up();
      await tester.pumpAndSettle();
      expect(tester.widget<Chessboard>(board).orientation, Side.black);
      expect(tester.widget<Chessboard>(board).controller.fen, fen);
      expect(
        tester.widget<Chessboard>(board).settings.pieceShiftMethod,
        PieceShiftMethod.tapTwoSquares,
      );
      await tester.dragFrom(start, const Offset(0, 175));
      await tester.pumpAndSettle();
      expect(tester.widget<Chessboard>(board).orientation, Side.white);
      Future<void> square(int file, int rank) async {
        await tester.tapAt(
          grid.topLeft +
              Offset(
                grid.width * (file + .5) / 8,
                grid.height * (8 - rank + .5) / 8,
              ),
        );
        await tester.pumpAndSettle();
      }

      await square(0, 2);
      await square(0, 3);
      expect(
        tester.widget<FilledButton>(save).onPressed,
        isNotNull,
        reason: 'one matching line enables Add Opening without a row tap',
      );
      final solo = _matches(['a3'])[0];
      await square(0, 7);
      await square(0, 6);
      expect(find.text('Last matching openings'), findsOneWidget);
      expect(find.text(solo.hierarchyLabel), findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await tester.tap(find.byTooltip('Reset board'));
      await tester.pumpAndSettle();
      await square(4, 2);
      await square(4, 4);
      await square(2, 7);
      await square(2, 5);
      expect(tester.widget<Chessboard>(board).controller.lastMove?.uci, 'c7c5');
      expect(find.text('Matching openings'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(save).onPressed,
        isNull,
        reason: 'an ambiguous move path must not auto-select',
      );
      await square(0, 2);
      await square(0, 3);
      expect(find.text('Last matching openings'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(save).onPressed,
        isNull,
        reason: 'retaining an ambiguous list must not select a name',
      );
      await _capture(tester, '10-last-matching-openings');
      await tester.tap(find.byTooltip('Undo move'));
      await tester.pumpAndSettle();
      expect(find.text('Matching openings'), findsOneWidget);
      expect(find.text('Last matching openings'), findsNothing);
      await _capture(tester, '08-matching-openings');
      final tree = find.byKey(const ValueKey('repertoire-opening-tree'));
      final area = tester.getRect(tree);
      final root = find.byKey(const ValueKey('result:B20-B99'));
      expect(root, findsOneWidget);
      await tester.dragFrom(
        area.bottomCenter - const Offset(0, 12),
        const Offset(0, -430),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(
              find
                  .descendant(of: tree, matching: find.byType(Scrollable))
                  .first,
            )
            .position
            .pixels,
        greaterThan(0),
      );
      await tester.dragFrom(
        area.bottomCenter - const Offset(0, 12),
        const Offset(0, 1200),
      );
      await tester.pumpAndSettle();
      await tester.tap(root);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await _capture(tester, '09-matching-opening-selected');
      expect(find.text('Filters (optional)'), findsNothing);
      await tester.tap(save);
      // Frames, not a settle: the snack's drain line would run its five
      // seconds out and take the snack with it.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(board, findsNothing, reason: 'saving returns to My Repertoire');
      expect(find.text('Opening added'), findsOneWidget);
      expect(find.text('See games'), findsOneWidget);
      await _capture(tester, '03-opening-added');
      await tester.pumpAndSettle();
      expect(find.text('Games'), findsOneWidget);
      expect(find.text('Repertoire'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);

      await _add(tester, 'Add Opening');
      final petrov = searchOpeningSuggestions('C42').first;
      expect(petrov.filter.exactEcoCodes, contains('C42'));
      await _pick(tester, 'C42', petrov.id);
      expect(find.text('Filters (optional)'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('repertoire-save-opening')));
      await tester.pumpAndSettle();
      await _seeFreeCount(tester, '2 of 4 free');
      expect(find.byTooltip('Manage opening'), findsNothing);
      expect(find.byType(OpeningEventCard), findsNWidgets(2));
      await _capture(tester, '04-saved-openings');
      await tester.tap(
        find.descendant(
          of: find.byType(SegmentedSwitcher),
          matching: find.text('Games'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Filters'), findsOneWidget);
      // The feed is asked by the repertoire's match, never by an ECO filter:
      // the Sicilian family by its codes, the Petrov too on a server without
      // the position RPCs.
      expect(repo.matches.last.ecoCodes, contains('B97'));
      expect(repo.matches.last.fallbackEcoCodes, containsAll(['B97', 'C42']));
      expect(repo.filters.where((filter) => !filter.eco.isAll), isEmpty);

      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Classical'), findsWidgets);
      expect(find.text('Time Control'), findsOneWidget);
      expect(find.text('Sort'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
      expect(find.text('Level'), findsOneWidget);
      expect(find.text('Average rating'), findsNothing);
      await _capture(tester, '12-filters');
      await tester.tap(find.text('Classical'));
      await tester.tap(find.text('White Elo'));
      await tester.ensureVisible(find.text('GM'));
      await tester.tap(find.text('GM'));
      await tester.pumpAndSettle();
      await _capture(tester, '07-shared-filters');
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();
      final state = scope.read(myRepertoireProvider(_reader.id));
      expect(state.openings, hasLength(2));
      expect(state.filters.timeControl, GameTimeControlFilter.classical);
      expect(state.filters.live, GameLiveFilter.all);
      expect(state.filters.sorts, hasLength(1));
      expect(state.filters.minRating, 2500);
      expect(repo.matches.last.fallbackEcoCodes, containsAll(['B97', 'C42']));
      expect(repo.filters.where((filter) => !filter.eco.isAll), isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open repertoire'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Filters'), findsOneWidget);
      expect(find.byKey(const ValueKey('repertoire_live_first')), findsNothing);
      repo.exposeGames = true;
      scope.invalidate(smartAggregateEventRepositoryProvider);
      await tester.pumpAndSettle();
      final liveFirst = find.byKey(const ValueKey('repertoire_live_first'));
      expect(liveFirst, findsOneWidget);
      Finder row(String id) => find.byWidgetPredicate(
        (widget) =>
            widget.key == ValueKey('smart_fixture-$id') ||
            widget.key == ValueKey('smart_grid_fixture-$id'),
      );
      // Reading order, in a list or a grid: higher first, then leftmost.
      bool readsBefore(Finder a, Finder b) {
        final (x, y) = (tester.getTopLeft(a), tester.getTopLeft(b));
        return x.dy < y.dy || (x.dy == y.dy && x.dx < y.dx);
      }

      expect(row('finished'), findsOneWidget);
      expect(row('live'), findsOneWidget);
      expect(readsBefore(row('finished'), row('live')), isTrue);

      // Left open, the feed reads its newest day again and merges the answer
      // into the list that is already there: no reload, no new list.
      final feedList = find
          .ancestor(of: row('finished'), matching: find.byType(Scrollable))
          .first;
      final listState = tester.state(feedList);
      final reads = repo.dayReads;
      final stamps = repo.stampReads;
      repo.idReads.clear();
      repo.arrived.add(
        repo._game('fixture-fresh', 'Fresh fixture', live: false),
      );
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      // Read light first; in full only the game that is new. The Live
      // section takes its games from the same pass.
      expect(repo.stampReads, stamps + 1);
      expect(repo.idReads, [
        ['fixture-fresh'],
      ]);
      expect(repo.dayReads, reads);
      expect(row('fresh'), findsOneWidget);
      expect(row('finished'), findsOneWidget);
      expect(row('live'), findsOneWidget);
      expect(tester.state(feedList), same(listState));
      expect(find.byKey(const ValueKey('smart_games_loading')), findsNothing);
      // The same feed is readable from outside its list, by its query.
      final shown = scope.read(myRepertoireProvider(_reader.id));
      final feed = smartAggregateEventRepositoryProvider(
        repertoireFeedQuery(
          filter: shown.filters,
          match: scope.read(repertoireMatchProvider(_reader.id)),
        ),
      );
      expect(scope.exists(feed), isTrue);
      expect(
        scope.read(feed).requireValue.games.map((game) => game.gameId),
        contains('fixture-fresh'),
      );
      expect(scope.read(feed).requireValue.repertoireEcoOnly, isFalse);
      expect(scope.read(feed).requireValue.loadMoreError, isNull);
      await tester.tap(liveFirst);
      await tester.pumpAndSettle();
      expect(row('live'), findsOneWidget);
      expect(row('finished'), findsOneWidget);
      expect(readsBefore(row('live'), row('finished')), isTrue);
      await _capture(tester, '11-live-first');
      await tester.tap(liveFirst);
      await tester.pumpAndSettle();
      expect(find.text('Live • 1 game'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(SegmentedSwitcher),
          matching: find.text('Saved'),
        ),
      );
      await tester.pumpAndSettle();
      await _removeFirst(tester, 'Remove opening');
      await _seeFreeCount(tester, '1 of 4 free');
      await _removeFirst(tester, 'Remove opening');
      expect(find.text('Games'), findsNothing);
      expect(find.text('Repertoire'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Just star and unstar stay silent; Notify me opts in explicitly',
    (tester) async {
      final user = AppUser(
        id: 'star-widget-fixture',
        displayName: 'Vasif',
        createdAt: DateTime(2026),
      );
      final writes = <RepertoireMatch?>[];
      var rejectAlerts = true;
      final scope = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          repertoireAlertWriterProvider.overrideWithValue((
            _,
            match,
            filter,
          ) async {
            writes.add(match);
            if (rejectAlerts) throw StateError('Alerts unavailable');
          }),
          repertoireAlertProbeProvider.overrideWithValue((_) async => true),
          notificationPreferencesProvider.overrideWith(
            () => _RepertoireStarPrefs(),
          ),
        ],
      );
      addTearDown(scope.dispose);
      final store = scope.read(myRepertoireProvider(user.id).notifier);
      await store.save(
        OpeningSearchSelection.forFilter(GameEcoFilter.forCode('B97')),
        premium: false,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const Scaffold(
                  body: Center(
                    child: RepertoireStar(title: "Vasif's Repertoire"),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel("Star Vasif's Repertoire"));
      await tester.pumpAndSettle();
      expect(
        find.text('Get notifications for this repertoire?'),
        findsOneWidget,
      );
      expect(find.text('Notify me'), findsOneWidget);
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.off,
      );
      await tester.tap(find.text('Just star'));
      await tester.pumpAndSettle();
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.quiet,
      );
      // A quiet star's tap offers the notifications choice it never got;
      // turning the star off is the dialog's other button.
      await tester.tap(find.bySemanticsLabel("Unstar Vasif's Repertoire"));
      await tester.pumpAndSettle();
      expect(
        find.text('Get notifications for this repertoire?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Turn off star'));
      await tester.pumpAndSettle();
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.off,
      );
      expect(writes, isEmpty);

      await tester.tap(find.bySemanticsLabel("Star Vasif's Repertoire"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notify me'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(writes.single?.ecoCodes, ['B97']);
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.off,
      );
      expect(
        find.textContaining('Could not turn on repertoire notifications'),
        findsOneWidget,
      );

      rejectAlerts = false;
      await tester.tap(find.bySemanticsLabel("Star Vasif's Repertoire"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notify me'));
      await tester.pumpAndSettle();
      expect(writes.last?.ecoCodes, ['B97']);
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.notify,
      );
      await tester.tap(find.bySemanticsLabel("Unstar Vasif's Repertoire"));
      await tester.pumpAndSettle();
      expect(writes.length, 3);
      expect(writes.last, isNull);
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.off,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a server without Repertoire alerts gets the plain star', (
    tester,
  ) async {
    final user = AppUser(
      id: 'star-no-alerts-fixture',
      displayName: 'Vasif',
      createdAt: DateTime(2026),
    );
    final writes = <RepertoireMatch?>[];
    var probes = 0;
    final scope = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(user),
        repertoireAlertWriterProvider.overrideWithValue((
          _,
          match,
          filter,
        ) async {
          writes.add(match);
        }),
        repertoireAlertProbeProvider.overrideWithValue((_) async {
          probes++;
          return false;
        }),
      ],
    );
    addTearDown(scope.dispose);
    await scope
        .read(myRepertoireProvider(user.id).notifier)
        .save(
          OpeningSearchSelection.forFilter(GameEcoFilter.forCode('B97')),
          premium: false,
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const Scaffold(
                body: Center(
                  child: RepertoireStar(title: "Vasif's Repertoire"),
                ),
              );
            },
          ),
        ),
      ),
    );
    for (var round = 0; round < 2; round++) {
      await tester.tap(find.bySemanticsLabel("Star Vasif's Repertoire"));
      await tester.pumpAndSettle();
      expect(find.text('Notify me'), findsNothing);
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.quiet,
      );
      await tester.tap(find.bySemanticsLabel("Unstar Vasif's Repertoire"));
      await tester.pumpAndSettle();
      expect(
        scope.read(myRepertoireProvider(user.id)).star,
        RepertoireStarChoice.off,
      );
    }
    // A false answer is not cached for the session: each star-on tap
    // probes again, so a server that gains alerts mid-session is found.
    expect(probes, 4);
    expect(writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a free reader keeps four entries, and browses Games as a '
      'preview', (tester) async {
    final repo = _Repository();
    final asked = <(String, bool)>[];
    final scope = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_ReaderAuthForGate.new),
        subscriptionProvider.overrideWith((_) => _FreeSubscription()),
        // No unlock in hand: the prompt stands in for the ad and the paywall.
        premiumAccessProvider.overrideWithValue(false),
        repertoirePremiumPromptProvider.overrideWithValue((
          _,
          feature, {
          required rewarded,
        }) async {
          asked.add((feature, rewarded));
          return false;
        }),
        gameRepositoryProvider.overrideWithValue(repo),
        dateTimeProvider.overrideWith((_) => Stream.value(repo.today)),
        boardSettingsProviderNew.overrideWith(_Settings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        eventNoSpoilersProvider.overrideWith(
          (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
        ),
      ],
    );
    addTearDown(scope.dispose);
    final openings = scope.read(myRepertoireProvider(_gateAccount).notifier);
    final positions = scope.read(
      repertoirePositionsProvider(_gateAccount).notifier,
    );
    addTearDown(() async {
      for (final item
          in scope.read(myRepertoireProvider(_gateAccount)).openings) {
        await openings.remove(item.id);
      }
      for (final item in scope.read(
        repertoirePositionsProvider(_gateAccount),
      )) {
        await positions.remove(item.id);
      }
    });
    for (final code in ['B97', 'C42']) {
      await openings.save(
        OpeningSearchSelection.forFilter(GameEcoFilter.forCode(code)),
        premium: false,
      );
    }
    for (final (board, title) in [
      ('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR', 'King pawn'),
      ('rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR', 'Queen pawn'),
    ]) {
      await positions.save(
        RepertoirePosition(
          fen: '$board b KQkq - 0 1',
          title: title,
          moves: const [],
        ),
        premium: false,
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const MyRepertoireScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Without access the list comes first; the four entries fill the free
    // allowance.
    expect(find.text('Openings'), findsOneWidget);
    await _seeFreeCount(tester, '4 of 4 free');

    // A fifth entry, opening or position, asks for the subscription only.
    await _add(tester, 'Add Opening');
    await _add(tester, 'Add Position');
    expect(asked, [
      ('my_repertoire_entries', false),
      ('my_repertoire_entries', false),
    ]);
    expect(find.byType(RepertoireOpeningPicker), findsNothing);

    // The glyph's place is held on the list; it is neither seen nor tapped.
    expect(find.byTooltip('Filters').hitTestable(), findsNothing);

    // Games opens unasked: the feed's preview, whose games ask first
    // (repertoire_entry_games_test.dart).
    final games = find.descendant(
      of: find.byType(SegmentedSwitcher),
      matching: find.text('Games'),
    );
    await tester.tap(games);
    await tester.pumpAndSettle();
    expect(asked, hasLength(2));
    expect(find.byTooltip('Filters').hitTestable(), findsOneWidget);
    expect(find.text('Openings'), findsNothing);

    // Games is never a fifth entry.
    asked.clear();
    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedSwitcher),
        matching: find.text('Saved'),
      ),
    );
    await tester.pumpAndSettle();
    await _seeFreeCount(tester, '4 of 4 free');
    await _add(tester, 'Add Opening');
    expect(asked, [('my_repertoire_entries', false)]);
    expect(
      scope.read(myRepertoireProvider(_gateAccount)).openings,
      hasLength(2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Games and Saved swipe between pages like every tabbed page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final repo = _Repository();
    final asked = <(String, bool)>[];
    final scope = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_ReaderAuthForGate.new),
        subscriptionProvider.overrideWith((_) => _FreeSubscription()),
        premiumAccessProvider.overrideWithValue(true),
        repertoirePremiumPromptProvider.overrideWithValue((
          _,
          feature, {
          required rewarded,
        }) async {
          asked.add((feature, rewarded));
          return true;
        }),
        gameRepositoryProvider.overrideWithValue(repo),
        dateTimeProvider.overrideWith((_) => Stream.value(repo.today)),
        boardSettingsProviderNew.overrideWith(_Settings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        eventNoSpoilersProvider.overrideWith(
          (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
        ),
      ],
    );
    addTearDown(scope.dispose);
    final openings = scope.read(myRepertoireProvider(_gateAccount).notifier);
    await openings.save(
      OpeningSearchSelection.forFilter(GameEcoFilter.forCode('B97')),
      premium: false,
    );
    addTearDown(() async {
      for (final item
          in scope.read(myRepertoireProvider(_gateAccount)).openings) {
        await openings.remove(item.id);
      }
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const MyRepertoireScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // With access in hand the screen opens on Games and a swipe turns to
    // the saved list, then back: no tap and no prompt.
    expect(find.text('Openings'), findsNothing);
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Openings'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Openings'), findsNothing);
    expect(asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  // The Games | Saved switch is the app's standard page switch: the height
  // Events, a player's profile, Favorites and Library use, never taller. The
  // short landscape window is a foldable opened sideways, where the old 44dp
  // floor made it a third taller than every other page's tabs.
  for (final (label, size, expected) in [
    ('phone', const Size(393, 852), 40.0),
    ('short landscape tablet', const Size(841, 701), 40 * 701 / 852),
  ]) {
    testWidgets('Games and Saved keep the standard tab height ($label)', (
      tester,
    ) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final repo = _Repository();
      final scope = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith(_ReaderAuthForGate.new),
          subscriptionProvider.overrideWith((_) => _FreeSubscription()),
          premiumAccessProvider.overrideWithValue(true),
          gameRepositoryProvider.overrideWithValue(repo),
          dateTimeProvider.overrideWith((_) => Stream.value(repo.today)),
          boardSettingsProviderNew.overrideWith(_Settings.new),
          engineSettingsProviderNew.overrideWith(_EngineSettings.new),
          eventNoSpoilersProvider.overrideWith(
            (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
          ),
        ],
      );
      addTearDown(scope.dispose);
      final openings = scope.read(myRepertoireProvider(_gateAccount).notifier);
      await openings.save(
        OpeningSearchSelection.forFilter(GameEcoFilter.forCode('B97')),
        premium: false,
      );
      addTearDown(() async {
        for (final item
            in scope.read(myRepertoireProvider(_gateAccount)).openings) {
          await openings.remove(item.id);
        }
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const MyRepertoireScreen();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tabs = find.byType(SegmentedSwitcher);
      expect(tabs, findsOneWidget);
      expect(tester.getSize(tabs).height, moreOrLessEquals(expected));
      expect(
        tester.getSize(tabs).height,
        moreOrLessEquals(
          SegmentedSwitcher.standardHeight(tester.element(tabs)),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  test('the catalog tree opens folded; a search opens down to its answers', () {
    final tree = ecoFilterBrowseTree();
    final rows = openingTreeRows(tree: tree, query: '');
    expect(rows.whereType<OpeningTreeVolume>().map((volume) => volume.letter), [
      'A',
      'B',
      'C',
      'D',
      'E',
    ]);
    final entries = rows.whereType<OpeningTreeEntry>().toList();
    // Every family shows, folded: nothing below the top of any volume.
    expect(entries.every((row) => row.depth == 0 && !row.expanded), isTrue);
    final sicilian = entries.singleWhere(
      (row) => row.suggestion.id == 'B20-B99',
    );
    expect(sicilian.hasChildren, isTrue);
    final opened = openingTreeRows(
      tree: tree,
      query: '',
      expanded: {'B20-B99'},
    );
    expect(
      opened.whereType<OpeningTreeEntry>().where((row) => row.depth == 1),
      isNotEmpty,
    );
    expect(
      openingTreeRows(tree: tree, query: '', collapsedVolumes: {'A'}).length,
      lessThan(rows.length),
    );

    final najdorf = openingTreeRows(tree: tree, query: 'najdorf');
    expect(
      najdorf.whereType<OpeningTreeVolume>().map((volume) => volume.letter),
      ['B'],
    );
    final hits = najdorf.whereType<OpeningTreeEntry>().toList();
    final branch = hits.singleWhere((row) => row.suggestion.id == 'B20-B99');
    expect(branch.expanded, isTrue, reason: 'the branch opens to its answer');
    expect(branch.matched, isFalse);
    expect(
      hits.singleWhere((row) => row.suggestion.id == 'B9').matched,
      isTrue,
    );
    // Today's search results stay: the named lines hang under their code.
    expect(
      hits.where(
        (row) =>
            row.matched &&
            !row.suggestion.isAggregate &&
            row.suggestion.hierarchyLabel.contains('Adams attack'),
      ),
      hasLength(1),
    );
    final code = openingTreeRows(tree: tree, query: 'B90');
    expect(
      code
          .whereType<OpeningTreeEntry>()
          .singleWhere((row) => row.suggestion.id == 'B90')
          .matched,
      isTrue,
    );
    expect(openingTreeRows(tree: tree, query: 'zzzzqq'), isEmpty);
    expect(openingTreeHighlight('Sicilian defence', 'DEF'), (9, 12));
  });

  for (final (name, size) in [
    ('phone', const Size(786, 1704)),
    ('tablet', const Size(2048, 2732)),
  ]) {
    testWidgets('an empty query shows the whole tree, folded ($name)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [boardSettingsProviderNew.overrideWith(_Settings.new)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const RepertoireOpeningPicker();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('All openings'), findsNothing);
      expect(find.text('Flank Openings'), findsOneWidget);
      final sicilian = find.byKey(const ValueKey('repertoire-tree:B20-B99'));
      await _reach(tester, sicilian);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('repertoire-tree:B9')), findsNothing);
      expect(tester.getSize(sicilian).height, greaterThanOrEqualTo(48));
      expect(_ticked(tester, 'B20-B99'), isFalse);
      // The chevron folds, the row picks: opening a family ticks nothing.
      await tester.tap(
        find.byKey(const ValueKey('repertoire-tree-expand:B20-B99')),
      );
      await tester.pumpAndSettle();
      expect(_ticked(tester, 'B20-B99'), isFalse);
      await _reach(tester, find.byKey(const ValueKey('repertoire-tree:B9')));
      expect(_ticked(tester, 'B9'), isFalse);

      // A search keeps only its answers, opened down to them.
      final field = find.byKey(const ValueKey('smart-builder-opening-search'));
      await _reach(tester, field, by: -300);
      await tester.enterText(field, 'najdorf');
      await tester.pumpAndSettle();
      expect(find.text('Flank Openings'), findsNothing);
      await _reach(tester, find.byKey(const ValueKey('repertoire-tree:B9')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('repertoire-tree:B9')), findsOneWidget);
      // The match is set apart in its own name.
      final highlighted = tester
          .widgetList<RichText>(
            find.descendant(
              of: find.byKey(const ValueKey('repertoire-tree:B9')),
              matching: find.byType(RichText),
            ),
          )
          .any(
            (text) =>
                text.text.toPlainText() == 'Najdorf' &&
                (text.text as TextSpan).children != null,
          );
      expect(highlighted, isTrue);
      // Cleared, the tree is whole again and folded as it was left.
      await _reach(tester, field, by: -300);
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(find.text('All openings'), findsNothing);
      expect(find.text('Flank Openings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ticked openings are added together in one tap', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final repo = _Repository();
    final scope = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith(_ReaderAuthForMulti.new),
        subscriptionProvider.overrideWith((_) => _FreeSubscription()),
        gameRepositoryProvider.overrideWithValue(repo),
        dateTimeProvider.overrideWith((_) => Stream.value(repo.today)),
        boardSettingsProviderNew.overrideWith(_Settings.new),
        engineSettingsProviderNew.overrideWith(_EngineSettings.new),
        eventNoSpoilersProvider.overrideWith(
          (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
        ),
      ],
    );
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const MyRepertoireScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _add(tester, 'Add Opening');
    final save = find.byKey(const ValueKey('repertoire-save-opening'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(find.text('Add openings'), findsOneWidget);

    final irregular = find.byKey(const ValueKey('repertoire-tree:A00'));
    await _reach(tester, irregular);
    await tester.tap(irregular);
    await tester.pumpAndSettle();
    final sicilian = find.byKey(const ValueKey('repertoire-tree:B20-B99'));
    await _reach(tester, sicilian);
    await tester.pumpAndSettle();
    await tester.tap(sicilian);
    await tester.pumpAndSettle();
    expect(find.text('Add 2 openings'), findsOneWidget);

    final petrov = searchOpeningSuggestions('C42').first;
    await _pick(tester, 'C42', petrov.id);
    expect(find.text('Add 3 openings'), findsOneWidget);
    // The picks outlive the search.
    final field = find.byKey(const ValueKey('smart-builder-opening-search'));
    await _reach(tester, field, by: -300);
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    await _reach(tester, sicilian);
    await tester.pumpAndSettle();
    expect(_ticked(tester, 'B20-B99'), isTrue);
    expect(find.text('Add 3 openings'), findsOneWidget);

    await tester.tap(save);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RepertoireOpeningPicker), findsNothing);
    expect(find.text('3 openings added'), findsOneWidget);
    await tester.pumpAndSettle();
    final saved = scope.read(myRepertoireProvider(_multiAccount)).openings;
    expect(saved.map((opening) => opening.selection.filter.code), [
      'A00',
      'B20-B99',
      'C42',
    ]);

    // Opened again, what is saved stays ticked and cannot be picked twice.
    await _add(tester, 'Add Opening');
    await _reach(tester, sicilian);
    await tester.pumpAndSettle();
    expect(_ticked(tester, 'B20-B99'), isTrue);
    expect(
      tester
          .widget<Checkbox>(
            find.descendant(of: sicilian, matching: find.byType(Checkbox)),
          )
          .onChanged,
      isNull,
    );
    expect(
      find.descendant(of: sicilian, matching: find.text('In Repertoire')),
      findsOneWidget,
    );
    await tester.tap(sicilian);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
